#import "ConfigListView.h"
#import "Snippets.h"
#import "Settings.h"
#import "LoginItem.h"
#import "ApplicationsView.h"
#import <Carbon/Carbon.h>
#import <Security/Security.h>

#import "AppConfig.h"

@interface Settings ()
@property NSWindow *window;
@property NSArray<NSButton *> *records, *navigation;
@property NSArray<NSView *> *pages;
@property ApplicationsView *applications;
@property ShortcutAction recordingAction;
@property NSTextField *message, *windowWarning;
@property NSSwitch *history;
@property id monitor;
@property AppConfig *config;
@property Snippets *expander;
@property ConfigListView *snippets, *quicklinks;
@property NSSwitch *startup, *login;
@property NSButton *approval, *windowAccess, *snippetAccess;
@property NSTimer *accessTimer;
@property BOOL trusted;
@property NSNumber *lastLoginPreference;
@end

@implementation Settings {
    EventHotKeyRef _bindings[ShortcutCount];
    Shortcut *_active[ShortcutCount];
}

- (instancetype)initWithConfig:(AppConfig *)config {
    if ((self = [super init])) {
        _config = config;
        _expander = [Snippets new];
        [self reload];
    }
    return self;
}

- (void)dealloc {
    for (NSUInteger i = 0; i < ShortcutCount; i++)
        if (_bindings[i]) UnregisterEventHotKey(_bindings[i]);
}

- (NSString *)shortcutLabel:(NSUInteger)action { return _active[action].label ?: @"Unavailable"; }
- (NSString *)shortcut { return _active[ShowLauncher].label ?: @"Shortcut unavailable"; }

- (void)warning:(NSString *)text {
    self.message.textColor = NSColor.systemOrangeColor;
    self.message.stringValue = text;
}

// Reserve the new combination before saving or releasing the working binding.
- (BOOL)bind:(Shortcut *)candidate action:(ShortcutAction)action save:(BOOL)save {
    BOOL same = [_active[action].name isEqual:candidate.name];
    EventHotKeyRef ref = NULL;
    EventHotKeyID identifier = {'Bcas', (UInt32)action};
    if (!same && RegisterEventHotKey(candidate.code, candidate.modifiers, identifier,
                                    GetApplicationEventTarget(), 0, &ref) != noErr) {
        [self warning:[candidate.label stringByAppendingString:@" is in use. Choose another shortcut."]];
        return NO;
    }
    NSError *error = nil;
    if (save && ![self.config saveShortcut:candidate forAction:action error:&error]) {
        if (ref) UnregisterEventHotKey(ref);
        [self warning:error.localizedDescription];
        return NO;
    }
    if (!same) {
        if (_bindings[action]) UnregisterEventHotKey(_bindings[action]);
        _bindings[action] = ref;
        _active[action] = candidate;
        if (self.changed) self.changed();
    }
    return YES;
}

- (void)reload {
    self.expander.entries = self.config.snippetsEnabled ? self.config.snippets : nil;
    [self.snippets reload];
    [self.quicklinks reload];
    // Apply synced preferences only when they change, never on every keystroke.
    BOOL login = self.config.launchAtLogin;
    if (![self.lastLoginPreference isEqual:@(login)] && NSBundle.mainBundle.bundleIdentifier) {
        self.lastLoginPreference = @(login);
        NSError *error = nil;
        if (!setLoginItem(SMAppService.mainAppService, login, &error))
            NSLog(@"Couldn’t update login item: %@", error.localizedDescription);
    }
    for (ShortcutAction action = 0; action < ShortcutCount; action++)
        [self bind:[self.config shortcutFor:action] action:action save:NO];
    if (self.window && !self.recording) [self update];
}

- (void)report:(NSError *)error {
    NSAlert *alert = [NSAlert alertWithError:error];
    alert.messageText = @"Couldn’t save Bloodcast settings";
    [alert runModal];
}

