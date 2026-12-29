#import "LauncherFixture.h"
#import "../AudioDevices.h"
#import "../AppIndex.h"
#import "../SystemPanes.h"

@interface AppIndex (Fixture)
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
@end

static void capture(NSPanel *panel, NSString *name) {
    NSView *view = panel.contentView;
    [view displayIfNeeded];
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[NSString stringWithFormat:@"build/%@.png", name] atomically:YES];
}

static void waitFor(BOOL (^ready)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!ready() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    NSCAssert(ready(), @"Timed out waiting for audio");
}

static AudioDevice *device(NSString *name, BOOL input, BOOL current) {
    AudioDevice *d = [NSClassFromString(@"AudioDevice") new];
    d.name = name;
    d.uid = name;
    d.input = input;
    d.current = current;
    return d;
}

static NSString *title(id<TestLauncher> launcher) {
    return [launcher.rows.firstObject valueForKey:@"title"];
}

static id app(NSString *name) {
    id row = [NSClassFromString(@"Entry") new];
    [row setValue:name forKey:@"title"];
    [row setValue:name.lowercaseString forKey:@"key"];
    [row setValue:name forKey:@"appID"];
    [row setValue:@"Application" forKey:@"detail"];
    [row setValue:@"app" forKey:@"symbol"];
    return row;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        id<TestLauncher> launcher = [NSClassFromString(@"Launcher") new];
        launcher.settings = [NSClassFromString(@"Settings") new];
        [launcher buildPanel];
        [launcher.panel center];
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        AppIndex *index = [[NSClassFromString(@"AppIndex") alloc] initWithDefaults:defaults];
        [(id)launcher setValue:index forKey:@"index"];
        [(id)launcher setValue:@[app(@"Codex"), app(@"Visual Studio Code")] forKey:@"apps"];
        type(launcher, @"cod");
        NSCAssert([title(launcher) isEqual:@"Codex"], @"Prefix wins initially");
        [index recordLaunch:@"Visual Studio Code" query:@"cod"];
        [index recordLaunch:@"Visual Studio Code" query:@"cod"];
        [launcher refresh];
        NSCAssert([title(launcher) isEqual:@"Visual Studio Code"], @"Learned abbreviation");
        type(launcher, @"codex");
        NSCAssert([title(launcher) isEqual:@"Codex"], @"No non-matches");
        [(id)launcher setValue:@[app(@"Cod"), app(@"Visual Studio Code")] forKey:@"apps"];
        type(launcher, @"cod");
        NSCAssert([title(launcher) isEqual:@"Cod"], @"Exact app stays first");
        [index recordLaunch:@"Audio MIDI Setup" query:@""];
        [(id)launcher setValue:@[app(@"Audio MIDI Setup")] forKey:@"apps"];
        [defaults removePersistentDomainForName:suite];

        // Intercept only the final platform operations in this isolated process.
        __block NSURL *opened;
        method_setImplementation(class_getInstanceMethod(NSWorkspace.class, @selector(openURL:)),
            imp_implementationWithBlock(^BOOL(__unused id workspace, NSURL *url) { opened = url; return YES; }));
        for (SystemPane *pane in [NSClassFromString(@"SystemPane") all]) {
            NSCAssert([pane.url.scheme isEqual:@"x-apple.systempreferences"] &&
                      [NSImage imageWithSystemSymbolName:pane.symbol accessibilityDescription:nil], @"%@", pane.title);
        }
        for (NSArray *pair in @[@[@"wifi", @"Wi-Fi"], @[@"settings keyboard", @"Keyboard"],
                                 @[@"system settings sound", @"Sound"], @[@"bluetooth settings", @"Bluetooth"],
                                 @[@"settings", @"Settings"], @[@"settings mic", @"Microphone Permissions"]]) {
            type(launcher, pair[0]);
            NSCAssert([title(launcher) isEqual:pair[1]], @"%@ returned %@", pair[0], title(launcher));
        }
        type(launcher, @"settings privacy");
        capture(launcher.panel, @"system-panes");
        type(launcher, @"screen recording");
        press(launcher.panel, @"\r", kVK_Return);
        NSCAssert([opened.absoluteString hasSuffix:@"?Privacy_ScreenCapture"], @"%@", opened);

        NSArray *devices = @[device(@"MacBook Pro Speakers", NO, YES), device(@"Studio Headset", NO, NO),
                             device(@"MacBook Pro Microphone", YES, YES), device(@"Studio Headset", YES, NO)];
        Class audio = NSClassFromString(@"AudioDevices");
        method_setImplementation(class_getClassMethod(audio, @selector(available)),
            imp_implementationWithBlock(^NSArray *(__unused id cls) { return devices; }));
        NSLock *lock = [NSLock new];
        __block AudioDevice *chosen;
        method_setImplementation(class_getClassMethod(audio, @selector(selectDevice:)),
            imp_implementationWithBlock(^BOOL(__unused id cls, AudioDevice *d) {
                @synchronized(lock) { chosen = d; }
                return YES;
            }));
        type(launcher, @"audio studio");
        type(launcher, @"wifi");
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        NSCAssert([title(launcher) isEqual:@"Wi-Fi"], @"Ignore an obsolete audio scan");
        type(launcher, @"audio");
        NSCAssert([title(launcher) isEqual:@"Audio Devices"], @"%@", title(launcher));
        press(launcher.panel, @"\r", kVK_Return);
        waitFor(^BOOL{ return launcher.rows.count == 4; });
        capture(launcher.panel, @"audio");
        launcher.search.stringValue = @"speakers";
        [launcher refresh];
        NSCAssert(launcher.rows.count == 1 && [title(launcher) hasSuffix:@"Speakers"], @"Filter by name");
        press(launcher.panel, @"\033", kVK_Escape);
        NSCAssert([launcher.search.stringValue isEqual:@"audio"], @"Restore Home");
        type(launcher, @"audio input studio");
        waitFor(^BOOL{ return launcher.rows.count == 1; });
        NSCAssert([title(launcher) isEqual:@"Studio Headset"], @"Input filtered");
        press(launcher.panel, @"\r", kVK_Return);
        waitFor(^BOOL{ @synchronized(lock) { return chosen == devices.lastObject; } });
        type(launcher, @"output");
        press(launcher.panel, @"\r", kVK_Return);
        waitFor(^BOOL{ return launcher.rows.count == 2; });
        NSCAssert([title(launcher) hasSuffix:@"Speakers"], @"Output only");
        press(launcher.panel, @"\033", kVK_Escape);

        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        method_setImplementation(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)),
            imp_implementationWithBlock(^(__unused id cls) { return board; }));
        __block NSColor *sample = nil;
        method_setImplementation(class_getInstanceMethod(NSColorSampler.class, @selector(showSamplerWithSelectionHandler:)),
            imp_implementationWithBlock(^(id sampler, void (^handler)(NSColor *)) {
                (void)sampler;
                NSCAssert(!launcher.panel.visible, @"Hide panel before picking");
                handler(sample);
            }));
        [board setString:@"preserved" forType:NSPasteboardTypeString];
        type(launcher, @"eyedropper");
        press(launcher.panel, @"\r", kVK_Return);
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:@"preserved"], @"Cancel");
        sample = [NSColor colorWithSRGBRed:1 green:0.5 blue:0.01 alpha:1];
        type(launcher, @"color picker");
        NSCAssert([title(launcher) isEqual:@"Color Picker"], @"Picker command");
        press(launcher.panel, @"\r", kVK_Return);
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:@"#ff8003"], @"Hex with rounded channels");
        [board releaseGlobally];
    }
}
