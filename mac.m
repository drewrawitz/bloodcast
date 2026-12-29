#import "Calculator.h"
#import "DeveloperTools.h"
#import "AppIndex.h"
#import "AudioDevices.h"
#import "SystemPanes.h"
#import "EmojiPicker.h"
#import "Ports.h"
#import "Settings.h"
#import "Toast.h"
#import "AppConfig.h"
#import "Clipboard.h"
#import <Carbon/Carbon.h>
#import <sys/file.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

extern uint64_t bc_port_query(const char *, size_t);
extern uint64_t bc_emoji_shortcode(const char *, size_t);
extern uint64_t bc_interval(const char *, size_t, const char *, size_t, const char *, size_t);
extern uint64_t bc_edge(uint64_t, uint64_t);
extern uint64_t bc_rank(const char *, size_t, const char *, size_t);
extern uint64_t bc_duration(const char *, size_t);
extern bool bc_calculate(const char *, size_t, double *, size_t);

static NSString *fold(NSString *s) {
    return [s.lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch
                                                 locale:NSLocale.currentLocale];
}

static NSColor *accent(void) {
    return [NSColor colorWithSRGBRed:1 green:0.29 blue:0.33 alpha:1];
}

// Use the same inset for placeholder, text and the field editor.
@interface DurationCell : NSTextFieldCell
@end
@implementation DurationCell
- (NSRect)drawingRectForBounds:(NSRect)bounds {
    NSRect rect = [super drawingRectForBounds:bounds];
    CGFloat line = ceil(self.font.ascender - self.font.descender + self.font.leading);
    rect.origin.y = round(NSMidY(bounds) - line / 2);
    rect.size.height = line;
    return rect;
}
@end

@interface ResultsTable : NSTableView
@property(copy) NSMenu *(^contextMenu)(NSInteger);
@end
@implementation ResultsTable
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSInteger row = [self rowAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (row < 0) return nil;
    NSMenu *menu = self.contextMenu(row);
    if (menu) [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    return menu;
}
@end

@interface Panel : NSPanel
@property(copy) BOOL (^handleShortcut)(NSEvent *);
@end
@implementation Panel
- (BOOL)canBecomeKeyWindow { return YES; }

// Plain Space normally goes straight to the search field editor.
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown && event.keyCode == kVK_Space &&
        self.handleShortcut && self.handleShortcut(event)) return;
    [super sendEvent:event];
}

// The field editor in a nonactivating panel may own the keyboard while
// another app owns the menu bar. Resolve launcher actions in this window.
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.handleShortcut && self.handleShortcut(event)) return YES;
    return [super performKeyEquivalent:event];
}
@end

@interface ResultRow : NSTableRowView
@end
@implementation ResultRow
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    [[NSColor colorWithWhite:1 alpha:0.12] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0, 1) xRadius:9 yRadius:9] fill];
}
@end

@interface Entry : NSObject
@property(copy) NSString *title, *detail, *symbol, *key;
@property NSURL *url;
@property(copy) NSString *appID;
@property NSImage *thumbnail;
@property Clip *clip;
@property TCPListener *listener;
@property AudioDevice *device;
@property(copy) NSString *replacement;
@property BOOL privateSnippet;
@property(copy) void (^action)(void);
@property uint64_t score;
@property BOOL keepOpen;
@end
@implementation Entry
@end

static Entry *entry(NSString *title, NSString *detail, NSString *symbol, void (^action)(void)) {
    Entry *e = [Entry new];
    e.title = title;
    e.key = fold(title);
    e.detail = detail;
    e.symbol = symbol;
    e.action = action;
    return e;
}

static NSArray<Entry *> *applications(void) {
    NSFileManager *fs = NSFileManager.defaultManager;
    NSMutableDictionary *apps = [NSMutableDictionary dictionary];
    for (NSString *root in AppIndex.roots) {
        NSURL *dir = [NSURL fileURLWithPath:root.stringByExpandingTildeInPath];
        NSDirectoryEnumerator *files = [fs enumeratorAtURL:dir includingPropertiesForKeys:nil
            options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
            errorHandler:nil];
        for (NSURL *url in files) {
            if (files.level > 2) { [files skipDescendants]; continue; }
            if (![url.pathExtension.lowercaseString isEqual:@"app"]) continue;
            if ([root hasSuffix:@"CoreServices"] && ![url.lastPathComponent isEqual:@"Finder.app"]) continue;
            NSString *name = [fs displayNameAtPath:url.path];
            if ([name hasSuffix:@".app"]) name = name.stringByDeletingPathExtension;
            if (apps[name] || [name isEqual:@"Bloodcast"]) continue;
            Entry *e = entry(name, @"Application", nil, nil);
            e.url = url;
            e.appID = [AppConfig identifierForURL:url];
            apps[name] = e;
        }
    }
    return [apps.allValues sortedArrayUsingComparator:^NSComparisonResult(Entry *a, Entry *b) {
        return [a.title localizedStandardCompare:b.title];
    }];
}

static NSTextField *label(NSRect frame, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:@""];
    field.frame = frame;
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.usesSingleLineMode = YES;
    return field;
}

static NSImage *icon(NSString *symbol) {
    return [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
}

static void alert(NSString *title, NSString *info) {
    NSAlert *a = [NSAlert new];
    a.messageText = title;
    a.informativeText = info;
    [a runModal];
}

static Entry *systemCommand(NSString *title, NSString *symbol, AEEventID eventID) {
    NSString *detail = eventID == kAESleep ? @"Sleep immediately" : @"Confirm in macOS";
    return entry(title, detail, symbol, ^{
        ProcessSerialNumber system = {0, kSystemProcess};
        NSAppleEventDescriptor *target = [NSAppleEventDescriptor
            descriptorWithDescriptorType:typeProcessSerialNumber bytes:&system length:sizeof(system)];
        NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
            eventID:eventID targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
        NSError *error = nil;
        [event sendEventWithOptions:NSAppleEventSendNoReply | NSAppleEventSendCanInteract
                            timeout:kAEDefaultTimeout error:&error];
        if (error) alert([@"Couldn’t request " stringByAppendingString:title], error.localizedDescription);
    });
}

// Accessibility uses a top-left origin on the primary screen. AppKit uses bottom-left.
static void placeWindow(pid_t pid, NSUInteger slot) {
    if (!AXIsProcessTrusted()) {
        showToast(@"Window controls blocked · Bloodcast Settings → Shortcuts → Fix Access");
        return;
    }
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    CFTypeRef window = NULL, position = NULL, size = NULL;
    AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &window);
    CFRelease(app);
    CGPoint point;
    CGSize dimensions;
    BOOL ok = window &&
        AXUIElementCopyAttributeValue(window, kAXPositionAttribute, &position) == kAXErrorSuccess &&
        AXUIElementCopyAttributeValue(window, kAXSizeAttribute, &size) == kAXErrorSuccess &&
        AXValueGetValue(position, kAXValueCGPointType, &point) &&
        AXValueGetValue(size, kAXValueCGSizeType, &dimensions);
    if (ok) {
        CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
        NSRect current = NSMakeRect(point.x, top - point.y - dimensions.height, dimensions.width, dimensions.height);
        CGFloat best = -1;
        NSRect target = NSZeroRect;
        for (NSScreen *screen in NSScreen.screens) {
            NSRect hit = NSIntersectionRect(screen.frame, current);
            if (hit.size.width * hit.size.height > best) {
                best = hit.size.width * hit.size.height;
                target = screen.visibleFrame;
            }
        }
        if (slot < 3) {
            CGFloat left = bc_edge(target.size.width, slot);
            target.origin.x += left;
            target.size.width = bc_edge(target.size.width, slot + 1) - left;
        }
        point = CGPointMake(target.origin.x, top - NSMaxY(target));
        AXValueRef p = AXValueCreate(kAXValueCGPointType, &point);
        AXValueRef s = AXValueCreate(kAXValueCGSizeType, &target.size);
        AXUIElementSetAttributeValue(window, kAXSizeAttribute, s);
        AXError moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute, p);
        AXError resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute, s);
        ok = moved == kAXErrorSuccess && resized == kAXErrorSuccess;
        CFRelease(p);
        CFRelease(s);
    }
    if (window) CFRelease(window);
    if (position) CFRelease(position);
    if (size) CFRelease(size);
    if (!ok) showToast(@"Couldn’t move or resize the focused window");
}

typedef NS_ENUM(NSInteger, LauncherPage) {
    LauncherHome, LauncherClipboard, LauncherSnippets, LauncherProject, LauncherEmoji, LauncherPorts, LauncherAudio
};

@interface Launcher : NSObject <NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDelegate,
                               NSTableViewDataSource, NSWindowDelegate>
@property Panel *panel;
@property NSTextField *search, *footer, *hint, *empty;
@property ResultsTable *table;
@property EmojiPicker *emoji;
@property NSString *parentQuery, *activeUUID;
@property NSInteger parentRow;
@property LauncherPage portsParent;
@property Project *portScope;
@property NSArray<TCPListener *> *listeners;
@property NSObject *portRequest, *audioRequest;
@property NSArray<AudioDevice *> *devices;
@property BOOL loadingAudio;
@property NSString *audioDirection;
@property BOOL scanning, confirmingStop;
@property AppConfig *config;
@property AppIndex *index;
@property NSStatusItem *status;
@property NSArray<Entry *> *apps, *rows;
@property ClipboardHistory *history;
@property NSTimer *poll, *timer, *countdown, *clockRefresh;
@property NSInteger change;
@property LauncherPage page;
@property NSArray<Project *> *projects;
@property Project *project;
@property NSView *preview;
@property IOPMAssertionID assertion;
@property pid_t target;
@property Settings *settings;
@property NSArray<NSTextField *> *units;
@property NSImageView *cup;
- (void)toggle;
- (void)showHistory;
@end

