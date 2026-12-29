#import <AppKit/AppKit.h>
#import "Shortcut.h"

@interface AppConfig : NSObject
@property(copy) void (^changed)(NSString *message);
+ (NSString *)identifierForURL:(NSURL *)url;
- (void)reload;
@property(readonly) NSArray<NSString *> *projectDirectories;
@property(readonly) NSDictionary<NSString *, NSString *> *folders;
@property(readonly) NSArray<NSString *> *fileSearchDirectories;
+ (NSArray<NSString *> *)parseAliases:(NSString *)input;
@property(readonly) NSDictionary<NSString *, NSString *> *quicklinks;
- (NSURL *)quicklinkForInput:(NSString *)input;
- (BOOL)saveQuicklink:(NSString *)alias template:(NSString *)link replacing:(NSString *)old error:(NSError **)error;
@property(readonly) BOOL snippetsEnabled;
@property(readonly) NSDictionary<NSString *, NSString *> *snippets;
- (BOOL)isPrivateSnippet:(NSString *)trigger;
- (BOOL)saveSnippetsEnabled:(BOOL)enabled error:(NSError **)error;
- (BOOL)saveSnippet:(NSString *)trigger replacement:(NSString *)text private:(BOOL)local
          replacing:(NSString *)old error:(NSError **)error;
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
