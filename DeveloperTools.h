#import <AppKit/AppKit.h>

@interface DeveloperResult : NSObject
@property(copy) NSString *action, *text;
@property(readonly) NSString *preview;
@property NSImage *swatch;
@end

NSArray<DeveloperResult *> *developerResults(NSString *input, NSString *activeUUID);
NSArray<DeveloperResult *> *clipTransformations(NSString *text);
NSString *hexForColor(NSColor *color);
