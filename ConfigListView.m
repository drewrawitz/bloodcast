#import "ConfigListView.h"
#import "AppConfig.h"
#import "Snippets.h"

@interface ConfigListView () <NSTableViewDataSource, NSTableViewDelegate>
@property AppConfig *config;
@property BOOL quicklinks;
@property Snippets *expander;
@property NSArray<NSString *> *keys;
@property NSDictionary *entries;
@property NSTableView *table;
@property NSTextField *status, *empty;
@property NSSwitch *toggle;
@property NSButton *edit, *remove;
@end

@implementation ConfigListView

static NSTextField *label(NSView *parent, NSString *title, NSRect frame) {
    NSTextField *field = [NSTextField labelWithString:title];
    field.frame = frame;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:field];
    return field;
}

- (NSButton *)button:(NSString *)title x:(CGFloat)x action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action];
    button.frame = NSMakeRect(x, 0, 92, 32);
    [self addSubview:button];
    return button;
}

- (instancetype)initWithFrame:(NSRect)frame quicklinks:(AppConfig *)config {
    if (!(self = [super initWithFrame:frame])) return nil;
    _config = config;
    _quicklinks = YES;
    label(self, @"Type an alias in the launcher and press Return to open its URL.",
          NSMakeRect(2, 394, 504, 21)).font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    label(self, @"Use {query} in a URL to insert the text after the alias.",
          NSMakeRect(2, 371, 504, 20)).textColor = NSColor.secondaryLabelColor;
    [self buildList];
    return self;
}

- (instancetype)initWithFrame:(NSRect)frame config:(AppConfig *)config snippetExpander:(Snippets *)expander {
    if (!(self = [super initWithFrame:frame])) return nil;
    _config = config;
    _expander = expander;
    NSString *title = @"Automatically expand snippets";
    label(self, title, NSMakeRect(2, 394, 430, 21)).font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    _toggle = [[NSSwitch alloc] initWithFrame:NSMakeRect(460, 388, 44, 24)];
    [_toggle setAccessibilityLabel:title];
    _toggle.target = self;
    _toggle.action = @selector(toggleExpansion);
    [self addSubview:_toggle];
    _status = label(self, @"", NSMakeRect(2, 371, 450, 20));
    [self buildList];
    return self;
}

- (void)buildList {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 44, 508, 312)];
    scroll.wantsLayer = YES;
    scroll.layer.cornerRadius = 11;
    scroll.layer.masksToBounds = YES;
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    _table = [[NSTableView alloc] initWithFrame:scroll.bounds];
    _table.headerView = nil;
    _table.style = NSTableViewStylePlain;
    _table.backgroundColor = [NSColor colorWithWhite:1 alpha:0.055];
    _table.rowHeight = 52;
    _table.intercellSpacing = NSZeroSize;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"entry"];
    column.width = 508;
    [_table addTableColumn:column];
    _table.dataSource = self;
    _table.delegate = self;
    _table.target = self;
    _table.doubleAction = @selector(editSelected);
    scroll.documentView = _table;
    [self addSubview:scroll];
    _empty = label(self, self.quicklinks ? @"Click Add to create your first quicklink." : @"Click Add to create your first snippet.",
                    NSMakeRect(0, 190, 508, 20));
    _empty.alignment = NSTextAlignmentCenter;
    _empty.textColor = NSColor.secondaryLabelColor;
    [self button:@"Add…" x:0 action:@selector(addEntry)];
    _edit = [self button:@"Edit…" x:96 action:@selector(editSelected)];
    _remove = [self button:@"Delete…" x:416 action:@selector(deleteSelected)];
    [self reload];
}

