#import "../EmojiCatalog.h"

static void expectFirst(NSString *query, NSString *glyph) {
    EmojiItem *first = [EmojiCatalog.shared search:query].firstObject;
    NSCAssert([first.glyph isEqual:glyph], @"%@ should find %@ first, got %@", query, glyph, first.glyph);
}

int main(void) {
    @autoreleasepool {
        EmojiCatalog *catalog = EmojiCatalog.shared;
        NSArray<EmojiItem *> *items = [catalog search:@""];
        NSCAssert(items.count > 1800, @"Load the bundled catalog, excluding unsupported sequences");
        NSMutableSet *categories = [NSMutableSet set];
        NSString *previous = nil;
        for (EmojiItem *item in items) {
            NSCAssert(item.name.length && item.category.length && item.glyph.length, @"Every tile has a name and category");
            NSCAssert([catalog itemForGlyph:item.glyph] == item, @"Each glyph has one stable identity");
            if (![item.category isEqual:previous]) {
                NSCAssert(![categories containsObject:item.category], @"Category rows stay together");
                [categories addObject:item.category];
                previous = item.category;
            }
        }
        NSCAssert(categories.count == 9, @"All categories are present");
        NSCAssert(![catalog itemForGlyph:@"unknown"], @"Ignore stale favorites");
        NSCAssert(![catalog search:@"qqqxyzabc"].count, @"No arbitrary matches");
        NSCAssert(![catalog search:@"fire qqqxyzabc"].count, @"Every term is required");

        expectFirst(@":fire", @"🔥");
        expectFirst(@" :FIRE: ", @"🔥");
        expectFirst(@":+1:", @"👍");
        expectFirst(@":-1", @"👎");
        expectFirst(@":100", @"💯");
        expectFirst(@":thumbs_up:", @"👍");
        expectFirst(@"thumbs-down", @"👎");
        expectFirst(@"tears joy", @"😂");
        expectFirst(@"shrug", @"🤷");
        expectFirst(@"shurg", @"🤷");
        expectFirst(@"tea", @"🍵");
        expectFirst(@"lgtm", @"👍");
        expectFirst(@"shipit", @"🚀");
        expectFirst(@"fier", @"🔥");
        expectFirst(@"roket", @"🚀");
        expectFirst(@"heart", @"❤️");
        expectFirst(@"flag us", @"🇺🇸");
        expectFirst(@"Flag: United States", @"🇺🇸");
        expectFirst(@"thumbs up medium skin tone", @"👍🏽");
        for (NSString *glyph in @[@"👨‍👩‍👧‍👦", @"🇺🇸", @"👍🏽", @"🫱🏼‍🫲🏻", @"❤️‍🔥"]) {
            expectFirst(glyph, glyph);
            NSCAssert([catalog search:glyph].count == 1, @"Pasted sequences should match exactly");
        }
    }
}