static OSStatus hotkey(EventHandlerCallRef next, EventRef event, void *context) {
    (void)next;
    EventHotKeyID key;
    OSStatus result = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                                        NULL, sizeof(key), NULL, &key);
    if (result || key.signature != 'Bcas' || key.id >= ShortcutCount) return eventNotHandledErr;
    Launcher *launcher = (__bridge Launcher *)context;
    if (launcher.settings.recording) {
        [launcher.settings pressedWhileRecording:key.id];
        return noErr;
    }
    if (key.id == ShowLauncher) [launcher toggle];
    else if (key.id == ShowClipboard) {
        if (launcher.panel.visible && launcher.page == LauncherClipboard) [launcher.panel orderOut:nil];
        else [launcher showHistory];
    }
    else {
        pid_t pid = launcher.panel.visible ? launcher.target : NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        [launcher.panel orderOut:nil];
        placeWindow(pid, key.id - 1);
    }
    return noErr;
}

@implementation Launcher
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSImage *mark = [NSApp.applicationIconImage copy];
    mark.size = NSMakeSize(22, 22);
    mark.template = NO;
    self.status.button.image = mark;
    self.status.button.target = self;
    self.status.button.action = @selector(statusClick);
    [self.status.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    [self buildPanel];
    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallApplicationEventHandler(hotkey, 1, &type, (__bridge void *)self, NULL);
    self.config = [AppConfig new];
    NSError *migrationError = nil;
    if (![self.config importPreferences:NSUserDefaults.standardUserDefaults error:&migrationError])
        alert(@"Couldn’t load Bloodcast preferences", migrationError.localizedDescription);
    self.settings = [[Settings alloc] initWithConfig:self.config];
    __weak Launcher *owner = self;
    if (!migrationError) [self setRecording:self.config.clipboardHistoryEnabled];
    self.config.changed = ^(NSString *message) {
        if (owner.panel.visible) [owner refresh];
        showToast(message);
    };
    self.settings.appURLs = ^{ return [owner.apps valueForKey:@"url"]; };
    self.settings.changed = ^{ [owner updateTooltip]; };
    self.settings.historyEnabled = ^BOOL{ return owner.poll != nil; };
    self.settings.toggleHistory = ^{ [owner toggleHistory]; };
    self.settings.refreshApps = ^{ [owner refreshApplications]; };
    [self updateTooltip];
    self.index = [AppIndex new];
    [self.index watch:^{ [owner refreshApplications]; }];
    [self refreshApplications];
    if (self.config.showLauncherOnStartup) [self toggle];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [EmojiCatalog shared];
    });
}

- (void)refreshApplications {
    self.apps = applications();
    [self.settings applicationsDidChange];
    if (self.panel.visible && self.page == LauncherHome && self.cup.hidden && self.emoji.hidden && !self.portRequest) [self refreshKeepingSelection];
}

// Background indexing and clipboard changes shouldn't redirect Return.
- (void)refreshKeepingSelection {
    Entry *selected = self.selectedEntry;
    BOOL previewing = self.preview != nil;
    [self refresh];
    if (!selected) return;
    NSUInteger row = [self.rows indexOfObjectPassingTest:^BOOL(Entry *item, __unused NSUInteger i, __unused BOOL *stop) {
        if (selected.clip) return item.clip == selected.clip;
        if (selected.device) return item.device.input == selected.device.input &&
                                    [item.device.uid isEqual:selected.device.uid];
        return selected.url ? [item.url isEqual:selected.url] : [item.title isEqual:selected.title];
    }];
    if (row != NSNotFound) {
        [self selectRow:row];
        if (previewing) [self togglePreview:selected.clip];
    }
}

- (void)updateTooltip {
    if (self.timer) {
        self.status.button.toolTip = [@"Caffeinated until " stringByAppendingString:
            [NSDateFormatter localizedStringFromDate:self.timer.fireDate dateStyle:NSDateFormatterShortStyle
                                           timeStyle:NSDateFormatterShortStyle]];
    } else if (self.assertion) {
        self.status.button.toolTip = @"Caffeinated indefinitely";
    } else {
        self.status.button.toolTip = [@"Bloodcast   " stringByAppendingString:self.settings.shortcut];
    }
}

- (void)statusClick {
    if (NSApp.currentEvent.type != NSEventTypeRightMouseUp &&
        !(NSApp.currentEvent.modifierFlags & NSEventModifierFlagControl)) {
        [self toggle];
        return;
    }
    [self.panel orderOut:nil];
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Show Bloodcast" action:@selector(toggle) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Settings…" action:@selector(showSettings) keyEquivalent:@","].target = self;
    if (self.assertion)
        [menu addItemWithTitle:@"Decaffeinate" action:@selector(stopAwake) keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit Bloodcast" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(self.status.button.bounds))
                           inView:self.status.button];
}

- (void)reloadConfig {
    BOOL previous = self.config.clipboardHistoryEnabled;
    [self.config reload];
    [self.settings reload];
    if (previous != self.config.clipboardHistoryEnabled) [self setRecording:self.config.clipboardHistoryEnabled];
}

- (void)showSettings {
    [self reloadConfig];
    [self.panel orderOut:nil];
    [self.settings show];
}

- (void)buildPanel {
    self.panel = [[Panel alloc] initWithContentRect:NSMakeRect(0, 0, 660, 450)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.panel.delegate = self;
    self.panel.level = NSFloatingWindowLevel;
    self.panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    self.panel.opaque = NO;
    self.panel.backgroundColor = NSColor.clearColor;
    self.panel.hasShadow = YES;
    self.panel.hidesOnDeactivate = NO;
    NSView *body = [NSView new];
    body.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    body.wantsLayer = YES;
    body.layer.backgroundColor = [NSColor colorWithSRGBRed:0.135 green:0.134 blue:0.148 alpha:1].CGColor;
    body.layer.cornerRadius = 18;
    body.layer.masksToBounds = YES;
    body.layer.borderWidth = 1;
    body.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.16].CGColor;
    self.panel.contentView = body;
    NSImageView *glass = [NSImageView imageViewWithImage:icon(@"magnifyingglass")];
    glass.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:20 weight:NSFontWeightMedium];
    glass.frame = NSMakeRect(21, 402, 24, 24);
    glass.contentTintColor = NSColor.secondaryLabelColor;
    [body addSubview:glass];
    self.search = [[NSTextField alloc] initWithFrame:NSMakeRect(58, 397, 580, 32)];
    self.search.bordered = NO;
    self.search.drawsBackground = NO;
    self.search.font = [NSFont systemFontOfSize:23 weight:NSFontWeightRegular];
    self.search.focusRingType = NSFocusRingTypeNone;
    self.search.delegate = self;
    self.search.automaticTextCompletionEnabled = NO;
    [body addSubview:self.search];
    self.cup = [NSImageView imageViewWithImage:icon(@"cup.and.saucer.fill")];
    self.cup.frame = NSMakeRect(298, 402, 24, 24);
    self.cup.contentTintColor = accent();
    self.cup.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightMedium];
    [body addSubview:self.cup];
    NSMutableArray *fields = [NSMutableArray array];
    for (NSString *name in @[@"Hours", @"Minutes", @"Seconds"]) {
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(334 + 104 * fields.count, 399, 97, 30)];
        field.cell = [[DurationCell alloc] initTextCell:@""];
        field.editable = YES;
        field.bezeled = YES;
        field.usesSingleLineMode = YES;
        field.placeholderString = name;
        field.bezelStyle = NSTextFieldRoundedBezel;
        field.font = [NSFont systemFontOfSize:16];
        field.alignment = NSTextAlignmentCenter;
        field.delegate = self;
        [field setAccessibilityLabel:name];
        [fields addObject:field];
        [body addSubview:field];
    }
    self.units = fields;
    for (int y = 40; y <= 380; y += 340) {
        NSBox *line = [NSBox new];
        line.boxType = NSBoxSeparator;
        line.frame = NSMakeRect(0, y, 660, 1);
        [body addSubview:line];
    }
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, 49, 640, 322)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    self.table = [[ResultsTable alloc] initWithFrame:scroll.bounds];
    __weak Launcher *owner = self;
    self.table.contextMenu = ^NSMenu *(NSInteger row) {
        return [owner actionsForRow:row];
    };
    self.panel.handleShortcut = ^BOOL(NSEvent *event) { return [owner handleShortcut:event]; };
    self.table.headerView = nil;
    self.table.style = NSTableViewStylePlain;
    self.table.backgroundColor = NSColor.clearColor;
    self.table.intercellSpacing = NSZeroSize;
    self.table.rowHeight = 46;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"result"];
    column.width = 640;
    [self.table addTableColumn:column];
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.target = self;
    self.table.action = @selector(choose);
    scroll.documentView = self.table;
    [body addSubview:scroll];
    self.emoji = [[EmojiPicker alloc] initWithFrame:scroll.frame defaults:NSUserDefaults.standardUserDefaults];
    self.emoji.hidden = YES;
    self.emoji.selectionChanged = ^{ [owner updateHint]; };
    self.emoji.choose = ^(NSString *glyph, BOOL paste) {
        [owner.panel orderOut:nil];
        [owner copyText:glyph concealed:NO paste:paste];
    };
    [body addSubview:self.emoji];
    self.empty = label(NSMakeRect(20, 200, 620, 22), 16, NSFontWeightMedium, NSColor.secondaryLabelColor);
    self.empty.alignment = NSTextAlignmentCenter;
    [body addSubview:self.empty];
    NSImageView *brand = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    brand.frame = NSMakeRect(17, 8, 24, 24);
    [body addSubview:brand];
    self.footer = label(NSMakeRect(45, 11, 363, 18), 13, NSFontWeightMedium, NSColor.secondaryLabelColor);
    self.hint = label(NSMakeRect(410, 11, 228, 18), 13, NSFontWeightMedium, NSColor.secondaryLabelColor);
    self.hint.alignment = NSTextAlignmentRight;
    [body addSubview:self.footer];
    [body addSubview:self.hint];
    for (NSView *view in body.subviews) {
        if (NSMinY(view.frame) >= 379) view.autoresizingMask = NSViewMinYMargin;
    }
    scroll.autoresizingMask = NSViewHeightSizable;
}

