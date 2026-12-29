#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <objc/runtime.h>

@protocol TestConfig
- (instancetype)initWithFile:(NSURL *)file;
@end

@protocol CalculatorLauncher
- (void)buildPanel;
- (void)refresh;
@property(readonly) NSPanel *panel;
@property(readonly) NSTextField *search;
@property(readonly) NSTableView *table;
@property(readonly) NSArray *rows;
@property(readonly) NSTimer *clockRefresh;
@property NSArray *projects;
@property id settings, config;
@end

static void press(NSPanel *panel, NSString *text, unsigned short key) {
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:key]];
}

static void type(id<CalculatorLauncher> launcher, NSString *query) {
    launcher.search.stringValue = @"";
    [launcher refresh];
    [launcher.panel makeKeyAndOrderFront:nil];
    [launcher.panel makeFirstResponder:launcher.search];
    for (NSUInteger i = 0; i < query.length; i++)
        press(launcher.panel, [query substringWithRange:NSMakeRange(i, 1)], 0);
    NSCAssert([launcher.search.stringValue isEqual:query], @"Typed %@", query);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Only this test process sees the private board. Exercise the real copy action.
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        Method general = class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard));
        IMP original = method_setImplementation(general, imp_implementationWithBlock(^(__unused id receiver) { return board; }));
        NSCAssert(NSPasteboard.generalPasteboard == board, @"Private board");
        id<CalculatorLauncher> launcher = [NSClassFromString(@"Launcher") new];
        launcher.settings = [NSClassFromString(@"Settings") new];
        [launcher buildPanel];
        [launcher.panel center];
        for (NSArray *example in @[
            @[@"(85 + 15) * 20%", @"20", @"20"],
            @[@"16GB to MB", @"16,000 MB", @"16000"],
            @[@"72f to c", @"22.2222 °C", @"22.2222"],
            @[@"2024-02-28 + 1 day", @"Thursday, February 29, 2024", @"2024-02-29"],
            @[@"3pm pst in london", @"", @""], @[@"time in tokyo", @"", @""]
        ]) {
            type(launcher, example[0]);
            id row = launcher.rows.firstObject;
            NSString *title = [row valueForKey:@"title"];
            NSCAssert(launcher.table.selectedRow == 0 && [[row valueForKey:@"detail"] isEqual:@"Copy result"], @"%@", example);
            if ([example[1] length]) NSCAssert([title isEqual:example[1]], @"%@", title);
            else {
                NSTimer *timer = launcher.clockRefresh;
                NSCAssert(timer.valid && [title containsString:@"UTC+"], @"%@", title);
                [timer fire];
                NSCAssert(launcher.clockRefresh.valid && timer != launcher.clockRefresh, @"Clock keeps refreshing");
            }
            NSView *view = launcher.panel.contentView;
            [view displayIfNeeded];
            NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
            NSString *path = [NSString stringWithFormat:@"build/calculator-%@.png", example[0]];
            [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
            [board clearContents];
            press(launcher.panel, @"\r", kVK_Return);
            NSString *copied = [board stringForType:NSPasteboardTypeString];
            NSCAssert(!launcher.panel.visible && ([example[2] length] ? [copied isEqual:example[2]] :
                [copied hasSuffix:[title componentsSeparatedByString:@"  ·  "].lastObject]), @"%@ copied %@", title, copied);
        }
        for (NSString *query in @[@"1", @"2025-02-29", @"time in ist", @"72f to kg", @"caf 45m"]) {
            type(launcher, query);
            NSCAssert(![[launcher.rows.firstObject valueForKey:@"detail"] isEqual:@"Copy result"], @"%@", query);
        }
        id project = [NSClassFromString(@"Project") new];
        [project setValue:@"Time" forKey:@"name"];
        [project setValue:@"folder" forKey:@"icon"];
        [project setValue:@[] forKey:@"aliases"];
        [project setValue:@[@{@"name":@"In Tokyo"}] forKey:@"commands"];
        launcher.projects = @[project];
        type(launcher, @"time in tokyo");
        NSCAssert([[launcher.rows.firstObject valueForKey:@"title"] isEqual:@"In Tokyo"], @"Project takes priority");
        launcher.projects = @[];
        NSURL *root = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *file = [root URLByAppendingPathComponent:@"config.json"];
        NSDictionary *config = @{@"apps":@{@"example":@{@"aliases":@[@"today"]}},
                                 @"quicklinks":@{@"time":@"https://example.org/?q={query}"}};
        NSCAssert([NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:NO
                                                          attributes:nil error:nil], @"Create private config");
        NSCAssert([[NSJSONSerialization dataWithJSONObject:config options:0 error:nil] writeToURL:file atomically:YES],
                  @"Write private config");
        launcher.config = [(id<TestConfig>)[NSClassFromString(@"AppConfig") alloc] initWithFile:file];
        type(launcher, @"time in tokyo");
        NSCAssert([[launcher.rows.firstObject valueForKey:@"detail"] isEqual:@"Quicklink"], @"Quicklink takes priority");
        type(launcher, @"today");
        NSCAssert(![[launcher.rows.firstObject valueForKey:@"detail"] isEqual:@"Copy result"], @"Respect configured alias");
        [launcher.panel orderOut:nil];
        [NSFileManager.defaultManager removeItemAtURL:root error:nil];
        method_setImplementation(general, original);
        [board releaseGlobally];
    }
}
