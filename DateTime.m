#import "Calculator.h"

// Patterns are constant and anchored. Never compile user text as a pattern.
static NSArray<NSString *> *parse(NSString *query, NSString *pattern) {
    static NSCache *patterns;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ patterns = [NSCache new]; });
    NSRegularExpression *regex = [patterns objectForKey:pattern];
    if (!regex) {
        regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
        [patterns setObject:regex forKey:pattern];
    }
    NSTextCheckingResult *result = [regex firstMatchInString:query options:0 range:NSMakeRange(0, query.length)];
    if (!result) return nil;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 1; i < result.numberOfRanges; i++) {
        NSRange range = [result rangeAtIndex:i];
        [parts addObject:range.location == NSNotFound ? @"" : [query substringWithRange:range]];
    }
    return parts;
}

static NSTimeZone *zone(NSString *name, NSTimeZone *local) {
    if (!name.length || [name isEqual:@"local"] || [name isEqual:@"here"]) return local;
    static NSDictionary *cities, *offsets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        offsets = @{@"utc":@0, @"gmt":@0, @"pst":@-8, @"pdt":@-7, @"mst":@-7, @"mdt":@-6,
                    @"cdt":@-5, @"est":@-5, @"edt":@-4, @"jst":@9};
        NSMutableDictionary *names = [NSMutableDictionary dictionary];
        for (NSString *identifier in NSTimeZone.knownTimeZoneNames) {
            if (![identifier containsString:@"/"] || [identifier hasPrefix:@"Etc/"]) continue;
            names[identifier.lowercaseString] = identifier;
            NSString *city = [identifier.lastPathComponent.lowercaseString stringByReplacingOccurrencesOfString:@"_" withString:@" "];
            if (city.length > 3) names[city] = names[city] ? @"" : identifier;
        }
        [names addEntriesFromDictionary:@{
            @"pt":@"America/Los_Angeles", @"pacific":@"America/Los_Angeles",
            @"la":@"America/Los_Angeles", @"sf":@"America/Los_Angeles", @"san francisco":@"America/Los_Angeles",
            @"seattle":@"America/Los_Angeles", @"mt":@"America/Denver", @"mountain":@"America/Denver",
            @"ct":@"America/Chicago", @"central":@"America/Chicago", @"et":@"America/New_York",
            @"eastern":@"America/New_York", @"nyc":@"America/New_York", @"ny":@"America/New_York",
            @"boston":@"America/New_York", @"uk":@"Europe/London", @"india":@"Asia/Kolkata",
            @"kolkata":@"Asia/Kolkata", @"delhi":@"Asia/Kolkata", @"mumbai":@"Asia/Kolkata",
            @"hawaii":@"Pacific/Honolulu", @"china":@"Asia/Shanghai", @"beijing":@"Asia/Shanghai", @"japan":@"Asia/Tokyo"
        }];
        cities = names;
    });
    NSNumber *hours = offsets[name];
    if (hours) return [NSTimeZone timeZoneForSecondsFromGMT:hours.integerValue * 3600];
    if ([cities[name] length]) return [NSTimeZone timeZoneWithName:cities[name]];
    NSArray *offset = parse(name, @"^(?:utc|gmt)([+-])([0-9]{1,2})(?::?([0-9]{2}))?$");
    if (!offset || [offset[2] integerValue] >= 60) return nil;
    NSInteger minutes = [offset[1] integerValue] * 60 + [offset[2] integerValue];
    if (minutes > 14 * 60) return nil;
    return [NSTimeZone timeZoneForSecondsFromGMT:minutes * ([offset[0] isEqual:@"-"] ? -60 : 60)];
}

static NSCalendar *calendar(NSTimeZone *zone) {
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = zone;
    return cal;
}

typedef NS_ENUM(NSInteger, DatePrecision) { DateOnly, Minutes, Seconds };

