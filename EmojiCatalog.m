#import "EmojiCatalog.h"
#import <CoreText/CoreText.h>

@interface EmojiItem ()
@property(nonatomic, copy) NSString *glyph, *name, *category;
@property(nonatomic, copy) NSString *label, *keywords;
@property(nonatomic, copy) NSArray<NSString *> *aliases;
@end
@implementation EmojiItem
@end

// Newer emoji can render as multiple unrelated symbols on older versions of macOS.
static BOOL supported(NSString *glyph, NSDictionary *attributes) {
    NSAttributedString *text = [[NSAttributedString alloc] initWithString:glyph attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    // A handshake can be two overlaid glyphs at one em. Check the final width
    // and the actual font so neither split sequences nor fallback boxes appear.
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    BOOL valid = NO;
    if (CFArrayGetCount(runs) == 1) {
        CTRunRef run = CFArrayGetValueAtIndex(runs, 0);
        CTFontRef font = CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
        valid = (CTFontGetSymbolicTraits(font) & kCTFontTraitColorGlyphs) &&
                CTLineGetTypographicBounds(line, NULL, NULL, NULL) <= CTFontGetSize(font);
    }
    CFRelease(line);
    return valid;
}

static NSString *normalized(NSString *s) {
    static NSCharacterSet *separators;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        separators = [NSCharacterSet characterSetWithCharactersInString:@"_-\t\n"];
    });
    NSString *folded = [s.lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil];
    // Labels like "flag: United States" and "family: man, woman, girl" should
    // also match the same words without punctuation.
    folded = [folded stringByReplacingOccurrencesOfString:@":" withString:@""];
    folded = [folded stringByReplacingOccurrencesOfString:@"," withString:@""];
    return [[folded componentsSeparatedByCharactersInSet:separators] componentsJoinedByString:@" "];
}

// One missing, extra, swapped or mistyped letter. Only used on an otherwise empty search.
static BOOL typo(const char *a, const char *b) {
    while (*a && *a == *b) { a++; b++; }
    if (!*a || !*b) return strlen(a) + strlen(b) <= 1;
    return !strcmp(a + 1, b) || !strcmp(a, b + 1) || !strcmp(a + 1, b + 1) ||
           (a[0] == b[1] && a[1] == b[0] && !strcmp(a + 2, b + 2));
}

@implementation EmojiCatalog {
    NSArray<EmojiItem *> *_items, *_variants;
    NSDictionary<NSString *, EmojiItem *> *_byGlyph;
}

+ (instancetype)shared {
    static EmojiCatalog *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ catalog = [[self alloc] init]; });
    return catalog;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *path = [bundle pathForResource:@"emoji" ofType:@"tsv"];
    if (!path && ![bundle.bundlePath.pathExtension isEqual:@"app"]) path = @"resources/emoji.tsv";
    NSString *data = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
    if (!data) NSLog(@"Cannot load Bloodcast emoji catalog");

    NSMutableArray *items = [NSMutableArray array], *variants = [NSMutableArray array];
    NSMutableDictionary *byGlyph = [NSMutableDictionary dictionary];
    CTFontRef font = CTFontCreateWithName(CFSTR("AppleColorEmoji"), 32, NULL);
    NSDictionary *attributes = @{(__bridge NSString *)kCTFontAttributeName: CFBridgingRelease(font)};
    NSString *category = nil;
    EmojiItem *base = nil;
    // Each [category] contains glyph, name, aliases and optional keywords.
    // Two-column rows are skin tones of the preceding base, sharing its keywords.
    for (NSString *line in [data componentsSeparatedByString:@"\n"]) @autoreleasepool {
        if ([line hasPrefix:@"["] && [line hasSuffix:@"]"]) {
            category = [line substringWithRange:NSMakeRange(1, line.length - 2)];
            base = nil;
            continue;
        }
        NSArray<NSString *> *fields = [line componentsSeparatedByString:@"\t"];
        if (!category || fields.count < 2) continue;
        BOOL variant = fields.count == 2;
        if (!variant) base = nil;
        if ((variant && !base) || !supported(fields[0], attributes)) continue;
        EmojiItem *item = [EmojiItem new];
        item.glyph = fields[0];
        item.name = fields[1].capitalizedString;
        item.category = category;
        item.label = normalized(fields[1]);
        if (variant) {
            item.aliases = base.aliases;
            item.keywords = base.keywords;
            [variants addObject:item];
        } else {
            item.aliases = [fields[2] componentsSeparatedByString:@" "];
            item.keywords = [NSString stringWithFormat:@" %@ %@", normalized(fields[2]),
                             fields.count > 3 ? normalized(fields[3]) : @""];
            base = item;
            [items addObject:item];
        }
        byGlyph[item.glyph] = item;
    }
    _items = items;
    _variants = variants;
    _byGlyph = byGlyph;
    return self;
}

