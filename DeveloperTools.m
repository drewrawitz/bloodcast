#import "DeveloperTools.h"
#import "Cron.h"

@implementation DeveloperResult
- (NSString *)preview {
    NSString *sample = self.text;
    if (sample.length > 180)
        sample = [[sample substringToIndex:NSMaxRange([sample rangeOfComposedCharacterSequenceAtIndex:179])]
                  stringByAppendingString:@"…"];
    return [[sample componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
            componentsJoinedByString:@" ↵ "];
}
@end

static DeveloperResult *result(NSString *action, NSString *text) {
    DeveloperResult *item = [DeveloperResult new];
    item.action = action;
    item.text = text;
    return item;
}

static NSString *trim(NSString *text) {
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static unsigned channel(CGFloat value) {
    return (unsigned)lround(255 * MIN(1, MAX(0, value)));
}

NSString *hexForColor(NSColor *color) {
    NSColor *rgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!rgb) return nil;
    return [NSString stringWithFormat:@"#%02x%02x%02x", channel(rgb.redComponent),
            channel(rgb.greenComponent), channel(rgb.blueComponent)];
}

static NSArray *colors(NSString *input) {
    if (input.length > 64) return nil;
    unsigned r, g, b;
    if ([input hasPrefix:@"#"] && (input.length == 7 || input.length == 4)) {
        NSString *digits = [input substringFromIndex:1];
        if ([digits rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location != NSNotFound)
            return nil;
        unsigned value = (unsigned)strtoul(digits.UTF8String, NULL, 16);
        unsigned scale = digits.length == 3 ? 17 : 1, radix = digits.length == 3 ? 16 : 256;
        r = value / radix / radix * scale;
        g = value / radix % radix * scale;
        b = value % radix * scale;
    } else {
        if (![input.lowercaseString hasPrefix:@"rgb("]) return nil;
        NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:
            @"\\Argb\\(\\s*([0-9]{1,3})\\s*,\\s*([0-9]{1,3})\\s*,\\s*([0-9]{1,3})\\s*\\)\\z"
            options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *match = [pattern firstMatchInString:input options:0 range:NSMakeRange(0, input.length)];
        if (!match) return nil;
        r = [input substringWithRange:[match rangeAtIndex:1]].intValue;
        g = [input substringWithRange:[match rangeAtIndex:2]].intValue;
        b = [input substringWithRange:[match rangeAtIndex:3]].intValue;
        if (MAX(MAX(r, g), b) > 255) return nil;
    }
    NSColor *color = [NSColor colorWithSRGBRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1];
    NSImage *swatch = [NSImage imageWithSize:NSMakeSize(28, 28) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 1, 1) xRadius:6 yRadius:6];
        [color setFill];
        [path fill];
        [[NSColor colorWithWhite:0.6 alpha:0.45] setStroke];
        [path stroke];
        return YES;
    }];
    CGFloat hue, saturation, brightness;
    [color getHue:&hue saturation:&saturation brightness:&brightness alpha:NULL];
    double lightness = brightness * (1 - saturation / 2);
    double sat = saturation ? (brightness - lightness) / MIN(lightness, 1 - lightness) : 0;
    NSArray *items = @[
        result(@"Copy Hex", hexForColor(color)),
        result(@"Copy RGB", [NSString stringWithFormat:@"rgb(%u, %u, %u)", r, g, b]),
        result(@"Copy HSL", [NSString stringWithFormat:@"hsl(%ld, %ld%%, %ld%%)", lround(hue*360)%360, lround(sat*100), lround(lightness*100)])
    ];
    for (DeveloperResult *item in items) item.swatch = swatch;
    return items;
}

