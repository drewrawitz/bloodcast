#import <AppKit/AppKit.h>
#import "EmojiCatalog.h"

@interface EmojiPicker : NSScrollView
- (instancetype)initWithFrame:(NSRect)frame defaults:(NSUserDefaults *)defaults;
@property(copy) void (^selectionChanged)(void);
@property(copy) void (^choose)(NSString *glyph, BOOL paste);
@property(readonly) EmojiItem *selected;
@property(readonly) BOOL pinned;
@property(readonly) CGFloat resultsHeight;
- (void)filter:(NSString *)query;
- (BOOL)navigate:(SEL)command;
- (BOOL)handleCommand:(NSEvent *)event;
- (void)accept:(BOOL)paste;
@end
