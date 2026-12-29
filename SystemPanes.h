#import <Foundation/Foundation.h>

@interface SystemPane : NSObject
@property(readonly, copy) NSString *title, *symbol;
@property(readonly) NSURL *url;
+ (NSArray<SystemPane *> *)all;
- (NSUInteger)scoreForQuery:(NSString *)query;
@end
