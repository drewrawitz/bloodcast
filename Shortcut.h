#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, ShortcutAction) {
    ShowLauncher, FirstThird, CenterThird, LastThird, MaximizeWindow, ShowClipboard, ShortcutCount
};

// A portable name for the physical key and modifiers used by RegisterEventHotKey.
@interface Shortcut : NSObject
@property(readonly) UInt32 code, modifiers;
@property(readonly) NSString *name, *label;
+ (NSString *)titleFor:(ShortcutAction)action;
+ (NSString *)configKeyFor:(ShortcutAction)action;
+ (instancetype)defaultFor:(ShortcutAction)action;
+ (instancetype)parse:(NSString *)name;
+ (instancetype)key:(UInt32)code modifiers:(UInt32)modifiers;
@end