- (void)update {
    self.message.textColor = NSColor.secondaryLabelColor;
    self.message.stringValue = @"Click a shortcut to change it. Press Esc to cancel.";
    for (ShortcutAction action = 0; action < ShortcutCount; action++) {
        Shortcut *saved = [self.config shortcutFor:action];
        BOOL available = [_active[action].name isEqual:saved.name];
        NSButton *button = self.records[action];
        button.title = saved.label;
        button.contentTintColor = available ? nil : NSColor.systemOrangeColor;
        button.toolTip = available ? nil : [NSString stringWithFormat:@"Unavailable. Current binding: %@", [self shortcutLabel:action]];
        if (!available) [self warning:@"An orange shortcut is unavailable on this Mac. Choose a different combination."];
    }
    if (self.window.keyWindow) [self updateLogin];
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

- (void)pressedWhileRecording:(NSUInteger)action {
    [self stopRecording];
    if (action != self.recordingAction)
        [self warning:[NSString stringWithFormat:@"Already assigned to %@.", [Shortcut titleFor:action]]];
}

- (void)apply:(Shortcut *)candidate action:(ShortcutAction)action {
    [self stopRecording];
    if ([self bind:candidate action:action save:YES]) [self update];
}

- (void)resetShortcut:(NSButton *)sender {
    [self apply:[Shortcut defaultFor:sender.tag] action:sender.tag];
}

- (void)startRecording:(NSButton *)sender {
    if (self.monitor) {
        [self stopRecording];
        if (self.recordingAction == (NSUInteger)sender.tag) return;
    }
    self.recordingAction = sender.tag;
    sender.title = @"Press shortcut…";
    self.message.textColor = NSColor.secondaryLabelColor;
    self.message.stringValue = @"Use ⌘, ⌥ or ⌃ with a letter, number, arrow or Space. Esc cancels.";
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
        if (candidate) [owner apply:candidate action:owner.recordingAction];
        else NSBeep();
        return nil;
    }];
}

- (void)toggleRecordingHistory { self.toggleHistory(); [self update]; }

- (void)windowDidBecomeKey:(NSNotification *)notification {
    [self updateLogin];
    [self checkAccess];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self.accessTimer invalidate];
    self.accessTimer = nil;
}

- (void)checkAccess {
    BOOL trusted = AXIsProcessTrusted();
    if (trusted != self.trusted) {
        self.trusted = trusted;
        self.expander.entries = self.config.snippetsEnabled ? self.config.snippets : nil;
    }
    [self.snippets updateExpansionStatus:trusted];
    BOOL inactive = trusted && self.expander.entries.count && !self.expander.active;
    self.windowWarning.hidden = trusted;
    self.windowAccess.title = trusted ? @"Accessibility Granted" : @"Fix Access…";
    self.snippetAccess.title = inactive ? @"Retry Expansion" : self.windowAccess.title;
    self.windowAccess.contentTintColor = trusted ? nil : NSColor.systemOrangeColor;
    self.snippetAccess.contentTintColor = trusted && !inactive ? nil : NSColor.systemOrangeColor;
}

static BOOL adHocSignature(void) {
    SecCodeRef code = NULL;
    if (SecCodeCopySelf(kSecCSDefaultFlags, &code) != errSecSuccess) return NO;
    CFDictionaryRef info = NULL;
    OSStatus status = SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info);
    CFRelease(code);
    if (status != errSecSuccess) return NO;
    NSDictionary *signature = CFBridgingRelease(info);
    return ([signature[(__bridge NSString *)kSecCodeInfoFlags] unsignedIntValue] & kSecCodeSignatureAdhoc) != 0;
}

- (void)accessDetails:(NSButton *)sender {
    [self checkAccess];
    if (sender == self.snippetAccess && self.trusted && self.expander.entries.count && !self.expander.active) {
        self.expander.entries = self.config.snippets;
        [self checkAccess];
        if (self.expander.active) return;
    }
    NSURL *app = NSBundle.mainBundle.bundleURL;
    NSAlert *alert = [NSAlert new];
    alert.messageText = self.trusted ? @"Accessibility granted to this copy" : @"This copy needs Accessibility access";
    NSString *help = self.trusted
        ? @"macOS allows this app to control windows and expand snippets."
        : @"Enable Bloodcast in Privacy & Security → Accessibility. If it’s already on, the entry may belong to another build. Remove the old entry with the minus button, then add the running app shown below.";
    if (self.trusted && self.expander.entries.count && !self.expander.active)
        help = @"The keyboard listener couldn’t start. Quit and reopen this copy of Bloodcast, then retry expansion.";
    if (adHocSignature())
        help = [help stringByAppendingString:@"\n\nThis build is signed ad hoc. Rebuilding or switching copies can require approval again. For a consistent identity, run bin/bloodcast setup --sign-only before rebuilding."];
    alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@", help, app.path];
    [alert addButtonWithTitle:@"Done"];
    [alert addButtonWithTitle:@"Show in Finder"];
    [alert addButtonWithTitle:@"Open Accessibility"];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse choice) {
        if (choice == NSAlertSecondButtonReturn)
            [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[app]];
        if (choice == NSAlertThirdButtonReturn)
            [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
    }];
}

- (NSButton *)accessButton:(NSView *)page {
    NSButton *button = [NSButton buttonWithTitle:@"Fix Access…" target:self action:@selector(accessDetails:)];
    button.frame = NSMakeRect(348, 463, 188, 32);
    [page addSubview:button];
    return button;
}

- (void)updateLogin {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    self.login.state = self.config.launchAtLogin;
    self.approval.hidden = (status == SMAppServiceStatusEnabled) == self.config.launchAtLogin &&
                           status != SMAppServiceStatusRequiresApproval;
}

