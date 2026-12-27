#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface Clip : NSObject
@property(readonly, copy) NSString *title;
@property(readonly, nullable) NSImage *thumbnail;
- (BOOL)matches:(NSString *)query;
- (BOOL)writeTo:(NSPasteboard *)board;
- (NSView *)previewInFrame:(NSRect)frame;
@end

@interface ClipboardHistory : NSObject
@property(readonly, copy) NSArray<Clip *> *items;
- (BOOL)captureFrom:(NSPasteboard *)board;
- (BOOL)removeClip:(Clip *)clip;
- (void)clear;
@end

NS_ASSUME_NONNULL_END