// Validate with Foundation but only rewrite whitespace outside strings. Round-tripping
// through dictionaries would change key order, duplicate keys and large numbers.
static NSArray *jsonResults(NSString *input) {
    if (![input hasPrefix:@"{"] && ![input hasPrefix:@"["]) return nil;
    if (![NSJSONSerialization JSONObjectWithData:[input dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]) return nil;
    NSMutableString *pretty = [NSMutableString string], *compact = [NSMutableString string];
    BOOL quoted = NO, escaped = NO;
    NSInteger depth = 0;
    unichar previous = 0;
    for (NSUInteger i = 0; i < input.length; i++) {
        unichar c = [input characterAtIndex:i];
        if (!quoted) {
            if (c == ' ' || c == '\t' || c == '\n' || c == '\r') continue;
            BOOL close = c == '}' || c == ']';
            BOOL afterOpen = previous == '{' || previous == '[';
            if (close && (previous == ',' || --depth < 0)) return nil;
            if ((close || afterOpen || previous == ',') && !(close && afterOpen)) {
                [pretty appendString:@"\n"];
                [pretty appendString:[@"" stringByPaddingToLength:depth*2 withString:@" " startingAtIndex:0]];
            }
            if ((c == '{' || c == '[') && ++depth > 128) return nil;
            if (c == '"') quoted = YES;
        } else if (escaped) escaped = NO;
        else if (c == '\\') escaped = YES;
        else if (c == '"') quoted = NO;
        [compact appendFormat:@"%C", c];
        [pretty appendFormat:@"%C", c];
        if (!quoted && c == ':') [pretty appendString:@" "];
        previous = c;
    }
    return @[result(@"Copy Pretty JSON", pretty), result(@"Copy Minified JSON", compact)];
}

static NSString *decode64(NSString *text) {
    NSData *bytes = [[NSData alloc] initWithBase64EncodedString:text options:0];
    if (!bytes.length || ![[bytes base64EncodedStringWithOptions:0] isEqual:text]) return nil;
    return [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
}

static NSString *encodeURL(NSString *text) {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

static void add(NSMutableArray *items, NSString *action, NSString *text) {
    if (text.length) [items addObject:result(action, text)];
}

NSArray *clipTransformations(NSString *text) {
    if (!text.length) return @[];
    NSString *clean = trim(text);
    NSMutableArray *items = [NSMutableArray array];
    [items addObjectsFromArray:jsonResults(clean) ?: colors(clean) ?: @[]];
    add(items, @"Copy Cron Description", explainCron(clean));
    add(items, @"Copy Base64 Decoded", decode64(text));
    if ([text containsString:@"%"]) add(items, @"Copy URL Decoded", text.stringByRemovingPercentEncoding);
    add(items, @"Copy Base64 Encoded", [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]);
    NSString *encoded = encodeURL(text);
    if (![encoded isEqual:text]) add(items, @"Copy URL Encoded", encoded);
    return items;
}

NSArray *developerResults(NSString *input, NSString *activeUUID) {
    if (activeUUID) return @[result(@"Copy UUID", activeUUID)];
    if (!input.length || input.length > 65536) return @[];
    NSArray *palette = colors(trim(input));
    if (palette) return palette;
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *prefix in @[@"base64 decode ", @"base64 encode ", @"base64 ", @"decode ",
                               @"url encode ", @"url decode ", @"json ", @"cron "]) {
        if ([input rangeOfString:prefix options:NSAnchoredSearch | NSCaseInsensitiveSearch].location != 0) continue;
        NSString *text = [input substringFromIndex:prefix.length];
        if (!text.length) break;
        if ([prefix isEqual:@"json "]) return jsonResults(trim(text)) ?: @[];
        if ([prefix isEqual:@"cron "]) add(items, @"Copy Cron Description", explainCron(trim(text)));
        else if ([prefix isEqual:@"url encode "]) add(items, @"Copy URL Encoded", encodeURL(text));
        else if ([prefix isEqual:@"url decode "]) add(items, @"Copy URL Decoded", text.stringByRemovingPercentEncoding);
        else if ([prefix hasSuffix:@"decode "]) add(items, @"Copy Base64 Decoded", decode64(text));
        else add(items, @"Copy Base64 Encoded", [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]);
        break;
    }
    return items;
}