- (EmojiItem *)itemForGlyph:(NSString *)glyph { return _byGlyph[glyph]; }

- (NSArray<EmojiItem *> *)search:(NSString *)query {
    NSString *key = [query.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([key hasPrefix:@":"]) key = [key substringFromIndex:1];
    if ([key hasSuffix:@":"]) key = [key substringToIndex:key.length - 1];
    if (!key.length) return _items;
    if (_byGlyph[key]) return @[_byGlyph[key]];
    if ([key isEqual:@"+1"]) key = @"thumbsup";
    if ([key isEqual:@"-1"]) key = @"thumbsdown";

    NSMutableArray<NSString *> *terms = [NSMutableArray array], *starts = [NSMutableArray array];
    for (NSString *word in [normalized(key) componentsSeparatedByString:@" "]) {
        if (!word.length) continue;
        [terms addObject:word];
        [starts addObject:[@" " stringByAppendingString:word]];
    }
    if (!terms.count) return @[];
    NSString *phrase = [terms componentsJoinedByString:@" "];
    NSString *alias = [terms componentsJoinedByString:@"_"];
    BOOL tone = [terms containsObject:@"skin"] || [terms containsObject:@"tone"] ||
                (terms.count > 1 && ([terms containsObject:@"light"] || [terms containsObject:@"dark"] ||
                                     [terms containsObject:@"medium"]));
    // Within a tier keep the catalog's category order.
    enum { Exact, Prefix, Name, Keyword, Substring, TierCount };
    NSMutableArray *buckets[TierCount];
    for (NSUInteger i = 0; i < TierCount; i++) buckets[i] = [NSMutableArray array];
    for (EmojiItem *item in tone ? [_items arrayByAddingObjectsFromArray:_variants] : _items) {
        if ([item.label isEqual:phrase] || [item.aliases containsObject:alias]) {
            [buckets[Exact] addObject:item];
        } else if ([item.label hasPrefix:phrase]) {
            [buckets[Prefix] addObject:item];
        } else {
            NSUInteger tier = Name;
            for (NSUInteger i = 0; i < terms.count; i++) {
                NSString *term = terms[i], *start = starts[i];
                if ([item.label hasPrefix:term] || [item.label containsString:start]) continue;
                if ([item.keywords containsString:start]) tier = MAX(tier, Keyword);
                else if ([item.label containsString:term] || [item.keywords containsString:term]) tier = Substring;
                else { tier = TierCount; break; }
            }
            if (tier < TierCount) [buckets[tier] addObject:item];
        }
    }
    BOOL matched = NO;
    for (NSUInteger i = 0; i < TierCount; i++) matched |= buckets[i].count > 0;
    if (!matched && terms.count == 1 && phrase.length >= 4 && [phrase canBeConvertedToEncoding:NSASCIIStringEncoding]) {
        const char *needle = phrase.UTF8String;
        for (EmojiItem *item in _items) {
            if (typo(needle, item.label.UTF8String)) {
                [buckets[Exact] addObject:item];
                continue;
            }
            NSArray *words = [item.aliases arrayByAddingObjectsFromArray:[item.label componentsSeparatedByString:@" "]];
            for (NSString *word in words) {
                if (typo(needle, word.UTF8String)) { [buckets[Name] addObject:item]; break; }
            }
        }
    }
    NSMutableArray *results = buckets[Exact];
    for (NSUInteger i = 1; i < TierCount; i++) [results addObjectsFromArray:buckets[i]];
    return results;
}
@end
