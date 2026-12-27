#import <AppKit/AppKit.h>

@interface Settings : NSObject <NSWindowDelegate>
@property(readonly) NSString *shortcut;
@property(copy) NSString *conflicts;
@property(copy) void (^changed)(void);
@property(copy) BOOL (^historyEnabled)(void);
@property(copy) void (^toggleHistory)(void);
@property(copy) void (^refreshApps)(void);
@property(copy) void (^manageApps)(void);
@property(readonly) BOOL recording;
- (void)stopRecording;
- (void)show;
@end