- (void)toggle {
    if (self.panel.visible) { [self.panel orderOut:nil]; return; }
    [self resetInterval];
    [self reloadConfig];
    self.projects = [Project discover:self.config.projectDirectories];
    self.target = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    self.page = LauncherHome;
    self.search.stringValue = @"";
    [self refresh];
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens)
        if (NSPointInRect(NSEvent.mouseLocation, candidate.frame)) screen = candidate;
    NSRect area = screen.visibleFrame;
    [self.panel setFrameOrigin:NSMakePoint(round(NSMidX(area) - 330),
        round(NSMinY(area) + (area.size.height - 450) * 0.6))];
    [self.panel makeKeyAndOrderFront:nil];
    [self.panel makeFirstResponder:self.search];
}

- (void)windowDidResignKey:(NSNotification *)notification {
    if (self.confirmingStop) return;
    [self leavePorts];
    [self leaveAudio];
    [self.countdown invalidate];
    [self.clockRefresh invalidate];
    [self closePreview];
    [self.panel orderOut:nil];
    if (self.page != LauncherHome) {
        self.rows = @[];
        [self.table reloadData];
    }
}

- (void)copyText:(NSString *)text concealed:(BOOL)concealed paste:(BOOL)paste {
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setString:text forType:NSPasteboardTypeString];
    if (concealed) [item setData:[NSData data] forType:@"org.nspasteboard.ConcealedType"];
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    [board clearContents];
    if (![board writeObjects:@[item]]) { showToast(@"Couldn’t copy text"); return; }
    if (paste) [self pasteFrom:board];
    else showToast(@"Copied to clipboard");
}

- (void)releaseAssertion {
    [self.timer invalidate];
    self.timer = nil;
    if (self.assertion) IOPMAssertionRelease(self.assertion);
    self.assertion = 0;
    [self updateTooltip];
    if (self.panel.visible && self.page == LauncherHome) [self refresh];
}

- (void)stopAwake {
    [self releaseAssertion];
    showToast(@"Decaffeinated");
}

- (void)awake:(uint64_t)seconds {
    [self releaseAssertion];
    IOPMAssertionID token;
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep,
        kIOPMAssertionLevelOn, CFSTR("Bloodcast Caffeinate"), &token) != kIOReturnSuccess) {
        alert(@"Couldn’t start Caffeinate", @"macOS rejected the power assertion.");
        return;
    }
    self.assertion = token;
    if (seconds) {
        self.timer = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(__unused NSTimer *timer) {
            [self releaseAssertion];
            showToast(@"Caffeinate timer finished");
        }];
    }
    [self updateTooltip];
    showToast(self.status.button.toolTip);
}

- (void)updateCountdown {
    if (self.portRequest) return;
    NSInteger left = MAX(0, (NSInteger)ceil(self.timer.fireDate.timeIntervalSinceNow));
    NSString *remaining = left >= 3600
        ? [NSString stringWithFormat:@"%ldh %02ldm %02lds", left / 3600, left / 60 % 60, left % 60]
        : [NSString stringWithFormat:@"%ldm %02lds", left / 60, left % 60];
    self.footer.stringValue = [NSString stringWithFormat:@"Caffeinated   ·   %@ left", remaining];
}

- (void)addCaffeinateCommands:(NSMutableArray<Entry *> *)items {
    __weak Launcher *owner = self;
    if (self.assertion)
        [items addObject:entry(@"Decaffeinate", @"Stop keeping awake", @"moon", ^{ [owner stopAwake]; })];
    if (self.timer) {
        [items addObject:entry(@"Extend Caffeinate", @"+15 minutes", @"plus.circle", ^{
            if (!owner.timer.valid) return;
            owner.timer.fireDate = [owner.timer.fireDate dateByAddingTimeInterval:15 * 60];
            [owner updateTooltip];
            showToast(owner.status.button.toolTip);
        })];
    }
    if (!self.assertion || self.timer)
        [items addObject:entry(@"Caffeinate", @"Until stopped", @"cup.and.saucer", ^{ [owner awake:0]; })];
}

- (void)capture {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    if (board.changeCount == self.change) return;
    self.change = board.changeCount;
    if (![self.history captureFrom:board]) return;
    if (self.page == LauncherClipboard && self.panel.visible) [self refreshKeepingSelection];
}

- (void)toggleHistory {
    BOOL enable = !self.poll;
    // A failed settings write must never prevent the user from stopping capture.
    if (!enable) [self setRecording:NO];
    NSError *error = nil;
    if (![self.config saveClipboardHistoryEnabled:enable error:&error]) {
        alert(enable ? @"Couldn’t enable clipboard history" : @"History stopped, but the change couldn’t be saved",
              error.localizedDescription);
        return;
    }
    if (enable) [self setRecording:YES];
}

- (void)setRecording:(BOOL)enabled {
    NSFileManager *fs = NSFileManager.defaultManager;
    NSURL *support = [fs URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *file = [support URLByAppendingPathComponent:@"Bloodcast/Clipboard/history.sqlite"];
    NSError *error = nil;
    if (!enabled) {
        [self.poll invalidate];
        self.poll = nil;
        self.history = nil;
        if (![fs removeItemAtURL:file error:&error] && error.code != NSFileNoSuchFileError)
            alert(@"Couldn’t remove saved clipboard history", error.localizedDescription);
    } else if (!self.poll) {
        self.history = [[ClipboardHistory alloc] initWithFile:file error:&error];
        if (!self.history) {
            alert(@"Couldn’t open clipboard history", error.localizedDescription);
            return;
        }
        self.history.saveFailed = ^{ showToast(@"Couldn’t save clipboard history"); };
        self.change = NSPasteboard.generalPasteboard.changeCount;
        self.poll = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(__unused NSTimer *timer) {
            [self capture];
        }];
    }
}

- (void)showHistory {
    if (!self.panel.visible) [self toggle];
    [self showPage:LauncherClipboard];
}

- (void)showPage:(LauncherPage)page {
    [self.panel makeFirstResponder:self.search];
    self.page = page;
    self.search.stringValue = @"";
    [self refresh];
}

- (NSArray<Entry *> *)commandsForQuery:(NSString *)query {
    __weak Launcher *owner = self;
    NSMutableArray *items = [NSMutableArray array];
    Entry *clips = entry(@"Clipboard History", [self.settings shortcutLabel:ShowClipboard], @"clipboard", ^{ [owner showHistory]; });
    clips.keepOpen = YES;
    [items addObject:clips];
    Entry *snippets = entry(@"Bloodcast Snippets", @"Browse and copy", @"text.quote", ^{
        [owner showPage:LauncherSnippets];
    });
    snippets.keepOpen = YES;
    [items addObject:snippets];
    Entry *emoji = entry(@"Emoji", @"Search and copy", @"face.smiling", ^{
        owner.parentQuery = owner.search.stringValue;
        owner.parentRow = owner.table.selectedRow;
        [owner showPage:LauncherEmoji];
    });
    emoji.keepOpen = YES;
    [items addObject:emoji];
    [items addObject:[self portsEntry:nil]];
    [self addCaffeinateCommands:items];
    Entry *settings = entry(@"Settings", @"⌘ ,", @"gearshape", ^{ [owner showSettings]; });
    settings.keepOpen = YES; // showSettings dismisses the panel for all entry points.
    [items addObject:settings];
    NSArray *symbols = @[@"rectangle.lefthalf.inset.filled", @"rectangle.center.inset.filled",
                         @"rectangle.righthalf.inset.filled", @"arrow.up.left.and.arrow.down.right"];
    for (NSUInteger i = 0; i < symbols.count; i++)
        [items addObject:entry([Shortcut titleFor:i + FirstThird], [self.settings shortcutLabel:i + FirstThird], symbols[i], ^{ placeWindow(owner.target, i); })];
    if (!query.length) return items;
    Entry *picker = entry(@"Color Picker", @"Copy hex", @"eyedropper", ^{
        [[NSColorSampler new] showSamplerWithSelectionHandler:^(NSColor *color) {
            if (!color) return;
            NSString *hex = hexForColor(color);
            if (hex) [owner copyText:hex concealed:NO paste:NO];
            else showToast(@"Couldn’t convert color to sRGB");
        }];
    });
    if ([@[@"color", @"pick color", @"eyedropper", @"pick colour", @"colour picker"] containsObject:query])
        picker.key = query;
    if (query.length >= 3) [items addObject:picker];
    Entry *audio = [self audioEntry:@"Audio Devices" direction:@""];
    if ([query isEqual:@"audio"]) audio.key = query;
    [items addObject:audio];
    Entry *input = [self audioEntry:@"Audio Input" direction:@"input"];
    Entry *output = [self audioEntry:@"Audio Output" direction:@"output"];
    if ([@[@"mic", @"microphone", @"input"] containsObject:query]) input.key = query;
    if ([@[@"speakers", @"output", @"headphones"] containsObject:query]) output.key = query;
    [items addObjectsFromArray:@[input, output]];
    [items addObject:systemCommand(@"Sleep", @"moon.fill", kAESleep)];
    [items addObject:systemCommand(@"Restart", @"arrow.clockwise", kAEShowRestartDialog)];
    [items addObject:systemCommand(@"Shut Down", @"power", kAEShowShutdownDialog)];
    [items addObject:systemCommand(@"Log Out", @"rectangle.portrait.and.arrow.right", kAELogOut)];
    Entry *quicklinks = entry(@"Quicklinks", @"Open Settings", @"link", ^{
        [owner showSettings];
        [owner.settings selectQuicklinks];
    });
    quicklinks.keepOpen = YES;
    [items addObject:quicklinks];
    if (self.poll) {
        [items addObject:entry(@"Clear Clipboard History", @"Forget all entries", @"trash", ^{
            if ([owner.history clear]) showToast(@"Clipboard history cleared");
        })];
        [items addObject:entry(@"Disable Clipboard History", @"Stop and clear", @"clipboard", ^{
            [owner toggleHistory];
        })];
    }
    [items addObject:entry(@"Refresh Applications", @"Rescan folders", @"arrow.clockwise", ^{
        [owner refreshApplications];
    })];
    [items addObject:entry(@"Quit Bloodcast", @"⌘ Q", @"power", ^{ [NSApp terminate:nil]; })];
    return items;
}

