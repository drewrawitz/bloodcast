#import <Foundation/Foundation.h>

// A portable name for the physical key and modifiers used by RegisterEventHotKey.
@interface Shortcut : NSObject
@property(readonly) UInt32 code, modifiers;
@property(readonly) NSString *name, *label;
+ (instancetype)parse:(NSString *)name;
+ (instancetype)key:(UInt32)code modifiers:(UInt32)modifiers;
@end
