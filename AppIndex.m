#import "AppIndex.h"
#import <fcntl.h>
#import <unistd.h>
#import <math.h>
#import <CommonCrypto/CommonDigest.h>

static NSString *const usageKey = @"AppLaunchUsage";

static NSString *const preferencesKey = @"AppQueryPreferences";
static const NSTimeInterval lifetime = 90 * 86400;

// Only learn short app abbreviations. Never persist the text of a search.
static NSString *queryKey(NSString *query) {
    if (query.length < 2 || query.length > 24) return nil;
    NSString *key = [query.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (key.length < 2 || [key rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet.invertedSet].length ||
        ![key rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].length) return nil;
    NSData *data = [key dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0];
}

@implementation AppIndex {
    NSMutableDictionary<NSString *, dispatch_source_t> *_watches;
    dispatch_block_t _changed;
    BOOL _pending;
    NSUserDefaults *_defaults;
    NSMutableDictionary *_usage, *_preferences;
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
        _preferences = [NSMutableDictionary dictionary];
        NSDictionary *saved = [defaults dictionaryForKey:preferencesKey];
        for (NSString *key in saved) {
            NSDictionary *record = saved[key];
            if (![record isKindOfClass:NSDictionary.class] || ![record[@"last"] isKindOfClass:NSNumber.class] ||
                ![record[@"candidate"] isKindOfClass:NSString.class] ||
                (record[@"preferred"] && ![record[@"preferred"] isKindOfClass:NSString.class])) continue;
            if (NSDate.timeIntervalSinceReferenceDate - [record[@"last"] doubleValue] < lifetime)
                _preferences[key] = record;
        }
        if (saved.count != _preferences.count) [defaults setObject:_preferences forKey:preferencesKey];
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

- (NSString *)preferredAppForQuery:(NSString *)query {
    NSString *key = queryKey(query);
    NSDictionary *record = key ? _preferences[key] : nil;
    if (!record || NSDate.timeIntervalSinceReferenceDate - [record[@"last"] doubleValue] >= lifetime) return nil;
    return record[@"preferred"];
}

- (void)forgetQuery:(NSString *)query {
    NSString *key = queryKey(query);
    if (!key) return;
    [_preferences removeObjectForKey:key];
    [_defaults setObject:_preferences forKey:preferencesKey];
}

- (void)recordLaunch:(NSString *)appID query:(NSString *)query {
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    double weight = [self weightFor:appID at:now] + 1;
    _usage[appID] = @{@"last": @(now), @"weight": @(weight)};
    [_defaults setObject:_usage forKey:usageKey];

    NSString *key = queryKey(query);
    if (!key) return;
    // Two consecutive choices establish or change a preference. A single
    // accidental launch shouldn't displace the app the user normally picks.
    NSDictionary *old = _preferences[key];
    if (now - [old[@"last"] doubleValue] >= lifetime) old = nil;
    NSMutableDictionary *record = [@{@"candidate":appID, @"last":@(now)} mutableCopy];
    NSString *preferred = [old[@"candidate"] isEqual:appID] ? appID : old[@"preferred"];
    if (preferred) record[@"preferred"] = preferred;
    _preferences[key] = record;
    if (_preferences.count > 256) {
        NSString *oldest = [_preferences keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"last"] compare:b[@"last"]];
        }].firstObject;
        [_preferences removeObjectForKey:oldest];
    }
    [_defaults setObject:_preferences forKey:preferencesKey];
}

- (uint64_t)adjustedScore:(uint64_t)score appID:(NSString *)appID exactName:(BOOL)exact {
    if (!score || score == UINT64_MAX) return score; // Non-match or exact alias.
    if (exact) return UINT64_MAX - 1;
    double weight = [self weightFor:appID at:NSDate.timeIntervalSinceReferenceDate];
    // Keep the boost smaller than the gaps between match types in main.blood.
    return score + (uint64_t)round(40 * (weight / (weight + 2)));
}
@end