- (void)resetInterval {
    for (NSTextField *field in self.units) if (field.stringValue.length) field.stringValue = @"";
}

- (void)addTimerResults:(NSMutableArray<Entry *> *)results {
    __weak Launcher *owner = self;
    NSString *hours = self.units[0].stringValue;
    NSString *minutes = self.units[1].stringValue;
    NSString *seconds = self.units[2].stringValue;
    const char *h = hours.UTF8String, *m = minutes.UTF8String, *s = seconds.UTF8String;
    uint64_t total = bc_interval(h, strlen(h), m, strlen(m), s, strlen(s));
    BOOL empty = !hours.length && !minutes.length && !seconds.length;
    NSString *title = @"Caffeinate for…";
    if (total) {
        NSMutableArray *parts = [NSMutableArray array];
        if (total / 3600) [parts addObject:[NSString stringWithFormat:@"%lluh", total / 3600]];
        if (total / 60 % 60) [parts addObject:[NSString stringWithFormat:@"%llum", total / 60 % 60]];
        if (total % 60) [parts addObject:[NSString stringWithFormat:@"%llus", total % 60]];
        title = [@"Caffeinate for " stringByAppendingString:[parts componentsJoinedByString:@" "]];
    } else if (!empty) {
        title = @"Enter a duration from 1 second to 365 days";
        [self.countdown invalidate];
        self.footer.stringValue = @"Whole numbers only   ·   Minutes and seconds 0–59";
    }
    Entry *timer = entry(title, total ? @"Keep awake" : @"Set duration", @"timer", ^{
        if (total) [owner awake:total];
        else [owner.panel makeFirstResponder:owner.units.firstObject];
    });
    timer.keepOpen = !total;
    [results addObject:timer];
    [self addCaffeinateCommands:results];
}

static Entry *quicklinkEntry(NSURL *url, NSString *alias) {
    NSString *title = [url.absoluteString substringFromIndex:url.scheme.length + 3];
    NSString *detail = alias ? [@"Quicklink · " stringByAppendingString:alias] : @"Quicklink";
    return entry(title.stringByRemovingPercentEncoding ?: title, detail, @"link", ^{
        if (![NSWorkspace.sharedWorkspace openURL:url]) showToast(@"Couldn’t open quicklink");
    });
}

// Only complete a single alias. Once arguments follow, require the exact alias.
- (void)addQuicklinkMatches:(NSMutableArray<Entry *> *)results query:(NSString *)query excluding:(NSURL *)exact {
    if (!query.length || [query rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
    const char *q = query.UTF8String;
    for (NSString *group in [self.config.quicklinks.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *best = nil;
        uint64_t score = 0;
        for (NSString *alias in [AppConfig parseAliases:group]) {
            NSString *name = fold(alias);
            const char *bytes = name.UTF8String;
            uint64_t rank = bc_rank(bytes, strlen(bytes), q, strlen(q));
            // Prefer user-defined prefixes over app prefixes, including the 40-point usage boost.
            if ([name hasPrefix:query]) rank += 41;
            if (rank > score) { best = alias; score = rank; }
        }
        if (!best) continue;
        NSURL *url = [self.config quicklinkForInput:best];
        if (!url || [url isEqual:exact]) continue;
        Entry *match = quicklinkEntry(url, best);
        match.score = score;
        [results addObject:match];
    }
}

- (Entry *)audioEntry:(NSString *)title direction:(NSString *)direction {
    __weak Launcher *owner = self;
    BOOL input = [direction isEqual:@"input"];
    Entry *item = entry(title, input ? @"Switch microphone" : direction.length ? @"Switch speakers" : @"Input and output",
                        input ? @"mic" : direction.length ? @"speaker.wave.2" : @"headphones", ^{
        owner.parentQuery = owner.search.stringValue;
        owner.parentRow = owner.table.selectedRow;
        owner.audioDirection = direction;
        [owner showPage:LauncherAudio];
    });
    item.keepOpen = YES;
    if (input) item.key = @"audio input microphone mic";
    else if (direction.length) item.key = @"audio output speakers headphones";
    return item;
}

- (void)leaveAudio {
    self.audioRequest = nil;
    self.devices = nil;
    self.loadingAudio = NO;
    self.audioDirection = nil;
}

- (void)loadAudio {
    NSObject *request = [NSObject new];
    self.audioRequest = request;
    self.loadingAudio = YES;
    self.devices = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *devices = AudioDevices.available;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.audioRequest != request) return;
            self.devices = devices;
            self.loadingAudio = NO;
            [self refresh];
        });
    });
}

- (void)addAudioDevices:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    if (!self.audioRequest) [self loadAudio];
    self.footer.stringValue = self.audioDirection.length ?
        [@"Audio " stringByAppendingString:self.audioDirection.capitalizedString] : @"Audio Devices";
    self.search.placeholderString = @"Search audio devices";
    self.empty.stringValue = self.loadingAudio ? @"Finding audio devices…" : !self.devices ?
        @"Couldn’t read audio devices" : self.devices.count ? @"No matching devices" : @"No audio devices available";
    for (AudioDevice *device in self.devices) {
        NSString *kind = device.input ? @"Input" : @"Output";
        if (self.audioDirection.length && ![self.audioDirection isEqual:kind.lowercaseString]) continue;
        if (![device matches:query]) continue;
        NSString *detail = device.current ? [@"✓  Current " stringByAppendingString:kind] : kind;
        Entry *item = entry(device.name, detail, device.input ? @"mic" : @"speaker.wave.2", ^{
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                BOOL ok = [AudioDevices selectDevice:device];
                dispatch_async(dispatch_get_main_queue(), ^{
                    showToast([NSString stringWithFormat:@"%@ · %@", ok ? kind : @"Couldn’t switch device", device.name]);
                });
            });
        });
        item.device = device;
        [results addObject:item];
    }
}

- (void)addSystemPanes:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    if (query.length < 3) return;
    for (SystemPane *pane in SystemPane.all) {
        NSUInteger score = [pane scoreForQuery:query];
        if (!score) continue;
        Entry *item = entry(pane.title, @"System Settings", pane.symbol, ^{
            if (![NSWorkspace.sharedWorkspace openURL:pane.url]) showToast(@"Couldn’t open System Settings");
        });
        item.score = score;
        [results addObject:item];
    }
}

- (Entry *)portsEntry:(Project *)scope {
    __weak Launcher *owner = self;
    Entry *item = entry(@"Ports", scope.name ?: @"Listening TCP ports", @"network", ^{
        owner.parentQuery = owner.search.stringValue;
        owner.parentRow = owner.table.selectedRow;
        owner.portsParent = owner.page;
        owner.portScope = scope;
        [owner showPage:LauncherPorts];
    });
    item.keepOpen = YES;
    return item;
}

- (void)leavePorts {
    self.portRequest = nil;
    self.listeners = nil;
    self.portScope = nil;
    self.scanning = NO;
}

- (void)scanPortsAfterStopping:(TCPListener *)target force:(BOOL)force {
    NSObject *request = [NSObject new];
    self.portRequest = request;
    self.scanning = YES;
    NSArray *projects = self.projects;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = [target stopWithForce:force];
        if (target && !error) [NSThread sleepForTimeInterval:1];
        NSArray *snapshot = [TCPListener scan:projects];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (request != self.portRequest) return;
            self.scanning = NO;
            self.listeners = snapshot;
            [self refresh];
            if (target) showToast(error ?: [target outcome:snapshot]);
        });
    });
}

- (void)addListeners:(NSMutableArray<Entry *> *)results query:(NSString *)query exact:(int)port {
    if (!self.portRequest) [self scanPortsAfterStopping:nil force:NO];
    self.search.placeholderString = self.portScope ?
        [NSString stringWithFormat:@"%@ · Search ports", self.portScope.name] : @"Search ports, processes, PIDs or projects";
    self.empty.stringValue = self.scanning ? @"Looking for TCP listeners…" :
        !self.listeners ? @"Couldn’t scan TCP listeners. Press ⌘R to retry." :
        port ? [NSString stringWithFormat:@"No visible TCP listener on :%d", port] :
        query.length ? @"No matching TCP listeners" : @"No visible TCP listeners";
    for (TCPListener *listener in self.listeners) {
        if (self.portScope && listener.project != self.portScope) continue;
        if (port ? listener.port != port : ![listener matches:query]) continue;
        Entry *item = entry([NSString stringWithFormat:@":%d", listener.port],
                            [listener.hosts componentsJoinedByString:@", "], nil, nil);
        item.listener = listener;
        [results addObject:item];
    }
}

