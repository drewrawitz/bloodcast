#import <AppKit/AppKit.h>

@interface SnippetMatcher : NSObject
- (instancetype)initWithEntries:(NSDictionary<NSString *, NSString *> *)entries;
- (BOOL)expandKey:(CGEventRef)event send:(void (^)(CGEventRef))send;
- (void)reset;
@end

@interface Snippets : NSObject
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *entries;
@property(readonly) BOOL active;
@end