- (void)openLoginItems { [SMAppService openSystemSettingsLoginItems]; }

- (void)toggleLogin:(NSSwitch *)sender {
    BOOL enabled = sender.state == NSControlStateValueOn;
    SMAppService *service = SMAppService.mainAppService;
    BOOL registered = loginItemRegistered(service);
    NSError *error = nil;
    if (setLoginItem(service, enabled, &error)) {
        if ([self.config saveLaunchAtLogin:enabled error:&error]) {
            self.lastLoginPreference = @(enabled);
        } else {
            setLoginItem(service, registered, NULL);
        }
    }
    [self updateLogin];
    if (error) [self report:error];
}

- (void)toggleStartup:(NSSwitch *)sender {
    NSError *error = nil;
    if (![self.config saveShowLauncherOnStartup:sender.state == NSControlStateValueOn error:&error]) {
        sender.state = self.config.showLauncherOnStartup;
        [self report:error];
    }
}

- (void)applicationsDidChange {
    if (self.window.visible && !self.pages[1].hidden) [self.applications reloadWithURLs:self.appURLs()];
}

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

static void divider(NSView *parent, CGFloat y) {
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.frame = NSMakeRect(15, y, 478, 1);
    [parent addSubview:line];
}

- (void)buildGeneral:(NSView *)page {
    NSView *general = group(page, @"Launcher", 276, 147);
    self.login = option(general, @"Launch at login", 111, self, @selector(toggleLogin:));
    self.approval = [NSButton buttonWithTitle:@"Check Login Items…" target:self action:@selector(openLoginItems)];
    self.approval.frame = NSMakeRect(252, 106, 183, 33);
    self.approval.hidden = YES;
    [general addSubview:self.approval];
    divider(general, 98);
    self.startup = option(general, @"Show launcher when Bloodcast starts", 62, self, @selector(toggleStartup:));
    divider(general, 49);
    text(general, @"Application index", 15, 15, 14, NO);
    NSButton *rescan = [NSButton buttonWithTitle:@"Refresh" target:self action:@selector(rescan:)];
    rescan.frame = NSMakeRect(383, 7, 110, 33);
    [general addSubview:rescan];
    NSView *clipboard = group(page, @"Clipboard", 152, 76);
    self.history = option(clipboard, @"Enable clipboard history", 40, self, @selector(toggleRecordingHistory));
    text(clipboard, @"Clips stay on this Mac across launches. Turn off to clear.", 15, 13, 13, NO).textColor = NSColor.secondaryLabelColor;
    NSView *config = group(page, @"Configuration", 28, 76);
    text(config, @"config.json", 15, 42, 14, YES);
    text(config, @"Settings, shortcuts and application aliases", 15, 16, 13, NO).textColor = NSColor.secondaryLabelColor;
    NSButton *reveal = [NSButton buttonWithTitle:@"Show in Finder" target:self.config action:@selector(reveal:)];
    reveal.frame = NSMakeRect(349, 22, 145, 32);
    [config addSubview:reveal];
}

- (void)buildShortcuts:(NSView *)page {
    NSView *global = group(page, @"Launcher", 319, 104);
    NSView *windows = group(page, @"Window Management", 63, 208);
    self.windowWarning = text(page, @"Window shortcuts need Accessibility access.", 200, 279, 13, NO);
    self.windowWarning.textColor = NSColor.systemOrangeColor;
    self.windowWarning.alignment = NSTextAlignmentRight;
    self.windowWarning.frame = NSMakeRect(203, 279, 329, 20);
    NSMutableArray *buttons = [NSMutableArray array];
    for (ShortcutAction action = 0; action < ShortcutCount; action++) {
        BOOL windowAction = action >= FirstThird && action <= MaximizeWindow;
        NSView *parent = windowAction ? windows : global;
        CGFloat y = windowAction ? (MaximizeWindow - action) * 52 : (action == ShowLauncher ? 52 : 0);
        if (y) divider(parent, y);
        NSString *title = [Shortcut titleFor:action];
        text(parent, title, 15, y + 16, 14, NO);
        NSButton *record = [NSButton buttonWithTitle:@"Record" target:self action:@selector(startRecording:)];
        record.frame = NSMakeRect(243, y + 10, 162, 32);
        record.tag = action;
        [record setAccessibilityLabel:title];
        [parent addSubview:record];
        [buttons addObject:record];
        NSButton *reset = [NSButton buttonWithTitle:@"Reset" target:self action:@selector(resetShortcut:)];
        reset.frame = NSMakeRect(415, y + 10, 78, 32);
        reset.tag = action;
        reset.toolTip = [@"Restore " stringByAppendingString:[Shortcut defaultFor:action].label];
        [reset setAccessibilityLabel:[@"Reset " stringByAppendingString:title]];
        [parent addSubview:reset];
    }
    self.records = buttons;
    self.message = [NSTextField wrappingLabelWithString:@""];
    self.message.frame = NSMakeRect(28, 7, 508, 40);
    self.message.font = [NSFont systemFontOfSize:13];
    [page addSubview:self.message];
}