- (void)inspectListener:(TCPListener *)listener {
    if (self.preview) { [self closePreview]; return; }
    NSScrollView *scroll = self.table.enclosingScrollView;
    NSScrollView *preview = [[NSScrollView alloc] initWithFrame:scroll.frame];
    preview.drawsBackground = NO;
    preview.hasVerticalScroller = YES;
    preview.scrollerStyle = NSScrollerStyleOverlay;
    NSView *body = [NSView new];
    NSArray *names = @[@"Process", @"Executable", @"Project", @"Directory", [NSString stringWithFormat:@"TCP :%d", listener.port], @"All TCP ports"];
    NSArray *values = @[[NSString stringWithFormat:@"%@   ·   PID %d", listener.process, listener.pid],
        listener.executable ?: @"Unavailable", listener.project.name ?: @"No matching project",
        listener.directory ?: @"Unavailable", [listener.hosts componentsJoinedByString:@", "],
        [listener.ports componentsJoinedByString:@", "]];
    CGFloat y = 12;
    for (NSInteger i = names.count - 1; i >= 0; i--) {
        NSTextField *value = [NSTextField wrappingLabelWithString:values[i]];
        value.font = [NSFont systemFontOfSize:15 weight:NSFontWeightMedium];
        value.lineBreakMode = NSLineBreakByCharWrapping;
        CGFloat height = ceil([value.cell cellSizeForBounds:NSMakeRect(0, 0, 460, CGFLOAT_MAX)].height);
        value.frame = NSMakeRect(150, y, 460, height);
        [body addSubview:value];
        NSTextField *key = label(NSMakeRect(14, y + height - 19, 128, 19), 14, NSFontWeightRegular, NSColor.secondaryLabelColor);
        key.stringValue = names[i];
        key.alignment = NSTextAlignmentRight;
        [body addSubview:key];
        y += height + 30;
    }
    body.frame = NSMakeRect(0, 0, 620, y);
    preview.documentView = body;
    preview.menu = [self listenerMenu:listener];
    [body scrollPoint:NSMakePoint(0, y)];
    scroll.hidden = YES;
    self.preview = preview;
    [self.panel.contentView addSubview:preview];
    [self updateHint];
}

- (NSMenu *)listenerMenu:(TCPListener *)listener {
    NSMenu *menu = [NSMenu new];
    NSArray *titles = @[@"Copy Address", @"Copy PID", @"Copy curl", @"Open as HTTP", @"Stop…", @"Force Stop…"];
    SEL actions[] = {@selector(copyAddress:), @selector(copyPID:), @selector(copyCurl:),
                     @selector(openHTTP:), @selector(confirmStop:), @selector(confirmForceStop:)};
    for (NSUInteger i = 0; i < titles.count; i++) {
        if (i == 4) {
            if (!listener.canStop || self.scanning) break;
            [menu addItem:NSMenuItem.separatorItem];
        }
        NSMenuItem *item = [menu addItemWithTitle:titles[i] action:actions[i] keyEquivalent:@""];
        item.target = self;
        item.representedObject = listener;
    }
    return menu;
}

- (void)copyAddress:(NSMenuItem *)item { [self copyText:[(TCPListener *)item.representedObject address] concealed:NO paste:NO]; }
- (void)copyPID:(NSMenuItem *)item {
    TCPListener *row = item.representedObject;
    [self copyText:@(row.pid).stringValue concealed:NO paste:NO];
}
- (void)copyCurl:(NSMenuItem *)item {
    NSString *command = [NSString stringWithFormat:@"curl 'http://%@/'", [(TCPListener *)item.representedObject address]];
    [self copyText:command concealed:NO paste:NO];
}
- (void)openHTTP:(NSMenuItem *)item {
    NSString *url = [@"http://" stringByAppendingString:[(TCPListener *)item.representedObject address]];
    [self.panel orderOut:nil];
    if (![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]]) showToast(@"Couldn’t open address");
}

- (void)confirmStop:(NSMenuItem *)item { [self confirmListener:item.representedObject force:NO]; }
- (void)confirmForceStop:(NSMenuItem *)item { [self confirmListener:item.representedObject force:YES]; }

- (void)confirmListener:(TCPListener *)row force:(BOOL)force {
    if (self.scanning || ![self.listeners containsObject:row] || !row.canStop) return;
    NSString *verb = force ? @"Force Stop" : @"Stop";
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSString stringWithFormat:@"%@ %@ (PID %d)?", verb, row.process, row.pid];
    alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@ affects the entire process, including TCP ports %@.%@",
        row.executable, force ? @"SIGKILL" : @"SIGTERM", [row.ports componentsJoinedByString:@", "],
        force ? @" Unsaved work may be lost." : @""];
    [alert addButtonWithTitle:@"Cancel"].keyEquivalent = @"\r";
    [alert addButtonWithTitle:verb].hasDestructiveAction = YES;
    self.confirmingStop = YES;
    alert.window.level = self.panel.level + 1;
    [NSApp activate];
    NSModalResponse response = [alert runModal];
    self.confirmingStop = NO;
    if (![self.listeners containsObject:row]) return;
    [self.panel makeKeyAndOrderFront:nil];
    if (response != NSAlertSecondButtonReturn) return;
    [self scanPortsAfterStopping:row force:force];
    [self refresh];
}

- (void)addCommands:(Project *)project results:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    BOOL offerPorts = [@"ports" containsString:query] || !query.length;
    for (NSDictionary *cmd in project.commands) {
        if ([fold(cmd[@"name"]) isEqual:@"ports"]) offerPorts = NO;
        NSString *name = cmd[@"name"];
        if (query.length && ![fold(name) containsString:query]) continue;
        NSString *detail = self.page == LauncherHome ? project.name : (cmd[@"url"] ? @"Open" : @"Run");
        NSString *symbol = cmd[@"icon"] ?: (cmd[@"url"] ? @"link" : @"terminal");
        Entry *item = entry(name, detail, symbol, ^{ [project performCommand:cmd]; });
        item.score = [item.key hasPrefix:query] ? 1100 : 1050;
        [results addObject:item];
    }
    if (offerPorts) {
        Entry *ports = [self portsEntry:project];
        ports.score = 1049;
        [results addObject:ports];
    }
}