- (void)reload {
    self.entries = self.quicklinks ? self.config.quicklinks : self.config.snippets;
    self.keys = [self.entries.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    self.empty.hidden = self.keys.count > 0;
    if (!self.quicklinks) {
        self.toggle.state = self.config.snippetsEnabled;
        [self updateExpansionStatus:AXIsProcessTrusted()];
    }
    [self.table deselectAll:nil];
    [self.table reloadData];
    self.edit.enabled = self.remove.enabled = NO;
}

- (void)updateExpansionStatus:(BOOL)trusted {
    BOOL enabled = self.toggle.state && self.keys.count;
    self.status.textColor = enabled && (!trusted || !self.expander.active)
        ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    if (!self.toggle.state) self.status.stringValue = @"Automatic expansion is off.";
    else if (!self.keys.count) self.status.stringValue = @"Add a snippet to start expanding triggers.";
    else if (!trusted) self.status.stringValue = @"Expansion paused. This copy lacks Accessibility access.";
    else if (!self.expander.active) self.status.stringValue = @"Access granted, but the keyboard listener failed. Retry above.";
    else self.status.stringValue = @"Type a trigger in another app to insert its replacement.";
}

- (void)finish:(NSError *)error {
    if (error) {
        [[NSAlert alertWithError:error] beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    if (!self.quicklinks) self.expander.entries = self.config.snippetsEnabled ? self.config.snippets : nil;
    [self reload];
}

- (void)toggleExpansion {
    NSError *error = nil;
    if (![self.config saveSnippetsEnabled:self.toggle.state error:&error]) self.toggle.state = self.config.snippetsEnabled;
    [self finish:error];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return self.keys.count; }

- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSString *key = self.keys[row];
    NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 508, 52)];
    BOOL local = !self.quicklinks && [self.config isPrivateSnippet:key];
    label(cell, key, NSMakeRect(14, 26, local ? 400 : 476, 19)).font =
        [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightMedium];
    if (local) label(cell, @"Private", NSMakeRect(444, 26, 58, 19)).textColor = NSColor.secondaryLabelColor;
    NSString *preview = [self.entries[key] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    label(cell, preview, NSMakeRect(14, 6, 476, 18)).textColor = NSColor.secondaryLabelColor;
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    self.edit.enabled = self.remove.enabled = self.table.selectedRow >= 0;
}

- (void)deleteSelected {
    if (self.table.selectedRow < 0) return;
    NSString *key = self.keys[self.table.selectedRow];
    BOOL local = !self.quicklinks && [self.config isPrivateSnippet:key];
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSString stringWithFormat:@"Delete “%@”?", key];
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:@"Delete"].hasDestructiveAction = YES;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSAlertSecondButtonReturn) return;
        NSError *error = nil;
        if (self.quicklinks) [self.config saveQuicklink:key template:nil replacing:key error:&error];
        else [self.config saveSnippet:key replacement:nil private:local replacing:key error:&error];
        [self finish:error];
    }];
}

- (BOOL)selectKey:(NSString *)trigger {
    NSUInteger row = [self.keys indexOfObject:trigger];
    if (row == NSNotFound) return NO;
    [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self.table scrollRowToVisible:row];
    return YES;
}

- (void)editSnippet:(NSString *)trigger {
    if (![self selectKey:trigger]) { NSBeep(); return; }
    [self editKey:trigger];
}

- (void)addEntry { [self editKey:nil]; }
- (void)editSelected {
    if (self.table.selectedRow >= 0) [self editKey:self.keys[self.table.selectedRow]];
}

