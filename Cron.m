#import "Cron.h"

static NSInteger number(NSString *token, NSInteger min, NSInteger max, NSArray *names) {
    if (!token.length || token.length > 3) return -1;
    NSUInteger index = names ? [names indexOfObject:token.capitalizedString] : NSNotFound;
    if (index != NSNotFound) return min + index;
    if ([token rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location != NSNotFound)
        return -1;
    NSInteger value = token.integerValue;
    return value >= min && value <= max ? value : -1;
}

// Expand steps inside their field, since e.g. */7 restarts at the next hour.
static NSIndexSet *field(NSString *input, NSInteger min, NSInteger max, NSArray *names) {
    NSMutableIndexSet *values = [NSMutableIndexSet indexSet];
    for (NSString *part in [input componentsSeparatedByString:@","]) {
        NSArray *step = [part componentsSeparatedByString:@"/"];
        NSInteger stride = step.count == 1 ? 1 : number(step.lastObject, 1, max, nil);
        if (step.count > 2 || stride < 1) return nil;
        NSInteger start = min, end = max;
        if ([step.firstObject isEqual:@"*"]) {
            if (![input isEqual:part]) return nil;
        } else {
            NSArray *range = [step.firstObject componentsSeparatedByString:@"-"];
            if (range.count > 2 || (step.count == 2 && range.count != 2)) return nil;
            start = number(range.firstObject, min, max, names);
            end = number(range.lastObject, min, max, names);
            if (start < min || end < start) return nil;
        }
        for (NSInteger i = start; i <= end; i += stride) [values addIndex:i];
    }
    return values;
}

static NSString *list(NSIndexSet *set, NSArray *names, NSUInteger base) {
    NSMutableArray *parts = [NSMutableArray array];
    [set enumerateRangesUsingBlock:^(NSRange range, __unused BOOL *stop) {
        NSUInteger a = range.location, b = NSMaxRange(range) - 1;
        NSString *first = names ? names[a - base] : @(a).stringValue;
        NSString *last = names ? names[b - base] : @(b).stringValue;
        [parts addObject:a == b ? first : [NSString stringWithFormat:@"%@ through %@", first, last]];
    }];
    return [parts componentsJoinedByString:@", "];
}

NSString *explainCron(NSString *expression) {
    if (!expression.length || expression.length > 256) return nil;
    NSMutableArray<NSString *> *f = [NSMutableArray array];
    for (NSString *part in [expression componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet])
        if (part.length) [f addObject:part];
    if (f.count != 5) return nil;
    NSArray *months = [@"Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec" componentsSeparatedByString:@" "];
    NSArray *days = [@"Sun Mon Tue Wed Thu Fri Sat Sun" componentsSeparatedByString:@" "];
    NSIndexSet *m = field(f[0], 0, 59, nil), *h = field(f[1], 0, 23, nil);
    NSIndexSet *dom = field(f[2], 1, 31, nil), *mon = field(f[3], 1, 12, months);
    NSIndexSet *dow = field(f[4], 0, 7, days);
    if (!m || !h || !dom || !mon || !dow) return nil;
    BOOL date = ![f[2] isEqual:@"*"], weekday = ![f[4] isEqual:@"*"];
    // Wildcard steps differ between cron implementations when both days are restricted.
    if (date && weekday && ([f[2] hasPrefix:@"*"] || [f[4] hasPrefix:@"*"])) return nil;
    NSMutableString *result = [NSMutableString string];
    if (m.count == 1 && h.count == 1) {
        [result appendFormat:@"At %02lu:%02lu", h.firstIndex, m.firstIndex];
    } else if (m.count == 1 && !m.firstIndex && h.count == 24) {
        [result appendString:@"Every hour on the hour"];
    } else if (m.count == 1 && !m.firstIndex && [f[1] hasPrefix:@"*/"] && 24 % [f[1] substringFromIndex:2].integerValue == 0) {
        [result appendFormat:@"Every %lu hours from midnight", 24 / h.count];
    } else {
        if (m.count == 60) [result appendString:@"Every minute"];
        else if ([f[0] hasPrefix:@"*/"] && 60 % [f[0] substringFromIndex:2].integerValue == 0)
            [result appendFormat:@"Every %lu minutes", 60 / m.count];
        else {
            [result appendFormat:@"At minute%@ %@", m.count == 1 ? @"" : @"s", list(m, nil, 0)];
            if (h.count == 24) [result appendString:@" of every hour"];
        }
        if (h.count != 24)
            [result appendFormat:@" during hour%@ %@", h.count == 1 ? @"" : @"s", list(h, nil, 0)];
    }
    if (date) [result appendFormat:@" on day%@ %@ of the month", dom.count == 1 ? @"" : @"s", list(dom, nil, 0)];
    if (weekday) {
        if ([dow containsIndex:7] && [dow containsIndex:0]) {
            NSMutableIndexSet *unique = dow.mutableCopy;
            [unique removeIndex:7];
            dow = unique;
        }
        NSString *which = [dow isEqual:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 5)]] ?
            @"weekdays" : list(dow, days, 0);
        [result appendFormat:@"%@ on %@", date ? @" or" : @"", which];
    }
    if (!date && !weekday && h.count == 1 && m.count == 1) [result appendString:@" every day"];
    if (mon.count != 12) [result appendFormat:@" (only in %@)", list(mon, months, 1)];
    return result;
}