- (void)addProjects:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    __weak Launcher *owner = self;
    for (Project *project in self.projects) {
        Entry *item = entry(project.name, @"Project  ›", project.icon, ^{
            owner.project = project;
            [owner showPage:LauncherProject];
        });
        item.keepOpen = YES;
        NSString *prefix = nil;
        for (NSString *alias in [project.aliases arrayByAddingObject:project.name]) {
            NSString *key = fold(alias);
            uint64_t rank = bc_rank(key.UTF8String, strlen(key.UTF8String), query.UTF8String, strlen(query.UTF8String));
            item.score = MAX(item.score, [key isEqual:query] ? UINT64_MAX : rank);
            if (key.length > prefix.length && [query hasPrefix:[key stringByAppendingString:@" "]]) prefix = key;
        }
        if (item.score) [results addObject:item];
        if (prefix && item.score != UINT64_MAX) {
            NSString *filter = [[query substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            [self addCommands:project results:results query:filter];
        }
    }
}

- (BOOL)claimedQuery:(NSString *)query {
    for (NSString *app in self.config.configuredApps) {
        if ([self.config isHidden:app]) continue;
        for (NSString *alias in [self.config aliasesFor:app])
            if ([fold(alias) isEqual:query]) return YES;
    }
    for (Project *project in self.projects) {
        for (NSString *name in [project.aliases arrayByAddingObject:project.name]) {
            NSString *key = fold(name);
            if ([query isEqual:key] || [query hasPrefix:[key stringByAppendingString:@" "]]) return YES;
        }
    }
    return NO;
}

// Explicit shortcuts belong to the user. Only route unclaimed Home queries
// to the inline picker. Global snippet expansion runs outside Bloodcast.
- (NSString *)inlineEmojiQuery:(NSString *)query {
    const char *bytes = query.UTF8String;
    NSUInteger length = bc_emoji_shortcode(bytes, strlen(bytes));
    if (!length && ![query hasPrefix:@"emoji "]) return nil;
    if ([self claimedQuery:query]) return nil;
    if (length) return [query substringWithRange:NSMakeRange(1, length)];
    return [[query substringFromIndex:6] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (void)setPanelHeight:(CGFloat)height {
    NSRect frame = self.panel.frame;
    if (height == NSHeight(frame)) return;
    frame.origin.y = NSMaxY(frame) - height;
    frame.size.height = height;
    [self.panel setFrame:frame display:NO];
}

- (void)refresh {
    [self closePreview];
    __weak Launcher *owner = self;
    NSString *query = fold([self.search.stringValue stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    [self.countdown invalidate];
    [self.clockRefresh invalidate];
    if (self.timer && self.page == LauncherHome) {
        [self updateCountdown];
        self.countdown = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer) {
            [owner updateCountdown];
        }];
    }
    NSURL *quicklink = self.page == LauncherHome ? [self.config quicklinkForInput:self.search.stringValue] : nil;
    if (self.page != LauncherHome || ![query isEqual:@"uuid"]) self.activeUUID = nil;
    int exactPort = self.page == LauncherHome && !quicklink ? (int)bc_port_query(query.UTF8String, strlen(query.UTF8String)) : 0;
    if (exactPort && [self claimedQuery:query]) exactPort = 0;
    BOOL ports = self.page == LauncherPorts || exactPort;
    BOOL inlineAudio = self.page == LauncherHome && !quicklink && [query hasPrefix:@"audio "] &&
                       ![query isEqual:@"audio settings"] && ![query isEqual:@"audio devices"] &&
                       ![self claimedQuery:query];
    BOOL audio = self.page == LauncherAudio || inlineAudio;
    if (!audio && self.audioRequest) [self leaveAudio];
    if (!ports && self.portRequest) [self leavePorts];
    BOOL timed = !quicklink && self.page == LauncherHome && query.length >= 3 && [@"caffeinate for" hasPrefix:query];
    self.cup.hidden = !timed;
    [self.search setFrameSize:NSMakeSize(timed ? 234 : 580, 32)];
    for (NSTextField *field in self.units) field.hidden = !timed;
    if (!timed) [self resetInterval];
    NSString *emojiQuery = self.page == LauncherEmoji ? query : nil;
    if (self.page == LauncherHome && !quicklink) emojiQuery = [self inlineEmojiQuery:query];
    self.table.enclosingScrollView.hidden = emojiQuery != nil;
    self.emoji.hidden = emojiQuery == nil;
    if (emojiQuery) {
        self.rows = @[];
        [self.table reloadData];
        self.search.placeholderString = @"Search emoji";
        CGFloat available = NSMaxY(self.panel.frame) - NSMinY(self.panel.screen.visibleFrame) - 12;
        [self.emoji filter:emojiQuery];
        CGFloat height = MAX(450, MIN(558, available));
        // Keep the picker stable while typing, but fit inline shortcuts to their hits.
        if (self.page == LauncherHome) height = MIN(height, 128 + MAX(50, self.emoji.resultsHeight));
        [self setPanelHeight:height];
        self.empty.stringValue = @"No matching emoji";
        self.empty.hidden = self.emoji.selected != nil;
        self.empty.frameOrigin = NSMakePoint(20, NSMidY(self.emoji.frame) - 11);
        return;
    }
    self.empty.frameOrigin = NSMakePoint(20, 200);
    NSMutableArray<Entry *> *results = [NSMutableArray array];
    self.table.rowHeight = self.page == LauncherSnippets ? 53 : 46;
    TCPListener *selected = self.selectedEntry.listener;
    if (audio) {
        [self addAudioDevices:results query:inlineAudio ? [query substringFromIndex:6] : query];
    } else if (ports) {
        [self addListeners:results query:query exact:exactPort];
    } else if (self.page == LauncherProject) {
        self.search.placeholderString = [@"Search " stringByAppendingString:self.project.name];
        self.footer.stringValue = [self.project.name stringByAppendingString:@"    ·    esc to go back"];
        [self addCommands:self.project results:results query:query];
        self.empty.stringValue = @"No matching commands";
    } else if (self.page == LauncherSnippets) {
        self.search.placeholderString = @"Search snippets";
        self.footer.stringValue = @"Bloodcast Snippets    ·    esc to go back";
        NSDictionary *snippets = self.config.snippets;
        for (NSString *trigger in [snippets.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
            NSString *text = snippets[trigger];
            if (query.length && ![trigger localizedStandardContainsString:query] &&
                ![text localizedStandardContainsString:query]) continue;
            BOOL local = [self.config isPrivateSnippet:trigger];
            NSString *preview = [[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
                                  componentsJoinedByString:@" "];
            Entry *snippet = entry(trigger, preview, local ? @"lock.fill" : @"text.quote", nil);
            snippet.replacement = text;
            snippet.privateSnippet = local;
            [results addObject:snippet];
        }
        self.empty.stringValue = snippets.count ? @"No matching snippets" : @"Add snippets in Settings → Snippets";
    } else if (self.page == LauncherClipboard) {
        self.search.placeholderString = @"Search clipboard history";
        self.footer.stringValue = @"Clipboard History    ·    esc to go back";
        if (!self.poll) {
            [results addObject:entry(@"Enable Clipboard History", @"Text and images", @"clipboard", ^{
                [owner toggleHistory];
                [owner refresh];
            })];
        }
        results.firstObject.keepOpen = YES;
        for (Clip *clip in self.history.items) {
            if (query.length && ![clip matches:query]) continue;
            Entry *result = entry(clip.title, @"Paste", @"doc.on.clipboard", nil);
            result.clip = clip;
            result.thumbnail = clip.thumbnail;
            [results addObject:result];
        }
        self.empty.stringValue = self.history.items.count ? @"No matching clips" : @"Newly copied text and images will appear here";
    } else {
        self.search.placeholderString = @"Search apps, commands, quicklinks, or calculate";
        if (!self.timer) self.footer.stringValue = self.status.button.toolTip ?: @"Bloodcast";
        self.empty.stringValue = @"No matching apps or commands";
        const char *q = query.UTF8String;
        size_t length = strlen(q);
        NSString *preferred = [self.index preferredAppForQuery:query];
        for (Entry *e in [[self commandsForQuery:query] arrayByAddingObjectsFromArray:self.apps]) {
            if (e.appID && [self.config isHidden:e.appID]) continue;
            const char *key = e.key.UTF8String;
            e.score = bc_rank(key, strlen(key), q, length);
            if (e.appID && length) {
                for (NSString *alias in [self.config aliasesFor:e.appID]) {
                    NSString *normalized = fold(alias);
                    const char *bytes = normalized.UTF8String;
                    uint64_t rank = [normalized isEqual:query] ? UINT64_MAX : bc_rank(bytes, strlen(bytes), q, length);
                    e.score = MAX(e.score, rank);
                }
                e.score = [self.index adjustedScore:e.score appID:e.appID exactName:[e.key isEqual:query]];
                // Never introduce a non-match or outrank exact commands, app names or aliases.
                if (e.score && e.score < 900 && [preferred isEqual:e.appID]) e.score = 900;
            }
            if (e.score) [results addObject:e];
        }
        [self addSystemPanes:results query:query];
        [self addProjects:results query:query];
        [self addQuicklinkMatches:results query:query excluding:quicklink];
        if (length) [results sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(Entry *a, Entry *b) {
            return [@(b.score) compare:@(a.score)];
        }];
        CalculatorAnswer *answer = nil;
        // Reserve the ISO spelling even for invalid dates like 2025-02-29.
        BOOL iso = length == 10 && [query rangeOfString:@"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"
                                                 options:NSRegularExpressionSearch].location != NSNotFound;
        double value;
        if (!iso && bc_calculate(q, length, &value, 1)) {
            answer = [CalculatorAnswer new];
            answer.text = [NSString stringWithFormat:@"%.14g", value];
            answer.title = calculatorTitle(answer.text);
        } else if (!quicklink && !timed && length && length <= 256) {
            answer = convertUnits(query) ?: calculateTime(query, NSDate.date, NSTimeZone.localTimeZone);
            if (answer && [self claimedQuery:query]) answer = nil;
        }
        if (answer) {
            [results insertObject:entry(answer.title, @"Copy result", @"equal.circle", ^{
                [owner copyText:answer.text concealed:NO paste:NO];
            }) atIndex:0];
            if (answer.refreshInterval) {
                NSTimeInterval period = answer.refreshInterval;
                NSTimeInterval delay = period - fmod(NSDate.date.timeIntervalSince1970, period);
                self.clockRefresh = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(__unused NSTimer *timer) {
                    if (owner.panel.visible) [owner refreshKeepingSelection];
                }];
            }
        }
        if (!answer && !quicklink && !timed && query.length) {
            if ([query isEqual:@"uuid"] && !self.activeUUID) self.activeUUID = NSUUID.UUID.UUIDString.lowercaseString;
            NSArray *tools = developerResults(self.search.stringValue, self.activeUUID);
            if (tools.count && ![self claimedQuery:query]) {
                NSUInteger index = 0;
                for (DeveloperResult *tool in tools) {
                    Entry *row = entry(tool.preview, tool.action, @"chevron.left.forwardslash.chevron.right", ^{
                        [owner copyText:tool.text concealed:NO paste:NO];
                    });
                    row.thumbnail = tool.swatch;
                    [results insertObject:row atIndex:index++];
                }
            }
        }
        for (NSString *prefix in @[@"caffeinate for ", @"caffeinate ", @"caf "]) {
            if (![query hasPrefix:prefix]) continue;
            NSString *duration = [query substringFromIndex:prefix.length];
            const char *arg = duration.UTF8String;
            uint64_t seconds = bc_duration(arg, strlen(arg));
            if (seconds) {
                NSString *title = [NSString stringWithFormat:@"Caffeinate for %llu seconds", seconds];
                if (!(seconds % 60)) title = [NSString stringWithFormat:@"Caffeinate for %llu minutes", seconds / 60];
                [results insertObject:entry(title, @"Keep awake", @"timer", ^{ [owner awake:seconds]; }) atIndex:0];
            } else {
                [results removeAllObjects];
                self.empty.stringValue = @"Try caf 45m, caf 2h or caf 30s";
            }
            break;
        }
    }
    if (quicklink) [results insertObject:quicklinkEntry(quicklink, nil) atIndex:0];
    if (timed) {
        [results removeAllObjects];
        [self addTimerResults:results];
    }
    [self setPanelHeight:timed ? 128 + results.count * self.table.rowHeight : 450];
    self.rows = results;
    self.empty.hidden = results.count > 0;
    [self.table reloadData];
    if (results.count) {
        NSUInteger index = NSNotFound;
        if (ports && selected) {
            index = [results indexOfObjectPassingTest:^BOOL(Entry *item, __unused NSUInteger i, __unused BOOL *stop) {
                return [selected sameListener:item.listener];
            }];
        }
        [self selectRow:index == NSNotFound ? 0 : index];
    }
    [self updateHint];
}

- (void)selectRow:(NSInteger)row {
    [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self.table scrollRowToVisible:row];
}

- (Entry *)selectedEntry {
    NSInteger row = self.table.selectedRow;
    return row >= 0 && (NSUInteger)row < self.rows.count ? self.rows[row] : nil;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification { [self updateHint]; }

- (void)updateHint {
    if (self.audioRequest) {
        self.footer.frame = NSMakeRect(45, 11, 286, 18);
        self.hint.frame = NSMakeRect(335, 11, 303, 18);
        self.hint.stringValue = self.rows.count ? @"⌘ R  Refresh      esc  Back      ↩  Select" : @"⌘ R  Refresh      esc  Back";
        return;
    }
    if (self.portRequest) {
        TCPListener *row = self.selectedEntry.listener;
        self.footer.frame = NSMakeRect(45, 11, 286, 18);
        self.hint.frame = NSMakeRect(335, 11, 303, 18);
        self.footer.stringValue = self.scanning ? @"Scanning TCP listeners…" :
            row.directory.stringByAbbreviatingWithTildeInPath ?: self.portScope.name ?: @"Ports";
        self.hint.stringValue = !row ? @"⌘ R  Refresh      esc  Back" : self.preview ?
            @"⌘ R  Refresh      ⌘ K  Actions      esc  Back" : @"⌘ R  Refresh      ⌘ K  Actions      ↩  Inspect";
        return;
    }
    if (!self.emoji.hidden) {
        EmojiItem *item = self.emoji.selected;
        self.footer.frame = NSMakeRect(45, 11, 302, 18);
        self.footer.stringValue = !item ? @"Emoji" : self.emoji.pinned ?
            [@"★  " stringByAppendingString:item.name] : item.name;
        self.hint.frame = NSMakeRect(352, 11, 286, 18);
        self.hint.stringValue = item ? (self.emoji.pinned ? @"⌘ P  Unpin      ⌘ K  Actions      ↩  Copy" :
                                                          @"⌘ P  Pin      ⌘ K  Actions      ↩  Copy") : @"esc  Back";
        return;
    }
    self.footer.frame = NSMakeRect(45, 11, 363, 18);
    BOOL clip = self.selectedEntry.clip != nil;
    self.hint.frame = clip ? NSMakeRect(205, 11, 433, 18) : NSMakeRect(410, 11, 228, 18);
    if (clip) {
        self.footer.stringValue = self.preview ? @"Clipboard Preview" : @"Clipboard History";
        self.hint.stringValue = self.preview ? @"Space  Close      ⌘ K  Actions      ⌘ C  Copy      ↩  Paste" :
                                               @"Space  Preview      ⌘ K  Actions      ⌘ C  Copy      ↩  Paste";
    } else if (!self.cup.hidden) self.hint.stringValue = @"⇥  Next field      ↩  Select";
    else if (self.page == LauncherSnippets) self.hint.stringValue = self.rows.count ? @"⌘ K  Actions      ↩  Copy" : @"";
    else if (self.selectedEntry.url) self.hint.stringValue = @"⌘ K  Actions      ↩  Open";
    else self.hint.stringValue = self.rows.count ? @"↑ ↓  Navigate      ↩  Select" : @"esc  Back";
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return self.rows.count; }

- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    return [ResultRow new];
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    Entry *e = self.rows[row];
    NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, column.width, tableView.rowHeight)];
    if (e.listener) {
        TCPListener *row = e.listener;
        NSTextField *port = label(NSMakeRect(12, 12, 82, 22), 16, NSFontWeightSemibold, accent());
        port.font = [NSFont monospacedDigitSystemFontOfSize:16 weight:NSFontWeightSemibold];
        port.stringValue = e.title;
        [cell addSubview:port];
        NSTextField *name = label(NSMakeRect(98, 12, 234, 22), 16, NSFontWeightMedium, NSColor.labelColor);
        name.stringValue = row.project ? [NSString stringWithFormat:@"%@   ·   %@", row.project.name, row.process] : row.process;
        [cell addSubview:name];
        NSTextField *pid = label(NSMakeRect(338, 14, 90, 18), 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
        pid.stringValue = [NSString stringWithFormat:@"PID %d", row.pid];
        [cell addSubview:pid];
        NSTextField *hosts = label(NSMakeRect(430, 14, 194, 18), 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
        hosts.alignment = NSTextAlignmentRight;
        hosts.stringValue = e.detail;
        [cell addSubview:hosts];
        return cell;
    }
    NSImage *image = e.url ? [NSWorkspace.sharedWorkspace iconForFile:e.url.path] : (e.thumbnail ?: icon(e.symbol));
    NSImageView *view = [NSImageView imageViewWithImage:image ?: icon(@"rectangle")];
    view.frame = NSMakeRect(12, floor((tableView.rowHeight - 28) / 2), 28, 28);
    view.imageScaling = NSImageScaleProportionallyUpOrDown;
    if (!e.url && !e.thumbnail) {
        view.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:19 weight:NSFontWeightMedium];
        view.contentTintColor = accent();
    }
    [cell addSubview:view];
    if (self.page == LauncherSnippets) {
        NSTextField *trigger = label(NSMakeRect(51, 26, 573, 21), 15, NSFontWeightMedium, NSColor.labelColor);
        trigger.stringValue = e.title;
        [cell addSubview:trigger];
        NSTextField *preview = label(NSMakeRect(51, 6, 573, 18), 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
        preview.stringValue = e.detail;
        [cell addSubview:preview];
        return cell;
    }
    NSTextField *detail = label(NSMakeRect(414, 14, 210, 18), 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
    detail.alignment = NSTextAlignmentRight;
    detail.stringValue = e.detail;
    [cell addSubview:detail];
    NSTextField *title = label(NSMakeRect(51, 12, 556 - MIN(210, detail.intrinsicContentSize.width), 22),
                                16, NSFontWeightMedium, NSColor.labelColor);
    title.stringValue = e.title;
    [cell addSubview:title];
    return cell;
}

- (NSMenu *)actionsForRow:(NSInteger)row {
    if (row < 0 || (NSUInteger)row >= self.rows.count) return nil;
    Entry *result = self.rows[row];
    if (result.listener) return [self listenerMenu:result.listener];
    if (result.replacement || result.clip) {
        NSMenu *menu = [NSMenu new];
        [menu addItemWithTitle:@"Copy" action:@selector(copyResult:) keyEquivalent:@""];
        [menu addItemWithTitle:@"Paste" action:@selector(pasteResult:) keyEquivalent:@""];
        [menu addItem:NSMenuItem.separatorItem];
        if (result.clip) {
            [menu addItemWithTitle:self.preview ? @"Close Preview" : @"Preview" action:@selector(previewFromMenu:) keyEquivalent:@""];
            if (result.clip.text) {
                [menu addItemWithTitle:@"Edit…" action:@selector(editClip:) keyEquivalent:@""];
                [menu addItem:NSMenuItem.separatorItem];
                for (DeveloperResult *tool in clipTransformations(result.clip.text)) {
                    NSMenuItem *item = [menu addItemWithTitle:tool.action action:@selector(copyTransformation:) keyEquivalent:@""];
                    item.representedObject = tool;
                }
            }
            [menu addItem:NSMenuItem.separatorItem];
            [menu addItemWithTitle:@"Delete" action:@selector(deleteFromMenu:) keyEquivalent:@""];
        } else {
            [menu addItemWithTitle:@"Edit…" action:@selector(editSnippet:) keyEquivalent:@""];
        }
        for (NSMenuItem *item in menu.itemArray) {
            if (item.separatorItem) continue;
            item.target = self;
            if (!item.representedObject) item.representedObject = result;
        }
        return menu;
    }
    if (!result.url) return nil;
    NSMenu *menu = [self.config menuForURL:result.url];
    NSString *query = fold([self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    if ([[self.index preferredAppForQuery:query] isEqual:result.appID]) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *forget = [menu addItemWithTitle:@"Forget Preference for This Search"
                                              action:@selector(forgetPreference:) keyEquivalent:@""];
        forget.target = self;
        forget.representedObject = query;
    }
    NSMenuItem *open = [menu insertItemWithTitle:@"Open" action:@selector(openFromMenu:) keyEquivalent:@"" atIndex:0];
    open.target = self;
    open.representedObject = result;
    NSMenuItem *reveal = [menu insertItemWithTitle:@"Show in Finder" action:@selector(revealFromMenu:) keyEquivalent:@"\r" atIndex:1];
    reveal.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    reveal.target = self;
    reveal.representedObject = result;
    [menu insertItem:NSMenuItem.separatorItem atIndex:2];
    return menu;
}

- (BOOL)handleShortcut:(NSEvent *)event {
    NSEventModifierFlags mask = NSEventModifierFlagCommand | NSEventModifierFlagControl |
                               NSEventModifierFlagOption | NSEventModifierFlagShift;
    NSEventModifierFlags modifiers = event.modifierFlags & mask;
    Clip *clip = self.selectedEntry.clip;
    if (clip && !modifiers && event.keyCode == kVK_Space) {
        if (!event.isARepeat) [self togglePreview:clip];
        return YES;
    }
    if (modifiers != NSEventModifierFlagCommand) return NO;
    if ([event.charactersIgnoringModifiers isEqual:@","]) {
        if (!event.isARepeat) [self showSettings];
        return YES;
    }
    if (!self.emoji.hidden) return [self.emoji handleCommand:event];
    if (self.audioRequest && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"r"]) {
        if (!self.loadingAudio && !event.isARepeat) {
            [self loadAudio];
            [self refresh];
        }
        return YES;
    }
    if (self.portRequest && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"r"]) {
        if (!self.scanning && !event.isARepeat) {
            [self scanPortsAfterStopping:nil force:NO];
            [self refresh];
        }
        return YES;
    }
    if (clip && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"c"]) {
        [self useClip:clip paste:NO];
        return YES;
    }
    if (clip && (event.keyCode == kVK_Delete || event.keyCode == kVK_ForwardDelete)) {
        if (!event.isARepeat) [self deleteClip:clip];
        return YES;
    }
    Entry *selected = self.selectedEntry;
    if (selected.url && (event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter)) {
        [self revealApplication:selected];
        return YES;
    }
    if (![event.charactersIgnoringModifiers.lowercaseString isEqual:@"k"]) return NO;
    NSInteger row = self.table.selectedRow;
    NSMenu *menu = self.table.contextMenu(row);
    if (!menu) return NO;
    if (self.preview) {
        [menu popUpMenuPositioningItem:menu.itemArray.firstObject atLocation:NSMakePoint(44, NSMidY(self.preview.bounds))
                               inView:self.preview];
        return YES;
    }
    [self.table scrollRowToVisible:row];
    NSRect rect = [self.table rectOfRow:row];
    [menu popUpMenuPositioningItem:menu.itemArray.firstObject
                       atLocation:NSMakePoint(44, NSMidY(rect)) inView:self.table];
    return YES;
}

- (void)useResult:(Entry *)result paste:(BOOL)paste {
    if (result.clip) { [self useClip:result.clip paste:paste]; return; }
    [self.panel orderOut:nil];
    [self copyText:result.replacement concealed:result.privateSnippet paste:paste];
}

- (void)copyTransformation:(NSMenuItem *)sender {
    DeveloperResult *tool = sender.representedObject;
    [self.panel orderOut:nil];
    [self copyText:tool.text concealed:NO paste:NO];
}

- (void)copyResult:(NSMenuItem *)sender { [self useResult:sender.representedObject paste:NO]; }
- (void)pasteResult:(NSMenuItem *)sender { [self useResult:sender.representedObject paste:YES]; }
- (void)previewFromMenu:(NSMenuItem *)sender { [self togglePreview:[sender.representedObject clip]]; }
- (void)deleteFromMenu:(NSMenuItem *)sender { [self deleteClip:[sender.representedObject clip]]; }

- (void)editClip:(NSMenuItem *)sender {
    Clip *clip = [sender.representedObject clip];
    [self.panel orderOut:nil];
    NSAlert *editor = [NSAlert new];
    editor.messageText = @"Edit Clipboard Entry";
    editor.informativeText = @"Changes apply to history only. Your current clipboard stays the same.";
    NSScrollView *scroll = [NSTextView scrollableTextView];
    scroll.frame = NSMakeRect(0, 0, 420, 180);
    scroll.borderType = NSBezelBorder;
    NSTextView *text = scroll.documentView;
    text.richText = NO;
    text.font = [NSFont systemFontOfSize:13];
    text.textContainerInset = NSMakeSize(4, 5);
    text.automaticQuoteSubstitutionEnabled = NO;
    text.automaticDashSubstitutionEnabled = NO;
    text.automaticTextReplacementEnabled = NO;
    text.automaticSpellingCorrectionEnabled = NO;
    text.string = clip.text;
    [text setAccessibilityLabel:@"Clip text"];
    editor.accessoryView = scroll;
    [editor addButtonWithTitle:@"Save"];
    [editor addButtonWithTitle:@"Cancel"];
    editor.window.initialFirstResponder = text;
    [NSApp activate];
    while ([editor runModal] == NSAlertFirstButtonReturn) {
        if (!text.string.length || text.string.length > 65536) {
            editor.informativeText = @"Enter between 1 and 65,536 characters.";
            continue;
        }
        if ([self.history replaceClip:clip withText:text.string]) showToast(@"Clipboard entry updated");
        else showToast(@"Couldn’t update clipboard entry");
        break;
    }
}

- (void)editSnippet:(NSMenuItem *)sender {
    Entry *snippet = sender.representedObject;
    [self showSettings];
    [self.settings editSnippet:snippet.title];
}

- (void)revealFromMenu:(NSMenuItem *)sender { [self revealApplication:sender.representedObject]; }

- (void)revealApplication:(Entry *)app {
    [self.panel orderOut:nil];
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[app.url]];
}

- (void)openFromMenu:(NSMenuItem *)sender { [self openApplication:sender.representedObject]; }

- (void)forgetPreference:(NSMenuItem *)sender {
    [self.index forgetQuery:sender.representedObject];
    [self refresh];
}

- (void)openApplication:(Entry *)app {
    NSString *query = fold([self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    if (app.score >= UINT64_MAX - 1) query = nil;
    [self.panel orderOut:nil];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:app.url configuration:[NSWorkspaceOpenConfiguration configuration]
        completionHandler:^(NSRunningApplication *running, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) alert(@"Couldn’t open app", error.localizedDescription);
                else if (running) [self.index recordLaunch:app.appID query:query];
            });
        }];
}

