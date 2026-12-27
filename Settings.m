#import "Settings.h"
#import <Carbon/Carbon.h>

#import "AppConfig.h"

@interface Settings ()
@property NSWindow *window;
@property NSButton *record;
@property NSTextField *message;
@property NSSwitch *history;
@property id monitor;
@property EventHotKeyRef binding;
@property Shortcut *active;
@property AppConfig *config;
@property NSSwitch *startup;
@end

@implementation Settings

- (instancetype)initWithConfig:(AppConfig *)config {
    if ((self = [super init])) {
        _config = config;
        [self reload];
    }
    return self;
}

- (void)dealloc {
    if (_binding) UnregisterEventHotKey(_binding);
}

- (NSString *)shortcut { return self.active.label ?: @"Shortcut unavailable"; }

// Reserve a new shortcut before writing. Keep the old one if either step fails.
- (BOOL)bind:(Shortcut *)candidate save:(BOOL)save {
    BOOL same = [self.active.name isEqual:candidate.name];
    EventHotKeyRef ref = NULL;
    EventHotKeyID identifier = {'Bcas', 0};
    if (!same && RegisterEventHotKey(candidate.code, candidate.modifiers, identifier,
                                    GetApplicationEventTarget(), 0, &ref) != noErr) {
        self.message.textColor = NSColor.systemOrangeColor;
        self.message.stringValue = [candidate.label stringByAppendingString:
            @" is unavailable. Check Spotlight or another app’s shortcuts, then try again."];
        return NO;
    }
    NSError *error = nil;
    if (save && ![self.config saveLauncherShortcut:candidate error:&error]) {
        if (ref) UnregisterEventHotKey(ref);
        [self report:error];
        return NO;
    }
    if (!same) {
        if (self.binding) UnregisterEventHotKey(self.binding);
        self.binding = ref;
        self.active = candidate;
        if (self.changed) self.changed();
    }
    return YES;
}

- (void)reload {
    [self bind:self.config.launcherShortcut save:NO];
    if (self.window && !self.recording) [self update];
}

- (void)report:(NSError *)error {
    NSAlert *alert = [NSAlert alertWithError:error];
    alert.messageText = @"Couldn’t save Bloodcast settings";
    [alert runModal];
}

- (void)update {
    Shortcut *saved = self.config.launcherShortcut;
    BOOL available = [self.active.name isEqual:saved.name];
    self.record.title = saved.label;
    self.message.textColor = available ? NSColor.secondaryLabelColor : NSColor.systemOrangeColor;
    self.message.stringValue = available ?
        @"Click the shortcut to record a new combination. Press Esc to cancel." :
        self.active ? [NSString stringWithFormat:@"Saved shortcut unavailable on this Mac. Still using %@.", self.active.label] :
        @"Shortcut unavailable. Check Spotlight in System Settings or record another key combination.";
    self.startup.state = self.config.showLauncherOnStartup;
    self.history.state = self.historyEnabled() ? NSControlStateValueOn : NSControlStateValueOff;
}

- (BOOL)recording { return self.monitor != nil; }

- (void)stopRecording {
    if (self.monitor) [NSEvent removeMonitor:self.monitor];
    self.monitor = nil;
    [self update];
}

- (void)windowDidResignKey:(NSNotification *)notification { [self stopRecording]; }

- (void)apply:(Shortcut *)candidate {
    [self stopRecording];
    if ([self bind:candidate save:YES]) [self update];
}

- (void)resetShortcut { [self apply:[Shortcut parse:@"cmd+space"]]; }

- (void)startRecording {
    if (self.monitor) { [self stopRecording]; return; }
    self.record.title = @"Press shortcut…";
    self.message.textColor = NSColor.secondaryLabelColor;
    self.message.stringValue = @"Use ⌘, ⌥ or ⌃ with a letter, number or Space. Esc cancels.";
    __weak Settings *owner = self;
    self.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if (event.keyCode == kVK_Escape) { [owner stopRecording]; return nil; }
        NSEventModifierFlags flags = event.modifierFlags;
        UInt32 mods = 0;
        if (flags & NSEventModifierFlagControl) mods |= controlKey;
        if (flags & NSEventModifierFlagOption) mods |= optionKey;
        if (flags & NSEventModifierFlagShift) mods |= shiftKey;
        if (flags & NSEventModifierFlagCommand) mods |= cmdKey;
        Shortcut *candidate = [Shortcut key:event.keyCode modifiers:mods];
        if (candidate) [owner apply:candidate];
        else NSBeep();
        return nil;
    }];
}

- (void)toggleRecordingHistory { self.toggleHistory(); [self update]; }

