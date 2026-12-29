#import "../Ports.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <arpa/inet.h>
#import <unistd.h>

// Use the actual launcher in an unbundled process without starting global services.
@protocol PortsLauncher
- (void)buildPanel;
- (void)refresh;
- (NSMenu *)actionsForRow:(NSInteger)row;
@property(readonly) NSPanel *panel;
@property(readonly) NSTextField *search;
@property(readonly) NSTableView *table;
@property(readonly) NSView *preview;
@property(readonly) BOOL scanning;
@property(readonly) NSArray *rows, *listeners;
@property NSArray *projects;
@end

static void press(NSPanel *panel, NSString *text, unsigned short key, NSEventModifierFlags flags) {
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:key]];
}

static void search(id<PortsLauncher> launcher, NSString *query) {
    launcher.search.stringValue = query;
    [launcher refresh];
}

static void waitForScan(id<PortsLauncher> launcher) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (launcher.scanning && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    NSCAssert(!launcher.scanning && launcher.listeners, @"loaded visible listeners");
}

static void capture(NSView *view, NSString *name) {
    [view displayIfNeeded];
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:name atomically:YES];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "fixture")) {
            // Keep the inherited listener open until the parent closes stdin.
            puts("ready");
            fflush(stdout);
            getchar();
            return 0;
        }
        [NSApplication sharedApplication];
        id<PortsLauncher> launcher = [NSClassFromString(@"Launcher") new];
        [launcher buildPanel];
        NSPanel *panel = launcher.panel;
        [panel center];
        [panel makeKeyAndOrderFront:nil];
        [panel makeFirstResponder:launcher.search];
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in address = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        socklen_t length = sizeof(address);
        NSCAssert(!bind(fd, (void *)&address, length) && !listen(fd, 1) &&
            !getsockname(fd, (void *)&address, &length), @"own test socket");
        int port = ntohs(address.sin_port);
        NSString *exact = [NSString stringWithFormat:@":%d", port];
        search(launcher, @"3000");
        NSCAssert(!launcher.scanning, @"bare number");
        search(launcher, exact);
        NSCAssert(launcher.scanning, @"on demand");
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert(!launcher.search.stringValue.length && !launcher.scanning, @"leave during scan");
        search(launcher, @"ports");
        press(panel, @"\r", kVK_Return, 0);
        waitForScan(launcher);
        search(launcher, @"PortsPanelTests");
        NSCAssert(launcher.rows.count == 1, @"process filter");
        capture(panel.contentView, @"build/ports-list.png");
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert(launcher.preview, @"inspect");
        capture(panel.contentView, @"build/ports-inspect.png");
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert(!launcher.preview && launcher.rows.count, @"back to filtered list");
        NSMenu *menu = [launcher actionsForRow:0];
        NSCAssert([menu itemWithTitle:@"Copy PID"] && ![menu itemWithTitle:@"Stop…"], @"actions protect self");
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        __block BOOL opened = NO;
        id observer = [center addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
                                    usingBlock:^(NSNotification *note) {
            NSMenu *actions = note.object;
            opened = [actions itemWithTitle:@"Copy Address"] && [actions itemWithTitle:@"Open as HTTP"];
            dispatch_async(dispatch_get_main_queue(), ^{ [actions cancelTracking]; });
        }];
        press(panel, @"k", kVK_ANSI_K, NSEventModifierFlagCommand);
        [center removeObserver:observer];
        NSCAssert(opened, @"Command K opens actions");
        press(panel, @"r", kVK_ANSI_R, NSEventModifierFlagCommand);
        NSCAssert(launcher.scanning, @"refresh");
        waitForScan(launcher);
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert([launcher.search.stringValue isEqual:@"ports"], @"restore Home");
        search(launcher, exact);
        waitForScan(launcher);
        NSCAssert(launcher.rows.count == 1 && [[launcher.rows.firstObject valueForKey:@"title"] isEqual:exact], @"exact");
        NSTask *child = [NSTask new];
        child.executableURL = NSBundle.mainBundle.executableURL;
        child.arguments = @[@"fixture"];
        child.standardError = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:NO];
        NSPipe *ready = [NSPipe pipe];
        child.standardOutput = ready;
        NSPipe *lifetime = [NSPipe pipe];
        child.standardInput = lifetime;
        NSCAssert([child launchAndReturnError:nil], @"launch confirmation fixture");
        NSCAssert(ready.fileHandleForReading.availableData.length, @"ready");
        press(panel, @"r", kVK_ANSI_R, NSEventModifierFlagCommand);
        waitForScan(launcher);
        TCPListener *current = [launcher.rows[launcher.table.selectedRow] valueForKey:@"listener"];
        NSCAssert(launcher.rows.count == 2 && current.pid == getpid(), @"both owners, stable selection");
        press(panel, @"\uF701", kVK_DownArrow, NSEventModifierFlagFunction | NSEventModifierFlagNumericPad);
        NSInteger selected = launcher.table.selectedRow;
        TCPListener *target = [launcher.rows[selected] valueForKey:@"listener"];
        NSCAssert(target.pid == child.processIdentifier, @"only target the fixture");
        NSMenu *fixtureMenu = [launcher actionsForRow:selected];
        for (NSString *title in @[@"Stop…", @"Force Stop…"]) {
            NSMenuItem *item = [fixtureMenu itemWithTitle:title];
            NSCAssert(item, @"separate stop actions");
            __block BOOL cancelled = NO;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
                NSWindow *dialog = NSApp.modalWindow;
                NSButton *button = (NSButton *)dialog.defaultButtonCell.controlView;
                NSCAssert([button.title isEqual:@"Cancel"], @"Return defaults to cancel");
                cancelled = YES;
                [button performClick:nil];
            });
            [NSApp sendAction:item.action to:item.target from:item];
            NSCAssert(cancelled && child.running && !launcher.scanning && panel.visible, @"cancel keeps the server");
        }
        [lifetime.fileHandleForWriting closeFile];
        [child waitUntilExit];
        close(fd);
        press(panel, @"r", kVK_ANSI_R, NSEventModifierFlagCommand);
        waitForScan(launcher);
        NSCAssert(!launcher.rows.count, @"closed socket disappears");
        Project *site = [NSClassFromString(@"Project") new];
        [site setValue:@"Example Site" forKey:@"name"];
        [site setValue:@[@"site", @":3000"] forKey:@"aliases"];
        [site setValue:@"folder" forKey:@"icon"];
        launcher.projects = @[site];
        search(launcher, @":3000");
        NSCAssert(!launcher.scanning && !launcher.listeners, @"project shortcut wins");
        search(launcher, @"site ports");
        press(panel, @"\r", kVK_Return, 0);
        waitForScan(launcher);
        NSCAssert(!launcher.rows.count, @"scoped search excludes unassociated processes");
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert([launcher.search.stringValue isEqual:@"site ports"], @"restore project query");
        search(launcher, @"site");
        press(panel, @"\r", kVK_Return, 0);
        search(launcher, @"ports");
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert(launcher.scanning, @"project page");
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert([launcher.search.placeholderString containsString:@"Example Site"], @"back to project");
        press(panel, @"\033", kVK_Escape, 0);
        [site setValue:@[@{@"name":@"Ports", @"url":@"http://localhost"}] forKey:@"commands"];
        search(launcher, @"site ports");
        NSCAssert(launcher.rows.count == 1 && ![[launcher.rows.firstObject valueForKey:@"keepOpen"] boolValue],
                  @"existing project command wins");
        [panel orderOut:nil];
    }
}