- (void)closePreview {
    if (!self.preview) return;
    [self.preview removeFromSuperview];
    self.preview = nil;
    self.table.enclosingScrollView.hidden = NO;
    [self updateHint];
}

- (void)togglePreview:(Clip *)clip {
    if (self.preview) { [self closePreview]; return; }
    NSScrollView *scroll = self.table.enclosingScrollView;
    self.preview = [clip previewInFrame:scroll.frame];
    scroll.hidden = YES;
    [self.panel.contentView addSubview:self.preview];
    [self updateHint];
}

- (void)deleteClip:(Clip *)clip {
    NSInteger row = self.table.selectedRow;
    if (![self.history removeClip:clip]) return;
    [self refresh];
    if (self.rows.count) [self selectRow:MIN(row, (NSInteger)self.rows.count - 1)];
}

- (void)useClip:(Clip *)clip paste:(BOOL)paste {
    [self.panel orderOut:nil];
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    if (![clip writeTo:board]) { showToast(@"Couldn’t copy clip"); return; }
    if (!paste) {
        showToast(clip.thumbnail ? @"Image copied" : @"Text copied");
        return;
    }
    [self pasteFrom:board];
}

- (void)pasteFrom:(NSPasteboard *)board {
    pid_t target = self.target;
    // The nonactivating panel leaves the destination app frontmost. Wait for
    // its field editor to regain keyboard focus, and never paste into a new app.
    NSInteger change = board.changeCount;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (board.changeCount != change) { showToast(@"Clipboard changed · Paste cancelled"); return; }
        if (!AXIsProcessTrusted()) { showToast(@"Copied · Enable Accessibility to paste"); return; }
        if (target <= 0 || target == NSRunningApplication.currentApplication.processIdentifier ||
            self.panel.visible || NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier != target) {
            showToast(@"Copied · Press ⌘ V to paste");
            return;
        }
        CGEventRef down = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_V, true);
        CGEventRef up = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_V, false);
        if (down && up) {
            CGEventSetFlags(down, kCGEventFlagMaskCommand);
            CGEventSetFlags(up, kCGEventFlagMaskCommand);
            CGEventPostToPid(target, down);
            CGEventPostToPid(target, up);
        } else showToast(@"Copied · Press ⌘ V to paste");
        if (down) CFRelease(down);
        if (up) CFRelease(up);
    });
}