- (void)toggleStartup:(NSSwitch *)sender {
    NSError *error = nil;
    if (![self.config saveShowLauncherOnStartup:sender.state == NSControlStateValueOn error:&error]) {
        sender.state = self.config.showLauncherOnStartup;
        [self report:error];
    }
}

- (void)manageApplications { self.manageApps(); }

- (void)rescan:(NSButton *)sender {
    self.refreshApps();
    sender.title = @"Refreshed";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        sender.title = @"Refresh";
    });
}

static NSTextField *text(NSView *parent, NSString *value, CGFloat x, CGFloat y, CGFloat size, BOOL heading) {
    NSTextField *label = [NSTextField labelWithString:value];
    label.font = [NSFont systemFontOfSize:size weight:heading ? NSFontWeightSemibold : NSFontWeightRegular];
    label.frame = NSMakeRect(x, y, parent.frame.size.width - x - 14, size + 6);
    [parent addSubview:label];
    return label;
}

static NSView *group(NSView *parent, NSString *name, CGFloat y, CGFloat height) {
    text(parent, name, 28, y + height + 8, 14, YES);
    NSView *card = [[NSView alloc] initWithFrame:NSMakeRect(26, y, 508, height)];
    card.wantsLayer = YES;
    card.layer.cornerRadius = 11;
    card.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.055].CGColor;
    [parent addSubview:card];
    return card;
}

static NSSwitch *option(NSView *parent, NSString *title, CGFloat y, id target, SEL action) {
    text(parent, title, 15, y + 1, 14, NO);
    NSSwitch *control = [[NSSwitch alloc] initWithFrame:NSMakeRect(448, y, 44, 24)];
    control.target = target;
    control.action = action;
    [control setAccessibilityLabel:title];
    [parent addSubview:control];
    return control;
}

- (void)buildWindow {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 536)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.window.title = @"Bloodcast Settings";
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.delegate = self;
    NSView *body = self.window.contentView;
    body.wantsLayer = YES;
    body.layer.backgroundColor = [NSColor colorWithSRGBRed:0.135 green:0.134 blue:0.148 alpha:1].CGColor;
    NSImageView *logo = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    logo.frame = NSMakeRect(22, 457, 66, 66);
    [body addSubview:logo];
    text(body, @"Bloodcast", 96, 477, 23, YES);
    NSView *keys = group(body, @"Global Shortcut", 311, 96);
    text(keys, @"Show Launcher", 15, 61, 14, NO);
    self.record = [NSButton buttonWithTitle:@"Record" target:self action:@selector(startRecording)];
    self.record.frame = NSMakeRect(253, 54, 152, 32);
    [keys addSubview:self.record];
    NSButton *reset = [NSButton buttonWithTitle:@"Reset" target:self action:@selector(resetShortcut)];
    reset.frame = NSMakeRect(415, 54, 78, 32);
    reset.toolTip = @"Restore ⌘ Space";
    [keys addSubview:reset];
    self.message = [NSTextField wrappingLabelWithString:@""];
    self.message.frame = NSMakeRect(15, 8, 478, 36);
    self.message.font = [NSFont systemFontOfSize:13];
    [keys addSubview:self.message];

    NSView *general = group(body, @"Launcher", 165, 98);
    self.startup = option(general, @"Show launcher when Bloodcast starts", 62, self, @selector(toggleStartup:));
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.frame = NSMakeRect(15, 49, 478, 1);
    [general addSubview:line];
    text(general, @"Application index", 15, 15, 14, NO);
    NSButton *rescan = [NSButton buttonWithTitle:@"Refresh" target:self action:@selector(rescan:)];
    rescan.frame = NSMakeRect(383, 7, 110, 33);
    [general addSubview:rescan];
    NSButton *manage = [NSButton buttonWithTitle:@"Manage…" target:self action:@selector(manageApplications)];
    manage.frame = NSMakeRect(265, 7, 106, 33);
    [general addSubview:manage];

    NSView *clipboard = group(body, @"Clipboard", 42, 76);
    self.history = option(clipboard, @"Enable clipboard history", 40, self, @selector(toggleRecordingHistory));
    text(clipboard, @"Clips clear on quit. Bloodcast remembers this setting.", 15, 13, 13, NO).textColor = NSColor.secondaryLabelColor;
    text(body, self.conflicts.length ? [@"Window shortcuts unavailable   " stringByAppendingString:self.conflicts] : @"", 28, 11, 12, NO).textColor = NSColor.systemOrangeColor;
    [self.window center];
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self stopRecording];
    [NSApp activate];
    [self.window makeKeyAndOrderFront:nil];
}
@end
