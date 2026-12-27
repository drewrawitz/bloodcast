#import "ApplicationsView.h"
#import "AppConfig.h"

typedef NS_ENUM(NSInteger, AppFilter) {
    AllApps, VisibleApps, HiddenApps, AliasedApps
};

@interface ApplicationsView () <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@property AppConfig *config;
@property NSSearchField *search;
@property NSSegmentedControl *filter;
@property NSTableView *table;
@property NSTextField *empty;
@property NSDictionary<NSString *, NSURL *> *urls;
@property NSArray<NSString *> *identifiers, *results;
@end

@implementation ApplicationsView
- (instancetype)initWithFrame:(NSRect)frame config:(AppConfig *)config {
    if (!(self = [super initWithFrame:frame])) return nil;
    _config = config;
    _search = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 385, 151, 30)];
    _search.placeholderString = @"Search apps";
    _search.toolTip = @"Search apps and aliases";
    _search.delegate = self;
    [self addSubview:_search];
    _filter = [NSSegmentedControl segmentedControlWithLabels:@[@"All", @"Visible", @"Hidden", @"Aliases"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(filterChanged)];
    _filter.selectedSegment = AllApps;
    _filter.frame = NSMakeRect(162, 384, 346, 32);
    [self addSubview:_filter];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 508, 370)];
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
    _table.rowHeight = 58;
    _table.intercellSpacing = NSZeroSize;
    _table.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"app"];
    column.width = 508;
    [_table addTableColumn:column];
    _table.dataSource = self;
    _table.delegate = self;
    scroll.documentView = _table;
    [self addSubview:scroll];
    _empty = [NSTextField labelWithString:@""];
    _empty.frame = NSMakeRect(10, 172, 488, 24);
    _empty.alignment = NSTextAlignmentCenter;
    _empty.textColor = NSColor.secondaryLabelColor;
    [self addSubview:_empty];
    return self;
}

- (NSString *)name:(NSString *)identifier {
    return self.urls[identifier].lastPathComponent.stringByDeletingPathExtension ?: identifier;
}

- (void)reloadWithURLs:(NSArray<NSURL *> *)urls {
    NSMutableDictionary *indexed = [NSMutableDictionary dictionary];
    for (NSURL *url in urls) indexed[[AppConfig identifierForURL:url]] = url;
    self.urls = indexed;
    NSMutableSet *ids = [NSMutableSet setWithArray:indexed.allKeys];
    for (NSString *identifier in self.config.configuredApps)
        if ([self.config isHidden:identifier] || [self.config aliasesFor:identifier].count) [ids addObject:identifier];
    self.identifiers = [ids.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [[self name:a] localizedStandardCompare:[self name:b]];
    }];
    [self filterChanged];
}

- (void)controlTextDidChange:(NSNotification *)notification { [self filterChanged]; }

- (void)filterChanged {
    [self updateRows];
    if (self.results.count) [self.table scrollRowToVisible:0];
}

- (void)updateRows {
    NSMutableArray *results = [NSMutableArray array];
    NSString *query = self.search.stringValue;
    AppFilter filter = self.filter.selectedSegment;
    NSUInteger aliases = 0, hidden = 0, visible = 0;
    for (NSString *identifier in self.identifiers) {
        NSArray *names = [self.config aliasesFor:identifier];
        BOOL hide = [self.config isHidden:identifier];
        BOOL shown = !hide && self.urls[identifier] != nil;
        if (shown) visible++;
        if (names.count) aliases++;
        if (hide) hidden++;
        if (filter == VisibleApps && !shown) continue;
        if (filter == AliasedApps && !names.count) continue;
        if (filter == HiddenApps && !hide) continue;
        if (query.length && ![[self name:identifier] localizedStandardContainsString:query] &&
            ![[names componentsJoinedByString:@", "] localizedStandardContainsString:query]) continue;
        [results addObject:identifier];
    }
    [self.filter setLabel:[NSString stringWithFormat:@"Visible (%lu)", visible] forSegment:VisibleApps];
    [self.filter setLabel:[NSString stringWithFormat:@"Aliases (%lu)", aliases] forSegment:AliasedApps];
    [self.filter setLabel:[NSString stringWithFormat:@"Hidden (%lu)", hidden] forSegment:HiddenApps];
    self.results = results;
    self.empty.hidden = results.count > 0;
    self.empty.stringValue = query.length ? @"No matching applications" :
        @[@"No applications found", @"No visible applications", @"No hidden applications",
          @"No aliases yet. Choose All to add one."][filter];
    [self.table reloadData];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return self.results.count; }

- (void)edit:(NSButton *)button {
    NSString *identifier = button.identifier;
    [self.config editAliasesFor:identifier url:self.urls[identifier]];
    [self updateRows];
}

- (void)toggleVisibility:(NSButton *)button {
    NSString *identifier = button.identifier;
    [self.config setHidden:![self.config isHidden:identifier] forApp:identifier];
    [self updateRows];
}

- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSString *identifier = self.results[row];
    NSURL *url = self.urls[identifier];
    NSString *name = [self name:identifier];
    NSArray *aliases = [self.config aliasesFor:identifier];
    BOOL hidden = [self.config isHidden:identifier];
    NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, column.width, 58)];
    if (row > 0) {
        NSBox *line = [NSBox new];
        line.boxType = NSBoxSeparator;
        line.frame = NSMakeRect(12, 57, 484, 1);
        [cell addSubview:line];
    }
    NSImage *icon = url ? [NSWorkspace.sharedWorkspace iconForFile:url.path] :
        [NSImage imageWithSystemSymbolName:@"app.dashed" accessibilityDescription:@"Not installed"];
    NSImageView *image = [NSImageView imageViewWithImage:icon];
    image.frame = NSMakeRect(12, 12, 34, 34);
    [cell addSubview:image];
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    title.frame = NSMakeRect(55, 30, 230, 19);
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.toolTip = identifier;
    [cell addSubview:title];
    NSString *detail = aliases.count ? [aliases componentsJoinedByString:@", "] : @"No aliases";
    if (!url) detail = [@"Not installed · " stringByAppendingString:detail];
    NSTextField *line = [NSTextField labelWithString:detail];
    line.font = [NSFont systemFontOfSize:12];
    line.textColor = NSColor.secondaryLabelColor;
    line.frame = NSMakeRect(55, 10, 230, 17);
    line.lineBreakMode = NSLineBreakByTruncatingTail;
    line.toolTip = detail;
    [cell addSubview:line];
    NSButton *edit = [NSButton buttonWithTitle:aliases.count ? @"Edit Aliases…" : @"Add Alias…" target:self action:@selector(edit:)];
    edit.frame = NSMakeRect(287, 13, 118, 32);
    NSButton *toggle = [NSButton buttonWithTitle:hidden ? @"Restore" : @"Hide" target:self action:@selector(toggleVisibility:)];
    toggle.frame = NSMakeRect(410, 13, 84, 32);
    for (NSButton *button in @[edit, toggle]) {
        button.identifier = identifier;
        [button setAccessibilityLabel:[NSString stringWithFormat:@"%@ %@", button.title, name]];
        [cell addSubview:button];
    }
    return cell;
}
@end