- (void)choose {
    if (!self.emoji.hidden) { [self.emoji accept:NO]; return; }
    Entry *e = self.selectedEntry;
    if (!e) { NSBeep(); return; }
    if (e.listener) { [self inspectListener:e.listener]; return; }
    if (e.replacement || e.clip) { [self useResult:e paste:e.clip != nil]; return; }
    if (e.url) { [self openApplication:e]; return; }
    if (!e.keepOpen) [self.panel orderOut:nil];
    e.action();
}

- (void)controlTextDidChange:(NSNotification *)notification { [self refresh]; }

- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)selector {
    if (!self.cup.hidden && (selector == @selector(insertTab:) || selector == @selector(insertBacktab:))) {
        NSArray *fields = [@[self.search] arrayByAddingObjectsFromArray:self.units];
        NSUInteger i = [fields indexOfObject:control];
        [self.panel makeFirstResponder:fields[(i + (selector == @selector(insertTab:) ? 1 : 3)) % 4]];
        return YES;
    }
    if (!self.emoji.hidden && [self.emoji navigate:selector]) return YES;
    if (selector == @selector(insertNewline:)) [self choose];
    else if (selector == @selector(cancelOperation:)) {
        if (self.preview) [self closePreview];
        else if (control != self.search) {
            [self.panel makeFirstResponder:self.search];
        } else if (!self.emoji.hidden || self.portRequest || self.audioRequest) {
            BOOL picker = self.page == LauncherEmoji || self.page == LauncherPorts || self.page == LauncherAudio;
            self.page = self.page == LauncherPorts ? self.portsParent : LauncherHome;
            self.search.stringValue = picker ? self.parentQuery : @"";
            [self refresh];
            if (picker && self.parentRow >= 0 && self.parentRow < (NSInteger)self.rows.count)
                [self selectRow:self.parentRow];
        } else if (self.page != LauncherHome) {
            [self showPage:LauncherHome];
        } else [self.panel orderOut:nil];
    } else if (selector == @selector(moveUp:) || selector == @selector(moveDown:)) {
        NSInteger count = self.rows.count;
        if (!count) return YES;
        BOOL previewing = self.preview != nil;
        [self closePreview];
        NSInteger index = (self.table.selectedRow + (selector == @selector(moveUp:) ? -1 : 1) + count) % count;
        [self selectRow:index];
        if (previewing && self.selectedEntry.listener) [self inspectListener:self.selectedEntry.listener];
        else if (previewing) [self togglePreview:self.selectedEntry.clip];
    } else return NO;
    return YES;
}
@end

// Lock before registering hotkeys or starting clipboard capture. The kernel
// releases the lock on exit, even after a crash or a development rebuild.
static BOOL claimSession(void) {
    NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
    if (!identifier) return YES; // Unbundled tests.
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[identifier stringByAppendingString:@".lock"]];
    int fd = open(path.fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) { perror("Bloodcast session lock"); return NO; }
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); return NO; }
    // An older installation may predate the lock.
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier]) {
        if (app.processIdentifier != getpid() && app.finishedLaunching && !app.terminated) {
            close(fd);
            return NO;
        }
    }
    return YES;
}

void bc_run(void) {
    @autoreleasepool {
        if (!claimSession()) return;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) Launcher *launcher = [Launcher new];
        NSApp.delegate = launcher;
        NSMenu *bar = [NSMenu new];
        NSMenu *menu = [NSMenu new];
        [bar addItemWithTitle:@"Bloodcast" action:nil keyEquivalent:@""].submenu = menu;
        [menu addItemWithTitle:@"Settings…" action:@selector(showSettings) keyEquivalent:@","].target = launcher;
        [menu addItemWithTitle:@"Quit Bloodcast" action:@selector(terminate:) keyEquivalent:@"q"];
        [menu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
        [menu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
        [menu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
        [menu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
        [menu addItemWithTitle:@"Clipboard History" action:@selector(showHistory) keyEquivalent:@"y"].target = launcher;
        NSApp.mainMenu = bar;
        [NSApp run];
    }
}