static CalculatorAnswer *formatDate(NSDate *date, NSTimeZone *target, DatePrecision precision) {
    if (!date) return nil;
    NSCalendar *cal = calendar(target);
    if ([cal component:NSCalendarUnitEra fromDate:date] != 1 || [cal component:NSCalendarUnitYear fromDate:date] > 9999) return nil;
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.calendar = cal;
    format.timeZone = target;
    CalculatorAnswer *answer = [CalculatorAnswer new];
    answer.refreshInterval = precision == Seconds ? 1 : 60;
    NSArray *copyFormats = @[@"yyyy-MM-dd", @"yyyy-MM-dd HH:mm 'UTC'xxx", @"yyyy-MM-dd HH:mm:ss 'UTC'xxx"];
    NSArray *titles = @[@"EEEE, MMMM d, yyyy", @"h:mm a  ·  EEE, MMM d, yyyy  ·  'UTC'xxx",
                        @"h:mm:ss a  ·  EEE, MMM d, yyyy  ·  'UTC'xxx"];
    format.dateFormat = copyFormats[precision];
    answer.text = [format stringFromDate:date];
    format.dateFormat = titles[precision];
    answer.title = [format stringFromDate:date];
    return answer;
}

#define ISO_DATE @"[0-9]{4}-[0-9]{2}-[0-9]{2}"
#define BASE_DATE @"(today|tomorrow|yesterday|now|" ISO_DATE @")"
#define INTERVAL @"([0-9]{1,6}) *(years?|yrs?|y|months?|mos?|weeks?|wks?|w|days?|d|hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)"
#define TIME @"([0-9]{1,2})(?::([0-9]{2}))? *(am|pm)?"

static NSDate *baseDate(NSString *name, NSDate *now, NSCalendar *cal) {
    if ([name isEqual:@"now"]) return now;
    NSDate *day = [cal startOfDayForDate:now];
    if ([name isEqual:@"today"]) return day;
    if ([name isEqual:@"yesterday"]) return [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:day options:0];
    if ([name isEqual:@"tomorrow"]) return [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:day options:0];
    NSArray *iso = [name componentsSeparatedByString:@"-"];
    NSDateComponents *parts = [NSDateComponents new];
    parts.year = [iso[0] integerValue];
    parts.month = [iso[1] integerValue];
    parts.day = [iso[2] integerValue];
    if (!parts.year || ![parts isValidDateInCalendar:cal]) return nil;
    return [cal dateFromComponents:parts];
}

static NSCalendarUnit intervalUnit(NSString *name) {
    if ([name hasPrefix:@"y"]) return NSCalendarUnitYear;
    if ([name hasPrefix:@"mo"]) return NSCalendarUnitMonth;
    if ([name hasPrefix:@"w"]) return NSCalendarUnitWeekOfYear;
    if ([name hasPrefix:@"d"]) return NSCalendarUnitDay;
    if ([name hasPrefix:@"h"]) return NSCalendarUnitHour;
    if ([name hasPrefix:@"m"]) return NSCalendarUnitMinute;
    return NSCalendarUnitSecond;
}

static CalculatorAnswer *shift(NSDate *base, NSInteger amount, NSString *unit, NSCalendar *cal, BOOL clock) {
    if (!base) return nil;
    NSCalendarUnit field = intervalUnit(unit);
    if ((field == NSCalendarUnitYear && labs(amount) > 9999) ||
        (field == NSCalendarUnitMonth && labs(amount) > 119988)) return nil;
    NSDate *date = [cal dateByAddingUnit:field value:amount toDate:base options:0];
    DatePrecision precision = DateOnly;
    if (clock || field == NSCalendarUnitHour || field == NSCalendarUnitMinute) precision = Minutes;
    if (field == NSCalendarUnitSecond) precision = Seconds;
    return formatDate(date, cal.timeZone, precision);
}

// Match the wall time on the source's own date. Skip gaps and reject repeated
// times so the user can specify a fixed offset to choose an occurrence.
static NSDate *wallTime(NSArray<NSString *> *parts, NSDate *day, NSCalendar *cal) {
    NSInteger hour = parts[0].integerValue, minute = parts[1].integerValue;
    if (minute > 59 || !day) return nil;
    if (parts[2].length) {
        if (!hour || hour > 12) return nil;
        hour = hour % 12 + ([parts[2] isEqual:@"pm"] ? 12 : 0);
    } else if (!parts[1].length || hour > 23) return nil;
    NSDate *first = [cal dateBySettingHour:hour minute:minute second:0 ofDate:day options:NSCalendarMatchFirst];
    NSDate *last = [cal dateBySettingHour:hour minute:minute second:0 ofDate:day options:NSCalendarMatchLast];
    if (![first isEqual:last] || ![cal isDate:first inSameDayAsDate:day] ||
        [cal component:NSCalendarUnitHour fromDate:first] != hour ||
        [cal component:NSCalendarUnitMinute fromDate:first] != minute) return nil;
    return first;
}

