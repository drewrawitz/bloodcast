#import "EmojiPicker.h"
#import <Carbon/Carbon.h>

static const NSInteger columns = 12;
static const CGFloat rowHeight = 50;
static const CGFloat headingHeight = 30;
static NSString *const favoritesKey = @"EmojiFavorites";
static NSString *const recentsKey = @"EmojiRecents";

@interface EmojiButton : NSButton
@property NSInteger row, column;
@property(weak) EmojiPicker *picker;
@end

// A row is either a section heading or up to twelve tiles. Reuse visible
// rows only so browsing the whole catalog costs a screenful of buttons.
@interface EmojiPicker () <NSTableViewDataSource, NSTableViewDelegate>
@property NSTableView *grid;
@property NSUserDefaults *defaults;
@property NSArray<NSArray<EmojiItem *> *> *rows;
@property NSDictionary<NSNumber *, NSString *> *headers;
@property NSInteger row, column;
@property NSString *query;
- (NSMenu *)actions;
- (void)selectRow:(NSInteger)row column:(NSInteger)column;
@end

@implementation EmojiButton
- (BOOL)acceptsFirstResponder { return NO; }
- (NSMenu *)menuForEvent:(NSEvent *)event {
    [self.picker selectRow:self.row column:self.column];
    return self.picker.actions;
}
@end

@implementation EmojiPicker
- (instancetype)initWithFrame:(NSRect)frame defaults:(NSUserDefaults *)defaults {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.defaults = defaults;
    self.autoresizingMask = NSViewHeightSizable;
    self.drawsBackground = NO;
    self.hasVerticalScroller = YES;
    self.scrollerStyle = NSScrollerStyleOverlay;
    self.grid = [[NSTableView alloc] initWithFrame:self.bounds];
    self.grid.headerView = nil;
    self.grid.style = NSTableViewStylePlain;
    self.grid.backgroundColor = NSColor.clearColor;
    self.grid.intercellSpacing = NSZeroSize;
    self.grid.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"emoji"];
    column.width = NSWidth(frame);
    [self.grid addTableColumn:column];
    self.grid.delegate = self;
    self.grid.dataSource = self;
    self.documentView = self.grid;
    return self;
}

- (NSArray<EmojiItem *> *)saved:(NSString *)key {
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *glyph in [self.defaults stringArrayForKey:key]) {
        EmojiItem *item = [EmojiCatalog.shared itemForGlyph:glyph];
        if (item) [items addObject:item];
    }
    return items;
}

- (void)filter:(NSString *)query {
    self.query = query;
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    void (^section)(NSString *, NSArray *) = ^(NSString *title, NSArray *items) {
        if (!items.count) return;
        if (title) {
            headers[@(rows.count)] = title;
            [rows addObject:@[]];
        }
        for (NSUInteger i = 0; i < items.count; i += columns)
            [rows addObject:[items subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)columns, items.count - i))]];
    };
    NSArray<EmojiItem *> *items = [EmojiCatalog.shared search:query];
    if (query.length) {
        section(nil, items);
    } else {
        NSArray *favorites = [self saved:favoritesKey];
        section(@"Favorites", favorites);
        NSMutableArray *recent = [self saved:recentsKey].mutableCopy;
        [recent removeObjectsInArray:favorites];
        section(@"Recently Used", recent);
        for (NSUInteger i = 0; i < items.count;) {
            NSString *category = items[i].category;
            NSUInteger end = i + 1;
            while (end < items.count && [items[end].category isEqual:category]) end++;
            section(category, [items subarrayWithRange:NSMakeRange(i, end - i)]);
            i = end;
        }
    }
    self.headers = headers;
    self.rows = rows;
    self.row = rows.count ? (headers[@0] ? 1 : 0) : -1;
    self.column = 0;
    [self.grid reloadData];
    [self.grid scrollPoint:NSZeroPoint];
    if (self.selectionChanged) self.selectionChanged();
}

- (CGFloat)resultsHeight {
    return (self.rows.count - self.headers.count) * rowHeight + self.headers.count * headingHeight;
}

- (EmojiItem *)selected { return self.row < 0 || !self.rows.count ? nil : self.rows[self.row][self.column]; }
- (BOOL)pinned { return self.selected && [[self.defaults stringArrayForKey:favoritesKey] containsObject:self.selected.glyph]; }

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return self.rows.count; }
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { return NO; }
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row {
    return self.headers[@(row)] ? headingHeight : rowHeight;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSString *title = self.headers[@(row)];
    if (title) {
        NSView *header = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, column.width, headingHeight)];
        NSTextField *label = [NSTextField labelWithString:title];
        label.frame = NSMakeRect(12, 5, column.width - 24, 18);
        label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        label.textColor = NSColor.secondaryLabelColor;
        [header addSubview:label];
        return header;
    }
    NSView *strip = [tableView makeViewWithIdentifier:@"strip" owner:self];
    if (!strip) {
        strip = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, column.width, rowHeight)];
        strip.identifier = @"strip";
        for (NSInteger i = 0; i < columns; i++) {
            EmojiButton *button = [[EmojiButton alloc] initWithFrame:NSMakeRect(5 + i * 53, 1, 48, 48)];
            button.bordered = NO;
            button.font = [NSFont systemFontOfSize:32];
            button.wantsLayer = YES;
            button.layer.cornerRadius = 10;
            button.target = self;
            button.action = @selector(click:);
            button.picker = self;
            button.column = i;
            [strip addSubview:button];
        }
    }
    NSArray *items = self.rows[row];
    for (EmojiButton *button in strip.subviews) {
        button.row = row;
        button.hidden = button.column >= (NSInteger)items.count;
        if (button.hidden) continue;
        EmojiItem *item = items[button.column];
        button.title = item.glyph;
        button.toolTip = item.name;
        [button setAccessibilityLabel:item.name];
        [self highlight:button];
    }
    return strip;
}