- (void)editKey:(NSString *)old {
    if (self.quicklinks) {
        [self editQuicklink:old];
        return;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = old ? @"Edit Snippet" : @"New Snippet";
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    NSView *form = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 312)];
    label(form, @"Trigger", NSMakeRect(0, 291, 400, 20));
    NSTextField *trigger = [NSTextField textFieldWithString:old ?: @""];
    trigger.placeholderString = @":example";
    trigger.frame = NSMakeRect(0, 260, 400, 26);
    [trigger setAccessibilityLabel:@"Trigger"];
    [form addSubview:trigger];
    label(form, @"Replacement", NSMakeRect(0, 226, 400, 20));
    NSScrollView *scroll = [NSTextView scrollableTextView];
    scroll.frame = NSMakeRect(0, 65, 400, 157);
    scroll.borderType = NSBezelBorder;
    NSTextView *body = scroll.documentView;
    body.richText = NO;
    body.font = [NSFont systemFontOfSize:13];
    body.textContainerInset = NSMakeSize(4, 5);
    body.automaticQuoteSubstitutionEnabled = NO;
    body.automaticDashSubstitutionEnabled = NO;
    body.automaticTextReplacementEnabled = NO;
    body.automaticSpellingCorrectionEnabled = NO;
    body.string = old ? self.entries[old] : @"";
    [body setAccessibilityLabel:@"Replacement"];
    [form addSubview:scroll];
    NSButton *local = [NSButton checkboxWithTitle:@"Private" target:nil action:nil];
    local.frame = NSMakeRect(0, 33, 400, 22);
    local.state = old && [self.config isPrivateSnippet:old];
    local.enabled = !old;
    [form addSubview:local];
    label(form, @"Private snippets stay in private.json on this Mac.", NSMakeRect(2, 8, 398, 20)).textColor = NSColor.secondaryLabelColor;
    alert.accessoryView = form;
    alert.window.initialFirstResponder = trigger;
    [self presentEditor:alert trigger:trigger body:body local:local old:old];
}

- (void)presentEditor:(NSAlert *)alert trigger:(NSTextField *)trigger body:(NSTextView *)body
                local:(NSButton *)local old:(NSString *)old {
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSAlertFirstButtonReturn) return;
        NSError *error = nil;
        if (![self.config saveSnippet:trigger.stringValue replacement:body.string private:local.state replacing:old error:&error]) {
            alert.informativeText = error.localizedDescription;
            [self presentEditor:alert trigger:trigger body:body local:local old:old];
            return;
        }
        [self finish:nil];
        [self selectKey:trigger.stringValue];
    }];
}

- (void)editQuicklink:(NSString *)old {
    NSAlert *alert = [NSAlert new];
    alert.messageText = old ? @"Edit Quicklink" : @"New Quicklink";
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    NSView *form = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 158)];
    label(form, @"Aliases (comma-separated)", NSMakeRect(0, 136, 400, 20));
    NSTextField *alias = [NSTextField textFieldWithString:old ?: @""];
    alias.placeholderString = @"gh, github";
    alias.frame = NSMakeRect(0, 106, 400, 26);
    [alias setAccessibilityLabel:@"Aliases"];
    [form addSubview:alias];
    label(form, @"URL", NSMakeRect(0, 74, 400, 20));
    NSTextField *url = [NSTextField textFieldWithString:old ? self.entries[old] : @""];
    url.placeholderString = @"https://github.com/{query}";
    url.frame = NSMakeRect(0, 44, 400, 26);
    [url setAccessibilityLabel:@"URL"];
    [form addSubview:url];
    label(form, @"Leave out {query} to always open the same page.",
          NSMakeRect(0, 14, 400, 20)).textColor = NSColor.secondaryLabelColor;
    alert.accessoryView = form;
    alert.window.initialFirstResponder = alias;
    [self presentQuicklink:alert alias:alias url:url old:old];
}

- (void)presentQuicklink:(NSAlert *)alert alias:(NSTextField *)alias url:(NSTextField *)url old:(NSString *)old {
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSAlertFirstButtonReturn) return;
        NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        NSString *key = [alias.stringValue stringByTrimmingCharactersInSet:space];
        NSString *link = [url.stringValue stringByTrimmingCharactersInSet:space];
        NSError *error = nil;
        if (![self.config saveQuicklink:key template:link replacing:old error:&error]) {
            alert.informativeText = error.localizedDescription;
            [self presentQuicklink:alert alias:alias url:url old:old];
            return;
        }
        [self reload];
        [self selectKey:[self.entries allKeysForObject:link].firstObject];
    }];
}
@end
