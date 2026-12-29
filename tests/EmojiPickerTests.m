#import "../EmojiPicker.h"
#import <Carbon/Carbon.h>

// Load the real panel from Blood's cdylib without starting the app delegate,
// registering global shortcuts or changing the running Bloodcast session.
@protocol TestLauncher
- (void)buildPanel;
- (void)refresh;
@property(readonly) NSPanel *panel;
@property(readonly) NSTextField *search;
@property(readonly) EmojiPicker *emoji;
@end

static void press(NSPanel *panel, NSString *string, unsigned short code, NSEventModifierFlags flags) {
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        characters:string charactersIgnoringModifiers:string isARepeat:NO keyCode:code]];
}

static void typeQuery(NSPanel *panel, NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++)
        press(panel, [text substringWithRange:NSMakeRange(i, 1)], 0, 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        id<TestLauncher> launcher = [NSClassFromString(@"Launcher") new];
        NSCAssert(launcher, @"Load launcher from development library");
        [launcher buildPanel];
        NSPanel *panel = launcher.panel;
        NSTextField *search = launcher.search;
        EmojiPicker *picker = launcher.emoji;
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        [picker setValue:defaults forKey:@"defaults"];
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        __block BOOL pasted = NO;
        picker.choose = ^(NSString *glyph, BOOL paste) {
            [board clearContents];
            [board setString:glyph forType:NSPasteboardTypeString];
            pasted = paste;
        };
        [panel center];
        [panel makeKeyAndOrderFront:nil];
        [panel makeFirstResponder:search];
        [launcher refresh];
        CGFloat top = NSMaxY(panel.frame);
        CGFloat inset = NSHeight(panel.frame) - NSMaxY(search.frame);
        typeQuery(panel, @"emoji");
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert(!picker.hidden && !search.stringValue.length && picker.selected, @"Open grid");
        NSString *first = picker.selected.glyph;
        NSEventModifierFlags arrows = NSEventModifierFlagFunction | NSEventModifierFlagNumericPad;
        press(panel, @"\uF703", kVK_RightArrow, arrows);
        NSCAssert(![first isEqual:picker.selected.glyph], @"Right moves selection while editing");
        press(panel, @"\uF701", kVK_DownArrow, arrows);
        press(panel, @"\uF700", kVK_UpArrow, arrows);
        press(panel, @"\uF702", kVK_LeftArrow, arrows);
        NSCAssert([first isEqual:picker.selected.glyph], @"Back to the original tile");
        typeQuery(panel, @"fire");
        NSCAssert([picker.selected.glyph isEqual:@"🔥"], @"First match");
        NSCAssert(NSHeight(panel.frame) - NSMaxY(search.frame) == inset, @"Search field stays anchored");
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:@"🔥"] && !pasted, @"Copy only");
        typeQuery(panel, @"zzzzzz");
        NSCAssert(!picker.selected, @"No stale tile");
        NSInteger changes = board.changeCount;
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert(board.changeCount == changes, @"Empty results do nothing");
        press(panel, @"\033", kVK_Escape, 0);
        NSCAssert(picker.hidden && [search.stringValue isEqual:@"emoji"], @"Restore parent search");
        search.stringValue = @"";
        typeQuery(panel, @":thumbs_up:");
        NSCAssert([picker.selected.glyph isEqual:@"👍"], @"Inline shortcode");
        press(panel, @"p", kVK_ANSI_P, NSEventModifierFlagCommand);
        NSCAssert(picker.pinned, @"Pin");
        press(panel, @"\033", kVK_Escape, 0);
        typeQuery(panel, @"emoji");
        press(panel, @"\r", kVK_Return, 0);
        NSCAssert([picker.selected.glyph isEqual:@"👍"], @"Favorite first");
        press(panel, @"\uF701", kVK_DownArrow, arrows);
        NSCAssert([picker.selected.glyph isEqual:@"🔥"], @"Skip heading to recent pick");
        press(panel, @"\033", kVK_Escape, 0);
        search.stringValue = @"";
        typeQuery(panel, @":3000");
        NSCAssert(picker.hidden, @"Leave port queries alone");
        search.stringValue = @"";
        typeQuery(panel, @":fire");
        NSCAssert(!picker.hidden && [picker.selected.glyph isEqual:@"🔥"], @"No closing colon needed");
        NSCAssert(NSMaxY(panel.frame) == top && NSHeight(panel.frame) - NSMaxY(search.frame) == inset,
                  @"Inline results resize below search");
        press(panel, @"\r", kVK_Return, NSEventModifierFlagCommand);
        NSCAssert(pasted, @"Command Return requests paste");
        [panel orderOut:nil];
        [board releaseGlobally];
        [defaults removePersistentDomainForName:suite];
    }
}