- (void)highlight:(EmojiButton *)button {
    button.layer.backgroundColor = button.row == self.row && button.column == self.column ?
        [NSColor colorWithWhite:1 alpha:0.16].CGColor : nil;
}

- (void)selectRow:(NSInteger)row column:(NSInteger)column {
    NSView *previous = [self.grid viewAtColumn:0 row:self.row makeIfNecessary:NO];
    self.row = row;
    self.column = column;
    [self.grid scrollRowToVisible:row];
    NSView *current = [self.grid viewAtColumn:0 row:row makeIfNecessary:NO];
    for (EmojiButton *button in previous.subviews) [self highlight:button];
    if (current != previous) {
        for (EmojiButton *button in current.subviews) [self highlight:button];
    }
    if (self.selectionChanged) self.selectionChanged();
}

- (BOOL)navigate:(SEL)command {
    BOOL horizontal = command == @selector(moveLeft:) || command == @selector(moveRight:);
    if (!horizontal && command != @selector(moveUp:) && command != @selector(moveDown:)) return NO;
    if (!self.selected) return YES;
    NSInteger step = command == @selector(moveLeft:) || command == @selector(moveUp:) ? -1 : 1;
    NSInteger row = self.row, column = self.column;
    if (horizontal) column += step;
    if (!horizontal || column < 0 || column >= (NSInteger)self.rows[row].count) {
        do {
            row += step;
            if (row < 0 || row >= (NSInteger)self.rows.count) return YES;
        } while (!self.rows[row].count);
        NSInteger last = self.rows[row].count - 1;
        column = horizontal ? (step > 0 ? 0 : last) : MIN(column, last);
    }
    [self selectRow:row column:column];
    return YES;
}

- (void)click:(EmojiButton *)button {
    [self selectRow:button.row column:button.column];
    [self accept:NO];
}

- (void)accept:(BOOL)paste {
    NSString *glyph = self.selected.glyph;
    if (!glyph) return;
    NSMutableArray *recent = [self.defaults stringArrayForKey:recentsKey].mutableCopy ?: [NSMutableArray array];
    [recent removeObject:glyph];
    [recent insertObject:glyph atIndex:0];
    if (recent.count > columns) [recent removeLastObject];
    [self.defaults setObject:recent forKey:recentsKey];
    self.choose(glyph, paste);
}

- (void)togglePin:(id)sender {
    EmojiItem *item = self.selected;
    if (!item) return;
    NSMutableArray *pins = [self.defaults stringArrayForKey:favoritesKey].mutableCopy ?: [NSMutableArray array];
    if (self.pinned) [pins removeObject:item.glyph];
    else [pins addObject:item.glyph];
    [self.defaults setObject:pins forKey:favoritesKey];
    if (self.query.length) {
        if (self.selectionChanged) self.selectionChanged();
        return;
    }
    [self filter:@""];
    for (NSInteger row = 0; row < (NSInteger)self.rows.count; row++) {
        NSUInteger column = [self.rows[row] indexOfObject:item];
        if (column != NSNotFound) { [self selectRow:row column:column]; break; }
    }
}

- (void)copyEmoji:(id)sender { [self accept:NO]; }
- (void)pasteEmoji:(id)sender { [self accept:YES]; }

- (NSMenu *)actions {
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Copy" action:@selector(copyEmoji:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Paste" action:@selector(pasteEmoji:) keyEquivalent:@"\r"];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:self.pinned ? @"Remove from Favorites" : @"Add to Favorites"
                    action:@selector(togglePin:) keyEquivalent:@"p"];
    for (NSMenuItem *item in menu.itemArray) if (!item.separatorItem) item.target = self;
    return menu;
}

- (BOOL)handleCommand:(NSEvent *)event {
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if ([key isEqual:@"p"]) {
        if (!event.isARepeat) [self togglePin:nil];
    } else if (event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter) {
        if (!event.isARepeat) [self accept:YES];
    } else if ([key isEqual:@"k"]) {
        if (!self.selected) return YES;
        [self.grid scrollRowToVisible:self.row];
        NSRect rect = [self.grid rectOfRow:self.row];
        NSMenu *menu = self.actions;
        [menu popUpMenuPositioningItem:menu.itemArray.firstObject
                            atLocation:NSMakePoint(29 + self.column * 53, NSMidY(rect)) inView:self.grid];
    } else return NO;
    return YES;
}
@end
