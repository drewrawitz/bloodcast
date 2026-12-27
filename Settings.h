#import <AppKit/AppKit.h>

@class AppConfig;

@interface Settings : NSObject <NSWindowDelegate>
- (instancetype)initWithConfig:(AppConfig *)config;
- (void)reload;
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
