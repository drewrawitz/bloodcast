#import <AppKit/AppKit.h>
#import "Shortcut.h"

@interface AppConfig : NSObject
@property(copy) void (^changed)(NSString *message);
+ (NSString *)identifierForURL:(NSURL *)url;
- (void)reload;
- (BOOL)importPreferences:(NSUserDefaults *)defaults error:(NSError **)error;
- (Shortcut *)shortcutFor:(ShortcutAction)action;
@property(readonly) BOOL launchAtLogin;
- (BOOL)saveLaunchAtLogin:(BOOL)enabled error:(NSError **)error;
@property(readonly) BOOL showLauncherOnStartup;
- (BOOL)saveShortcut:(Shortcut *)shortcut forAction:(ShortcutAction)action error:(NSError **)error;
- (BOOL)saveShowLauncherOnStartup:(BOOL)show error:(NSError **)error;
@property(readonly) BOOL clipboardHistoryEnabled;
- (BOOL)saveClipboardHistoryEnabled:(BOOL)enabled error:(NSError **)error;
- (BOOL)isHidden:(NSString *)identifier;
- (NSArray<NSString *> *)aliasesFor:(NSString *)identifier;
- (NSMenu *)menuForURL:(NSURL *)url;
- (NSArray<NSString *> *)configuredApps;
- (void)editAliasesFor:(NSString *)identifier url:(NSURL *)url;
- (void)setHidden:(BOOL)hidden forApp:(NSString *)identifier;
- (void)reveal:(id)sender;
@end