CalculatorAnswer *calculateTime(NSString *query, NSDate *now, NSTimeZone *local) {
    if (!query.length || query.length > 256) return nil;
    if ([query containsString:@"  "])
        query = [query stringByReplacingOccurrencesOfString:@" +" withString:@" " options:NSRegularExpressionSearch
                                                     range:NSMakeRange(0, query.length)];
    NSArray<NSString *> *p = parse(query, @"^(?:time in|now in|time at|time) (.+)$");
    if (p) {
        NSTimeZone *target = zone(p[0], local);
        return target ? formatDate(now, target, Minutes) : nil;
    }
    NSCalendar *cal = calendar(local);
    p = parse(query, @"^" BASE_DATE @"$");
    if (p) return formatDate(baseDate(p[0], now, cal), local, [p[0] isEqual:@"now"] ? Minutes : DateOnly);
    p = parse(query, @"^days (since|until) " BASE_DATE @"$");
    if (p) {
        NSDate *date = baseDate(p[1], now, cal);
        if (!date) return nil;
        NSInteger days = [cal components:NSCalendarUnitDay fromDate:[cal startOfDayForDate:now]
                                  toDate:[cal startOfDayForDate:date] options:0].day;
        if ([p[0] isEqual:@"since"]) days = -days;
        CalculatorAnswer *answer = [CalculatorAnswer new];
        answer.refreshInterval = 60;
        answer.text = @(days).stringValue;
        answer.title = [NSString stringWithFormat:@"%@ %@", calculatorTitle(answer.text), labs(days) == 1 ? @"day" : @"days"];
        return answer;
    }
    p = parse(query, @"^(next|last) (sunday|monday|tuesday|wednesday|thursday|friday|saturday)$");
    if (p) {
        NSInteger wanted = [@[@"sunday", @"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday"] indexOfObject:p[1]] + 1;
        NSInteger days = (wanted - [cal component:NSCalendarUnitWeekday fromDate:now] + 6) % 7 + 1;
        if ([p[0] isEqual:@"last"]) days = days == 7 ? -7 : days - 7;
        return shift(now, days, @"days", cal, NO);
    }
    p = parse(query, @"^" BASE_DATE @" *([+-]) *" INTERVAL @"$");
    if (p) return shift(baseDate(p[0], now, cal), p[2].integerValue * ([p[1] isEqual:@"-"] ? -1 : 1),
                        p[3], cal, [p[0] isEqual:@"now"]);
    p = parse(query, @"^" INTERVAL @" (from|after|before) " BASE_DATE @"$");
    if (p) return shift(baseDate(p[3], now, cal), p[0].integerValue * ([p[2] isEqual:@"before"] ? -1 : 1),
                        p[1], cal, [p[3] isEqual:@"now"]);
    p = parse(query, @"^in " INTERVAL @"$");
    if (p) return shift(now, p[0].integerValue, p[1], cal, NO);
    p = parse(query, @"^" INTERVAL @" (ago|from now|later)$");
    if (p) return shift(now, p[0].integerValue * ([p[2] isEqual:@"ago"] ? -1 : 1), p[1], cal, NO);
    p = parse(query, @"^" TIME @" *([+-]) *" INTERVAL @"$");
    if (p) return shift(wallTime(p, now, cal), p[4].integerValue * ([p[3] isEqual:@"-"] ? -1 : 1), p[5], cal, YES);
    p = parse(query, @"^(?:" BASE_DATE @" )?" TIME @"(?: (.+?))? (?:to|in) (.+)$");
    if (!p) return nil;
    NSTimeZone *source = zone(p[4], local), *target = zone(p[5], local);
    if (!source || !target) return nil;
    NSCalendar *origin = calendar(source);
    NSDate *day = p[0].length ? baseDate(p[0], now, origin) : now;
    return formatDate(wallTime([p subarrayWithRange:NSMakeRange(1, 3)], day, origin), target, Minutes);
}
