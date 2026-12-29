#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EmojiItem : NSObject
@property(nonatomic, readonly, copy) NSString *glyph, *name, *category;
@end

@interface EmojiCatalog : NSObject
+ (instancetype)shared;
// Empty input returns base emoji in category order. Tone variants are searchable.
- (NSArray<EmojiItem *> *)search:(NSString *)query;
- (nullable EmojiItem *)itemForGlyph:(NSString *)glyph;
@end

NS_ASSUME_NONNULL_END
