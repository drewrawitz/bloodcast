#import "LauncherFixture.h"
#import "../Launcher.h"

// Test the final AppKit requests without quitting or hiding any real apps.
@interface ExampleApp : NSObject
@property(getter=isHidden) BOOL hidden;
@property(getter=isTerminated) BOOL terminated;
@property BOOL forced;
@property NSString *bundleIdentifier, *localizedName;
@property NSURL *bundleURL;
@property NSApplicationActivationPolicy activationPolicy;
@end
@implementation ExampleApp
- (BOOL)hide { self.hidden = YES; return YES; }
- (BOOL)unhide { self.hidden = NO; return YES; }
- (BOOL)terminate { self.terminated = YES; return YES; }
- (BOOL)forceTerminate { self.forced = YES; self.terminated = YES; return YES; }
- (pid_t)processIdentifier { return 987654; }
@end

@interface Launcher (Test)
- (NSMenu *)actionsForRow:(NSInteger)index;
@end

static void capture(NSPanel *panel, NSString *name) {
    NSView *view = panel.contentView;
    [view displayIfNeeded];
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[NSString stringWithFormat:@"build/%@.png", name] atomically:YES];
}

static void runAction(NSMenu *menu, NSString *name) {
    NSMenuItem *action = [menu itemWithTitle:name];
    NSCAssert(action && [NSApp sendAction:action.action to:action.target from:action], @"%@", name);
}

static void enter(NSPanel *panel) { press(panel, @"\r", kVK_Return); }
static void escape(NSPanel *panel) { press(panel, @"\033", kVK_Escape); }

