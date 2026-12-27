#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface Clip : NSObject
@property(readonly, copy) NSString *title;
@property(readonly, nullable) NSImage *thumbnail;
@property(readonly, nullable) NSString *text;
- (BOOL)matches:(NSString *)query;
- (BOOL)writeTo:(NSPasteboard *)board;
- (NSView *)previewInFrame:(NSRect)frame;
@end

@interface ClipboardHistory : NSObject
- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithFile:(NSURL *)file error:(NSError **)error;
@property(readonly, copy) NSArray<Clip *> *items;
@property(copy, nullable) void (^saveFailed)(void);
- (BOOL)captureFrom:(NSPasteboard *)board;
- (BOOL)removeClip:(Clip *)clip;
- (BOOL)replaceClip:(Clip *)clip withText:(NSString *)text;
- (BOOL)clear;
@end

NS_ASSUME_NONNULL_END
