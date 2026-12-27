#import <AppKit/AppKit.h>
#import "Shortcut.h"

@interface AppConfig : NSObject
@property(copy) void (^changed)(NSString *message);
+ (NSString *)identifierForURL:(NSURL *)url;
- (void)reload;
- (BOOL)importPreferences:(NSUserDefaults *)defaults error:(NSError **)error;
@property(readonly) Shortcut *launcherShortcut;
@property(readonly) BOOL showLauncherOnStartup;
- (BOOL)saveLauncherShortcut:(Shortcut *)shortcut error:(NSError **)error;
- (BOOL)saveShowLauncherOnStartup:(BOOL)show error:(NSError **)error;
@property(readonly) BOOL clipboardHistoryEnabled;
- (BOOL)saveClipboardHistoryEnabled:(BOOL)enabled error:(NSError **)error;
- (BOOL)isHidden:(NSString *)identifier;
- (NSArray<NSString *> *)aliasesFor:(NSString *)identifier;
- (NSMenu *)menuForURL:(NSURL *)url;
- (void)manage;
@end
