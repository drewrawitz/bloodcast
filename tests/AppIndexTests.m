#import "../AppIndex.h"

@interface AppIndex (Tests)
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
@end

static NSString *folder;
@interface FixtureIndex : AppIndex
@end
@implementation FixtureIndex
+ (NSArray<NSString *> *)roots { return @[folder]; }
@end

static void testRanking(NSUserDefaults *defaults) {
    AppIndex *index = [[AppIndex alloc] initWithDefaults:defaults];
    NSCAssert([index adjustedScore:111 appID:@"new" exactName:NO] == 111, @"unseen app");
    [index recordLaunch:@"mail"];
    [index recordLaunch:@"maps"];
    [index recordLaunch:@"maps"];
    AppIndex *reopened = [[AppIndex alloc] initWithDefaults:defaults];
    uint64_t once = [reopened adjustedScore:111 appID:@"mail" exactName:NO];
    uint64_t twice = [reopened adjustedScore:111 appID:@"maps" exactName:NO];
    NSCAssert(twice > once && once > 111, @"successful launches affect tied matches across restarts");
    NSCAssert([index adjustedScore:0 appID:@"maps" exactName:NO] == 0, @"non-matches cannot be promoted");
    uint64_t exact = [index adjustedScore:1111 appID:@"new" exactName:YES];
    uint64_t alias = [index adjustedScore:UINT64_MAX appID:@"mail" exactName:YES];
    NSCAssert(alias > exact && exact > twice, @"exact aliases then names beat partial matches");

    NSTimeInterval week = 7 * 86400;
    NSDictionary *old = @{@"last": @(NSDate.timeIntervalSinceReferenceDate - 4 * week), @"weight": @2};
    [defaults setObject:@{@"old": old} forKey:@"AppLaunchUsage"];
    AppIndex *aged = [[AppIndex alloc] initWithDefaults:defaults];
    NSCAssert([aged adjustedScore:111 appID:@"old" exactName:NO] < once, @"recent use wins over stale launches");
}

static BOOL waitFor(BOOL (^condition)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:6];
    while (!condition() && limit.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    return condition();
}

static void testChanges(NSUserDefaults *defaults, NSString *root) {
    NSFileManager *fs = NSFileManager.defaultManager;
    folder = [root stringByAppendingPathComponent:@"Applications"];
    NSString *nested = [folder stringByAppendingPathComponent:@"Tools"];
    NSString *app = [nested stringByAppendingPathComponent:@"Sample.app"];
    NSString *renamed = [nested stringByAppendingPathComponent:@"Renamed.app"];
    __block NSArray *contents;
    __attribute__((objc_precise_lifetime)) AppIndex *index = [[FixtureIndex alloc] initWithDefaults:defaults];
    [index watch:^{
        NSCAssert(NSThread.isMainThread, @"UI updates use the main queue");
        contents = [fs contentsOfDirectoryAtPath:nested error:NULL];
    }];
    NSError *error = nil;
    NSCAssert([fs createDirectoryAtPath:app withIntermediateDirectories:YES attributes:nil error:&error], @"%@", error);
    NSCAssert(waitFor(^BOOL{ return [contents containsObject:@"Sample.app"]; }), @"creation under initially missing Applications");
    NSCAssert([fs moveItemAtPath:app toPath:renamed error:&error], @"%@", error);
    NSCAssert(waitFor(^BOOL{ return [contents containsObject:@"Renamed.app"]; }), @"rename");
    NSCAssert([fs removeItemAtPath:renamed error:&error], @"%@", error);
    NSCAssert(waitFor(^BOOL{ return contents && !contents.count; }), @"removal");

    NSCAssert([fs removeItemAtPath:folder error:&error], @"%@", error);
    NSCAssert(waitFor(^BOOL{ return contents == nil; }), @"root deleted");
    NSCAssert([fs createDirectoryAtPath:app withIntermediateDirectories:YES attributes:nil error:&error], @"%@", error);
    NSCAssert(waitFor(^BOOL{ return [contents containsObject:@"Sample.app"]; }), @"re-created root");
}

int main(void) {
    @autoreleasepool {
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSFileManager *fs = NSFileManager.defaultManager;
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:suite];
        NSError *error = nil;
        NSCAssert([fs createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:&error], @"%@", error);
        @try {
            testRanking(defaults);
            testChanges(defaults, root);
        } @finally {
            [defaults removePersistentDomainForName:suite];
            NSCAssert([fs removeItemAtPath:root error:&error], @"%@", error);
        }
    }
}
