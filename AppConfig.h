#import <AppKit/AppKit.h>

@interface AppConfig : NSObject
@property(copy) void (^changed)(NSString *message);
+ (NSString *)identifierForURL:(NSURL *)url;
- (void)reload;
@property(readonly) BOOL clipboardHistoryEnabled;
- (BOOL)saveClipboardHistoryEnabled:(BOOL)enabled error:(NSError **)error;
- (BOOL)isHidden:(NSString *)identifier;
- (NSArray<NSString *> *)aliasesFor:(NSString *)identifier;
- (NSMenu *)menuForURL:(NSURL *)url;
- (void)manage;
@end
