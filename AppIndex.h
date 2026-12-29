#import <Foundation/Foundation.h>

@interface AppIndex : NSObject
@property(class, readonly) NSArray<NSString *> *roots;
- (void)watch:(void (^)(void))changed;
- (void)recordLaunch:(NSString *)appID query:(NSString *)query;
- (NSString *)preferredAppForQuery:(NSString *)query;
- (void)forgetQuery:(NSString *)query;
- (uint64_t)adjustedScore:(uint64_t)score appID:(NSString *)appID exactName:(BOOL)exact;
@end
