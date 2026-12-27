#import "AppIndex.h"
#import <fcntl.h>
#import <unistd.h>
#import <math.h>

static NSString *const usageKey = @"AppLaunchUsage";

@implementation AppIndex {
    NSMutableDictionary<NSString *, dispatch_source_t> *_watches;
    dispatch_block_t _changed;
    BOOL _pending;
    NSUserDefaults *_defaults;
    NSMutableDictionary *_usage;
}

+ (NSArray<NSString *> *)roots {
    return @[@"~/Applications", @"/Applications", @"/System/Applications", @"/System/Library/CoreServices"];
}

- (instancetype)init {
    return [self initWithDefaults:NSUserDefaults.standardUserDefaults];
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) {
        _defaults = defaults;
        _usage = [[defaults dictionaryForKey:usageKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)watch:(void (^)(void))changed {
    _changed = [changed copy];
    if (!_watches) _watches = [NSMutableDictionary dictionary];
    [self updateWatches];
}

- (void)watchFolder:(NSString *)path waitingFor:(NSString *)missingRoot {
    if (_watches[path]) return;
    int fd = open(path.fileSystemRepresentation, O_EVTONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) return;
    unsigned long replaced = DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_REVOKE;
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, fd,
        DISPATCH_VNODE_WRITE | replaced, dispatch_get_main_queue());
    if (!source) { close(fd); return; }
    _watches[path] = source;
    __weak AppIndex *owner = self;
    dispatch_source_set_event_handler(source, ^{
        AppIndex *index = owner;
        if (!index) return;
        dispatch_source_t watch = index->_watches[path];
        if (!watch) return;
        if (dispatch_source_get_data(watch) & replaced) {
            dispatch_source_cancel(watch);
            [index->_watches removeObjectForKey:path];
        } else if (missingRoot && ![NSFileManager.defaultManager fileExistsAtPath:missingRoot]) {
            // Ignore unrelated writes in the home folder while ~/Applications is absent.
            return;
        }
        if (index->_pending) return;
        index->_pending = YES;
        // Batch bursts from installers, then watch new folders before rescanning.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
            index->_pending = NO;
            [index updateWatches];
            index->_changed();
        });
    });
    dispatch_source_set_cancel_handler(source, ^{ close(fd); });
    dispatch_activate(source);
}

// Match the launcher's scan depth. A user may first create ~/Applications after launch.
- (void)updateWatches {
    NSFileManager *fs = NSFileManager.defaultManager;
    NSMutableSet *wanted = [NSMutableSet set];
    for (NSString *root in self.class.roots) {
        NSString *path = root.stringByExpandingTildeInPath;
        if (![fs fileExistsAtPath:path]) {
            NSString *parent = path.stringByDeletingLastPathComponent;
            [wanted addObject:parent];
            [self watchFolder:parent waitingFor:path];
            continue;
        }
        [wanted addObject:path];
        if ([path hasSuffix:@"/CoreServices"]) continue; // Only Finder.app is indexed here.
        NSArray *children = [fs contentsOfDirectoryAtURL:[NSURL fileURLWithPath:path]
            includingPropertiesForKeys:@[NSURLIsDirectoryKey, NSURLIsPackageKey]
            options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL];
        for (NSURL *url in children) {
            NSNumber *directory = nil, *package = nil;
            [url getResourceValue:&directory forKey:NSURLIsDirectoryKey error:NULL];
            [url getResourceValue:&package forKey:NSURLIsPackageKey error:NULL];
            if (directory.boolValue && !package.boolValue) [wanted addObject:url.path];
        }
    }
    for (NSString *path in wanted) [self watchFolder:path waitingFor:nil];
    for (NSString *path in _watches.allKeys) {
        if ([wanted containsObject:path]) continue;
        dispatch_source_cancel(_watches[path]);
        [_watches removeObjectForKey:path];
    }
}

- (void)dealloc {
    for (dispatch_source_t source in _watches.allValues) dispatch_source_cancel(source);
}

// Store one decaying count per app. Every launch loses half its weight each week.
- (double)weightFor:(NSString *)appID at:(NSTimeInterval)now {
    NSDictionary *record = _usage[appID];
    if (![record isKindOfClass:NSDictionary.class] || ![record[@"last"] isKindOfClass:NSNumber.class] ||
        ![record[@"weight"] isKindOfClass:NSNumber.class]) return 0;
    double weight = [record[@"weight"] doubleValue];
    if (!isfinite(weight) || weight <= 0) return 0;
    NSTimeInterval age = MAX(0, now - [record[@"last"] doubleValue]);
    return weight * exp2(-age / (7 * 86400.0));
}

- (void)recordLaunch:(NSString *)appID {
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    double weight = [self weightFor:appID at:now] + 1;
    _usage[appID] = @{@"last": @(now), @"weight": @(weight)};
    [_defaults setObject:_usage forKey:usageKey];
}

- (uint64_t)adjustedScore:(uint64_t)score appID:(NSString *)appID exactName:(BOOL)exact {
    if (!score || score == UINT64_MAX) return score; // Non-match or exact alias.
    if (exact) return UINT64_MAX - 1;
    double weight = [self weightFor:appID at:NSDate.timeIntervalSinceReferenceDate];
    // Keep the boost smaller than the gaps between match types in main.blood.
    return score + (uint64_t)round(40 * (weight / (weight + 2)));
}
@end
