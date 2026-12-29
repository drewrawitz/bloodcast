
#import "../Launcher.h"
@interface Launcher (Benchmark)
- (void)buildPanel;
@end
@interface AppIndex (Benchmark)
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
@end

// A fixed catalog and query mix keep results comparable across machines
// without reading the user's applications, preferences or clipboard.
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Launcher *launcher = [NSClassFromString(@"Launcher") new];
        launcher.settings = [NSClassFromString(@"Settings") new];
        [launcher buildPanel];
        [launcher.panel center];
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        launcher.index = [(AppIndex *)[NSClassFromString(@"AppIndex") alloc] initWithDefaults:defaults];
        NSMutableArray *apps = [NSMutableArray array];
        for (NSUInteger i = 0; i < 500; i++) {
            Entry *item = [NSClassFromString(@"Entry") new];
            NSString *category = @[@"Calendar", @"Browser", @"Code Editor", @"Terminal", @"Music"][i % 5];
            item.title = [NSString stringWithFormat:@"%@ %lu", category, i];
            item.key = item.title.lowercaseString;
            item.appID = item.key;
            item.symbol = @"app";
            item.detail = @"Application";
            [apps addObject:item];
        }
        launcher.apps = apps;
        NSArray *queries = @[@"c", @"co", @"code", @"ce", @"term", @"browser 1", @"music", @"nohit", @"wifi", @"timer"];
        NSMutableArray<NSNumber *> *samples = [NSMutableArray array];
        for (NSUInteger pass = 0; pass <= 50; pass++) {
            for (NSString *query in queries) @autoreleasepool {
                launcher.search.stringValue = query;
                CFTimeInterval start = NSProcessInfo.processInfo.systemUptime;
                [launcher refresh];
                CFTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - start;
                if (pass) [samples addObject:@(elapsed * 1000)];
            }
        }
        [samples sortUsingSelector:@selector(compare:)];
        printf("Home refresh (500 apps, %lu samples)  median %.2f ms  p95 %.2f ms\n",
               samples.count, samples[samples.count / 2].doubleValue, samples[samples.count * 95 / 100].doubleValue);
        [defaults removePersistentDomainForName:suite];
    }
}