- (void)selectPage:(NSButton *)sender {
    [self stopRecording];
    [self.window makeFirstResponder:nil];
    for (NSButton *button in self.navigation) {
        BOOL selected = sender == button;
        self.pages[button.tag].hidden = !selected;
        button.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:selected ? 0.12 : 0].CGColor;
        [button setAccessibilitySelected:selected];
    }
    if (sender.tag == 1) [self.applications reloadWithURLs:self.appURLs()];
}

- (void)buildWindow {
    // Settings must be able to take keyboard focus even if macOS declines app activation.
    self.window = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 750, 525)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.window.hidesOnDeactivate = NO;
    self.window.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace |
                                     NSWindowCollectionBehaviorFullScreenAuxiliary;
    self.window.title = @"Bloodcast Settings";
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.delegate = self;
    NSView *body = self.window.contentView;
    body.wantsLayer = YES;
    body.layer.backgroundColor = [NSColor colorWithSRGBRed:0.135 green:0.134 blue:0.148 alpha:1].CGColor;
    NSView *sidebar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 190, 525)];
    sidebar.wantsLayer = YES;
    sidebar.layer.backgroundColor = [NSColor colorWithWhite:0.10 alpha:1].CGColor;
    [body addSubview:sidebar];
    NSImageView *logo = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    logo.frame = NSMakeRect(14, 459, 48, 48);
    [sidebar addSubview:logo];
    text(sidebar, @"Bloodcast", 68, 471, 18, YES);
    NSArray *names = @[@"General", @"Applications", @"Shortcuts", @"Snippets", @"Quicklinks"];
    NSArray *symbols = @[@"gearshape", @"square.grid.2x2", @"keyboard", @"text.quote", @"link"];
    NSMutableArray *buttons = [NSMutableArray array], *pages = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        CGFloat y = 398 - i * 44;
        NSImage *symbol = [NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil];
        NSImageView *icon = [NSImageView imageViewWithImage:symbol];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightMedium];
        icon.contentTintColor = [NSColor colorWithSRGBRed:1 green:0.29 blue:0.33 alpha:1];
        icon.frame = NSMakeRect(23, y + 8, 22, 22);
        [sidebar addSubview:icon];
        text(sidebar, names[i], 54, y + 9, 14, NO);
        NSButton *button = [NSButton buttonWithTitle:@"" target:self action:@selector(selectPage:)];
        [button setAccessibilityLabel:names[i]];
        button.frame = NSMakeRect(12, y, 166, 38);
        button.tag = i;
        button.bordered = NO;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 8;
        [sidebar addSubview:button];
        [buttons addObject:button];
        NSView *page = [[NSView alloc] initWithFrame:NSMakeRect(190, 0, 560, 525)];
        text(page, names[i], 26, 466, 22, YES);
        [body addSubview:page];
        [pages addObject:page];
    }
    self.navigation = buttons;
    self.pages = pages;
    [self buildGeneral:pages[0]];
    self.applications = [[ApplicationsView alloc] initWithFrame:NSMakeRect(26, 31, 508, 416) config:self.config];
    [pages[1] addSubview:self.applications];
    [self buildShortcuts:pages[2]];
    self.windowAccess = [self accessButton:pages[2]];
    self.snippetAccess = [self accessButton:pages[3]];
    self.snippets = [[ConfigListView alloc] initWithFrame:NSMakeRect(26, 31, 508, 416) config:self.config snippetExpander:self.expander];
    [pages[3] addSubview:self.snippets];
    self.quicklinks = [[ConfigListView alloc] initWithFrame:NSMakeRect(26, 31, 508, 416) quicklinks:self.config];
    [pages[4] addSubview:self.quicklinks];
    [self selectPage:buttons[0]];
    [self.window center];
}

- (void)selectQuicklinks {
    [self selectPage:self.navigation[4]];
}

- (void)editSnippet:(NSString *)trigger {
    [self selectPage:self.navigation[3]];
    [self.snippets editSnippet:trigger];
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self checkAccess];
    if (!self.accessTimer) {
        __weak Settings *owner = self;
        self.accessTimer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer) {
            [owner checkAccess];
        }];
    }
    [self stopRecording];
    if (!self.pages[1].hidden) [self.applications reloadWithURLs:self.appURLs()];
    // A nonactivating panel can report the app as active while another app's
    // window still covers Settings. Always request front ordering explicitly.
    [NSApp activate];
    [self.window makeKeyAndOrderFront:nil];
    [self.window orderFrontRegardless];
}
@end
