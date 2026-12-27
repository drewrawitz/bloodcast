#import <AppKit/AppKit.h>

@class AppConfig;

@interface Settings : NSObject <NSWindowDelegate>
- (instancetype)initWithConfig:(AppConfig *)config;
- (void)reload;
- (void)selectQuicklinks;
- (void)editSnippet:(NSString *)trigger;
- (void)applicationsDidChange;
@property(readonly) NSString *shortcut;
- (NSString *)shortcutLabel:(NSUInteger)action;
- (void)pressedWhileRecording:(NSUInteger)action;
@property(copy) void (^changed)(void);
@property(copy) BOOL (^historyEnabled)(void);
@property(copy) void (^toggleHistory)(void);
@property(copy) void (^refreshApps)(void);
@property(copy) NSArray<NSURL *> *(^appURLs)(void);
@property(readonly) BOOL recording;
- (void)stopRecording;
- (void)show;
@end