static void checkTimer(Launcher<TestLauncher> *launcher) {
    NSPanel *panel = launcher.panel;
    type(launcher, @"timer");
    NSCAssert(launcher.editingTimer && !launcher.units.firstObject.hidden, @"Custom timer");
    enter(panel);
    press(panel, @"\t", kVK_Tab);
    press(panel, @"2", kVK_ANSI_2);
    press(panel, @"\t", kVK_Tab);
    press(panel, @"3", kVK_ANSI_3);
    press(panel, @"0", kVK_ANSI_0);
    NSCAssert([launcher.rows.firstObject.title isEqual:@"Start Timer for 2m 30s"], @"%@", launcher.rows.firstObject.title);
    capture(panel, @"timer-custom");
    enter(panel);
    NSCAssert(launcher.deadline.timeIntervalSinceNow > 148 && !launcher.assertion && !panel.visible, @"Independent timer");
    type(launcher, @"timer");
    NSCAssert([launcher.footer.stringValue hasSuffix:@" left"], @"Live countdown");
    capture(panel, @"timer-active");
    type(launcher, @"pause timer");
    enter(panel);
    NSCAssert(!launcher.deadline && launcher.pausedSeconds > 0, @"Pause");
    double left = launcher.pausedSeconds;
    type(launcher, @"extend timer");
    enter(panel);
    NSCAssert(launcher.pausedSeconds == left + 60, @"Extend");
    type(launcher, @"resume timer");
    enter(panel);
    NSCAssert(launcher.deadline.timeIntervalSinceNow > 207, @"Resume");
    type(launcher, @"timer 0");
    NSCAssert(!launcher.rows.count, @"Timer cannot be indefinite");
    type(launcher, @"timer 45s");
    NSCAssert([launcher.rows.firstObject.title hasPrefix:@"Replace Timer"], @"Clear replacement label");
    enter(panel);
    NSCAssert(launcher.deadline.timeIntervalSinceNow <= 45, @"Replaced");
    type(launcher, @"cancel timer");
    enter(panel);
    NSCAssert(!launcher.hasTimer && !launcher.alarm, @"Cancel");
    type(launcher, @"caf");
    NSCAssert(!launcher.editingTimer && !launcher.cup.hidden, @"Original Caffeinate");
    escape(panel);
    __block BOOL rang = NO;
    Method play = class_getInstanceMethod(NSSound.class, @selector(play));
    IMP original = method_setImplementation(play, imp_implementationWithBlock(^BOOL(__unused id sound) {
        rang = YES;
        return YES;
    }));
    type(launcher, @"timer 1s");
    enter(panel);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (launcher.hasTimer && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    NSCAssert(!launcher.hasTimer && rang, @"Timer rings once and clears");
    method_setImplementation(play, original);
}

static void checkFolders(Launcher<TestLauncher> *launcher) {
    NSPanel *panel = launcher.panel;
    __block NSURL *opened;
    Method open = class_getInstanceMethod(NSWorkspace.class, @selector(openURLs:withApplicationAtURL:configuration:completionHandler:));
    IMP original = method_setImplementation(open, imp_implementationWithBlock(^(id workspace, NSArray *urls, NSURL *app, id config, id done) {
        (void)workspace; (void)config; (void)done;
        NSCAssert([app.lastPathComponent isEqual:@"Finder.app"], @"Target Finder");
        opened = urls.firstObject;
    }));
    type(launcher, @"downloads");
    NSCAssert([launcher.rows.firstObject.file.path isEqual:@"~/Downloads".stringByExpandingTildeInPath], @"Downloads folder");
    NSCAssert([[launcher actionsForRow:0] itemWithTitle:@"Copy Path"], @"Folder actions");
    type(launcher, @"home");
    enter(panel);
    NSCAssert([opened.path isEqual:NSHomeDirectory()], @"Opened the folder");
    method_setImplementation(open, original);
    type(launcher, @"files");
    enter(panel);
    NSCAssert(launcher.page == LauncherFiles && launcher.rows.count >= 9, @"Browse folders");
    capture(panel, @"folders");
    escape(panel);
    NSCAssert([launcher.search.stringValue isEqual:@"files"], @"Back from Files");
    type(launcher, @"files document");
    NSCAssert([launcher.fileTerm isEqual:@"document"], @"Scoped search");
    NSCAssert([launcher.rows.firstObject.title isEqual:@"Documents"], @"Shortcut in Files");
    escape(panel);
    NSCAssert(!launcher.fileQuery && !launcher.search.stringValue.length, @"Cancel inline search");
    [panel orderOut:nil];
}

static void checkApps(Launcher<TestLauncher> *launcher) {
    ExampleApp *fixture = [ExampleApp new];
    fixture.bundleURL = [NSURL fileURLWithPath:@"/Applications/Example.app"];
    fixture.localizedName = @"Example";
    fixture.bundleIdentifier = @"dev.bloodcast.example";
    Method running = class_getInstanceMethod(NSWorkspace.class, @selector(runningApplications));
    IMP original = method_setImplementation(running, imp_implementationWithBlock(^NSArray *(__unused id workspace) {
        return fixture.terminated ? @[] : @[fixture];
    }));
    [launcher syncRunningApps];
    NSPanel *panel = launcher.panel;
    type(launcher, @"running");
    enter(panel);
    NSCAssert([launcher.rows.firstObject.title isEqual:@"Example"], @"Running apps");
    capture(panel, @"running");
    NSMenu *menu = [launcher actionsForRow:0];
    NSCAssert([menu itemWithTitle:@"Force Quit…"] && [menu itemWithTitle:@"Restart"], @"Running actions");
    runAction(menu, @"Hide");
    NSCAssert(fixture.hidden, @"Hide");
    runAction([launcher locationMenu:launcher.runningApps.firstObject], @"Unhide");
    NSCAssert(!fixture.hidden, @"Unhide");
    runAction(menu, @"Quit");
    NSCAssert(fixture.terminated && !fixture.forced, @"Graceful quit");
    [launcher syncRunningApps];
    NSCAssert(!launcher.runningApps.count, @"Removed after exit");
    fixture.terminated = NO;
    Method launch = class_getInstanceMethod(NSWorkspace.class, @selector(openApplicationAtURL:configuration:completionHandler:));
    __block NSURL *reopened;
    IMP savedLaunch = method_setImplementation(launch, imp_implementationWithBlock(^(__unused id workspace, NSURL *url,
            __unused id config, __unused id done) {
        NSCAssert(fixture.terminated, @"Wait for exit");
        reopened = url;
    }));
    runAction(menu, @"Restart");
    NSDate *timeout = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!reopened && timeout.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    NSCAssert([reopened isEqual:fixture.bundleURL], @"Relaunched the selected bundle");
    method_setImplementation(launch, savedLaunch);
    fixture.terminated = NO;
    Method modal = class_getInstanceMethod(NSAlert.class, @selector(runModal));
    __block BOOL confirm = NO;
    IMP savedModal = method_setImplementation(modal, imp_implementationWithBlock(^NSModalResponse(NSAlert *dialog) {
        NSCAssert([dialog.buttons.firstObject.title isEqual:@"Cancel"] && dialog.buttons.lastObject.hasDestructiveAction,
                  @"Safe default");
        return confirm ? NSAlertSecondButtonReturn : NSAlertFirstButtonReturn;
    }));
    runAction(menu, @"Force Quit…");
    NSCAssert(!fixture.terminated, @"Cancelled force quit");
    confirm = YES;
    runAction(menu, @"Force Quit…");
    NSCAssert(fixture.forced, @"Confirmed force quit");
    method_setImplementation(modal, savedModal);
    method_setImplementation(running, original);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Launcher<TestLauncher> *launcher = [NSClassFromString(@"Launcher") new];
        launcher.settings = [NSClassFromString(@"Settings") new];
        [launcher buildPanel];
        [launcher.panel center];
        checkTimer(launcher);
        checkFolders(launcher);
        checkApps(launcher);
    }
}
