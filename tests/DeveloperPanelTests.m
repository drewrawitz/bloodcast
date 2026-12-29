#import "LauncherFixture.h"
#import "../Clipboard.h"

static NSEvent *command(NSPanel *panel, NSString *text, unsigned short key) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:key];
}

static void snapshot(NSPanel *panel, NSString *name) {
    NSView *view = panel.contentView;
    [view displayIfNeeded];
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    NSString *path = [NSString stringWithFormat:@"build/developer-%@.png", name];
    [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Only this test process sees the private board. Exercise the real copy action.
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        Method general = class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard));
        IMP original = method_setImplementation(general, imp_implementationWithBlock(^(__unused id receiver) { return board; }));
        NSCAssert(NSPasteboard.generalPasteboard == board, @"Private board");
        id<TestLauncher> launcher = [NSClassFromString(@"Launcher") new];
        launcher.settings = [NSClassFromString(@"Settings") new];
        [launcher buildPanel];
        [launcher.panel center];
        type(launcher, @"uuid");
        NSString *uuid = [launcher.rows.firstObject valueForKey:@"title"];
        NSCAssert([uuid rangeOfString:@"^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$"
                              options:NSRegularExpressionSearch].location == 0, @"%@", uuid);
        [launcher refresh];
        press(launcher.panel, @"\r", kVK_Return);
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:uuid], @"Stable UUID");
        type(launcher, @"uuid");
        NSCAssert(![[launcher.rows.firstObject valueForKey:@"title"] isEqual:uuid], @"Fresh UUID");
        for (NSArray *example in @[
            @[@"base64 hello", @0, @"aGVsbG8="], @[@"decode aGVsbG8=", @0, @"hello"],
            @[@"url encode hello world", @0, @"hello%20world"], @[@"url decode hello%20world", @0, @"hello world"],
            @[@"#ff4757", @1, @"rgb(255, 71, 87)"], @[@"rgb(255, 71, 87)", @2, @"hsl(355, 100%, 64%)"],
            @[@"cron */15 * * * *", @0, @"Every 15 minutes"],
            @[@"json {\"foo\":1}", @0, @"{\n  \"foo\": 1\n}"], @[@"json { \"foo\": 1 }", @1, @"{\"foo\":1}"]
        ]) {
            type(launcher, example[0]);
            for (int i = 0; i < [example[1] intValue]; i++) press(launcher.panel, @"\uF701", kVK_DownArrow);
            if ([example[0] hasPrefix:@"#"]) snapshot(launcher.panel, @"color");
            if ([example[0] hasPrefix:@"json"]) snapshot(launcher.panel, @"json");
            [board clearContents];
            press(launcher.panel, @"\r", kVK_Return);
            NSCAssert(!launcher.panel.visible && [[board stringForType:NSPasteboardTypeString] isEqual:example[2]],
                      @"%@ copied %@", example, [board stringForType:NSPasteboardTypeString]);
        }
        NSString *longValue = [@"" stringByPaddingToLength:240 withString:@"Ab" startingAtIndex:0];
        NSString *json = [NSString stringWithFormat:@"[\"%@\"]", longValue];
        launcher.search.stringValue = [@"json " stringByAppendingString:json];
        [launcher refresh];
        [launcher.panel makeKeyAndOrderFront:nil];
        [launcher.panel makeFirstResponder:launcher.search];
        press(launcher.panel, @"\uF701", kVK_DownArrow);
        press(launcher.panel, @"\r", kVK_Return);
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:json], @"Full output beyond preview");

        NSURL *root = [[NSURL fileURLWithPath:@"build" isDirectory:YES] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSCAssert([NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:NO
                                                          attributes:nil error:nil], @"Fixture folder");
        NSURL *file = [root URLByAppendingPathComponent:@"config.json"];
        NSDictionary *config = @{@"apps":@{@"example":@{@"aliases":@[@"uuid"]}},
                                 @"quicklinks":@{@"base64":@"https://example.org/?q={query}"}};
        NSCAssert([[NSJSONSerialization dataWithJSONObject:config options:0 error:nil] writeToURL:file atomically:YES],
                  @"Fixture config");
        launcher.config = [(id<TestConfig>)[NSClassFromString(@"AppConfig") alloc] initWithFile:file];
        type(launcher, @"base64 hello");
        NSCAssert([[launcher.rows.firstObject valueForKey:@"detail"] isEqual:@"Quicklink"], @"Quicklink priority");
        type(launcher, @"uuid");
        NSCAssert(![[launcher.rows.firstObject valueForKey:@"detail"] isEqual:@"Copy UUID"], @"Alias priority");
        id project = [NSClassFromString(@"Project") new];
        [project setValue:@"Decode" forKey:@"name"];
        [project setValue:@"folder" forKey:@"icon"];
        [project setValue:@[] forKey:@"aliases"];
        [project setValue:@[@{@"name":@"aGVsbG8="}] forKey:@"commands"];
        launcher.projects = @[project];
        type(launcher, @"decode aGVsbG8=");
        NSCAssert([[launcher.rows.firstObject valueForKey:@"title"] isEqual:@"aGVsbG8="], @"Project priority");
        type(launcher, @"history");
        [launcher showHistory];
        NSCAssert([[launcher.rows.firstObject valueForKey:@"title"] isEqual:@"Enable Clipboard History"], @"Disabled");
        ClipboardHistory *history = [[NSClassFromString(@"ClipboardHistory") alloc]
            initWithFile:[root URLByAppendingPathComponent:@"history.sqlite"] error:nil];
        launcher.history = history;
        launcher.poll = [NSTimer timerWithTimeInterval:1 repeats:NO block:^(__unused NSTimer *timer) {}];
        // Capture the menu at the final native popup boundary to avoid a modal tracking loop.
        __block NSMenu *menu;
        Method popup = class_getInstanceMethod(NSMenu.class, @selector(popUpMenuPositioningItem:atLocation:inView:));
        IMP previous = method_setImplementation(popup, imp_implementationWithBlock(^BOOL(NSMenu *sender,
            __unused NSMenuItem *item, __unused NSPoint point, __unused NSView *view) {
            menu = sender;
            return YES;
        }));
        for (NSArray *example in @[
            @[@"{\"foo\":1}", @"Copy Pretty JSON", @"{\n  \"foo\": 1\n}"],
            @[@"aGVsbG8=", @"Copy Base64 Decoded", @"hello"],
            @[@"hello%20world", @"Copy URL Decoded", @"hello world"],
            @[@"#ff4757", @"Copy RGB", @"rgb(255, 71, 87)"],
            @[@"*/15 * * * *", @"Copy Cron Description", @"Every 15 minutes"]
        ]) {
            [board clearContents];
            [board setString:example[0] forType:NSPasteboardTypeString];
            NSCAssert([history captureFrom:board], @"Capture");
            [launcher.panel makeKeyAndOrderFront:nil];
            [launcher showHistory];
            NSTableView *table = launcher.table;
            NSPoint point = [table convertPoint:NSMakePoint(20, NSMidY([table rectOfRow:0])) toView:nil];
            NSEvent *right = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:point modifierFlags:0
                timestamp:0 windowNumber:launcher.panel.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
            NSMenu *context = [table menuForEvent:right];
            menu = nil;
            NSCAssert([launcher.panel performKeyEquivalent:command(launcher.panel, @"k", kVK_ANSI_K)], @"Command-K");
            NSCAssert([[context.itemArray valueForKey:@"title"] isEqual:[menu.itemArray valueForKey:@"title"]], @"Same menus");
            NSInteger index = [menu indexOfItemWithTitle:example[1]];
            NSCAssert(index >= 0, @"%@", example);
            [menu performActionForItemAtIndex:index];
            NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:example[2]], @"%@", example);
            NSCAssert([history.items.firstObject.text isEqual:example[0]], @"Original retained");
        }
        [launcher.panel makeKeyAndOrderFront:nil];
        [launcher showHistory];
        press(launcher.panel, @" ", kVK_Space);
        NSCAssert([launcher.panel performKeyEquivalent:command(launcher.panel, @"c", kVK_ANSI_C)], @"Command-C");
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:history.items.firstObject.text], @"Original copied");
        method_setImplementation(popup, previous);
        launcher.history = nil;
        history = nil;
        [NSFileManager.defaultManager removeItemAtURL:root error:nil];
        method_setImplementation(general, original);
        [board releaseGlobally];
    }
}
