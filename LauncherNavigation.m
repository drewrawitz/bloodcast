#import "Launcher.h"

// Only retain navigation state for the current invocation. Rebuild the
// parent's live results instead of storing clips, actions or process data.
@interface PagePosition : NSObject
@property LauncherPage page;
@property NSString *query, *selection;
@property NSRange caret;
@property NSPoint scroll;
@property Project *portScope;
@property NSString *audioDirection;
@end
@implementation PagePosition
@end

@implementation Launcher (Navigation)
- (void)showPage:(LauncherPage)page {
    if (page == self.page) {
        [self.panel makeFirstResponder:self.search];
        self.search.stringValue = @"";
        [self refresh];
        return;
    }
    if (!self.navigation) self.navigation = [NSMutableArray array];
    PagePosition *position = [PagePosition new];
    position.page = self.page;
    if (self.page == LauncherPorts) position.portScope = self.portScope;
    if (self.page == LauncherAudio) position.audioDirection = self.audioDirection;
    position.query = self.search.stringValue;
    position.caret = self.search.currentEditor.selectedRange;
    position.selection = self.selectedEntry.identity;
    position.scroll = self.table.visibleRect.origin;
    [self.navigation addObject:position];
    [self.panel makeFirstResponder:self.search];
    self.page = page;
    self.search.stringValue = @"";
    [self refresh];
}

- (void)goBack {
    PagePosition *position = self.navigation.lastObject;
    [self.navigation removeLastObject];
    self.page = position ? position.page : LauncherHome;
    self.portScope = position.portScope;
    self.audioDirection = position.audioDirection;
    self.search.stringValue = position.query ?: @"";
    [self refresh];
    if (!position) return;
    if (NSMaxRange(position.caret) <= position.query.length)
        [self.search.currentEditor setSelectedRange:position.caret];
    [self.table scrollPoint:position.scroll];
    for (NSUInteger i = 0; i < self.rows.count; i++) {
        if ([self.rows[i].identity isEqual:position.selection]) {
            [self selectRow:i];
            break;
        }
    }
}
@end
