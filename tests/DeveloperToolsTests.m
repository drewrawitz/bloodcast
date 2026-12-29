#import "../DeveloperTools.h"
#import "../Cron.h"

static NSString *first(NSString *query) {
    return developerResults(query, nil).firstObject.text;
}

int main(void) {
    @autoreleasepool {
        for (NSArray *pair in @[
            @[@"base64 hello", @"aGVsbG8="], @[@"BASE64 encode  Hi ", @"IEhpIA=="],
            @[@"decode aGVsbG8=", @"hello"], @[@"base64 decode 8J+YgA==", @"😀"],
            @[@"url encode  café/?+ ", @"%20caf%C3%A9%2F%3F%2B%20"],
            @[@"url decode a+b%20c", @"a+b c"], @[@"#abc", @"#aabbcc"],
            @[@"RGB(255, 71, 87)", @"#ff4757"],
            @[@"cron */15 * * * *", @"Every 15 minutes"],
            @[@"cron 0 9 * * MON-FRI", @"At 09:00 on weekdays"],
            @[@"cron 30 6 1 JAN,APR SUN", @"At 06:30 on day 1 of the month or on Sun (only in Jan, Apr)"],
            @[@"cron 0 0 * * *", @"At 00:00 every day"],
            @[@"cron 0 * * * *", @"Every hour on the hour"],
            @[@"cron 0 */2 * * *", @"Every 2 hours from midnight"],
            @[@"cron 0 0 * * 0-7", @"At 00:00 on Sun through Sat"],
            @[@"cron * * * * *", @"Every minute"],
            @[@"json {\"foo\":1}", @"{\n  \"foo\": 1\n}"]
        ]) NSCAssert([first(pair[0]) isEqual:pair[1]], @"%@ produced %@", pair, first(pair[0]));
        for (NSString *invalid in @[@"decode !!!!", @"decode /w==", @"base64 decode aGVsbG8!", @"url decode %ZZ",
            @"#abcd", @"#gggggg", @"rgb(0, -1, 0)", @"rgb(256,0,0)", @"json {\"foo\":1,}", @"json [",
            @"cron * * * *", @"cron 0 0 0 * * *", @"cron 60 * * * *", @"cron */0 * * * *",
            @"cron 0 24 * * *", @"cron 0 9 * * 5-1", @"cron 0 0 1 * */2", @"cron 0 0 1 13 *",
            @"cron 0 0 * * 8", @"cron 0 0 * * 1#2", @"base64", @"url", @"json", @"calendar"])
            NSCAssert(!first(invalid), @"Unexpected answer for %@", invalid);
        NSCAssert([explainCron(@"*/7 * * * *") containsString:@"56"], @"Step resets hourly");
        NSCAssert([first(@"json [\"🚀\"]") isEqual:@"[\n  \"🚀\"\n]"], @"Non-BMP JSON string");
        NSString *json = @"[ { \"k\" : \"a, \\\" b }\" , \"k\": 123456789012345678901 }, [],true ]";
        NSArray<DeveloperResult *> *items = clipTransformations(json);
        NSCAssert([items[1].text isEqual:@"[{\"k\":\"a, \\\" b }\",\"k\":123456789012345678901},[],true]"], @"%@", items);
        NSCAssert([first([@"decode " stringByAppendingString:first([@"base64 " stringByAppendingString:items[0].text])])
                   isEqual:items[0].text], @"Multiline UTF-8");
        for (NSArray *pair in @[@[@"#ff4757", @"hsl(355, 100%, 64%)"], @[@"#fff", @"hsl(0, 0%, 100%)"],
                                @[@"#000", @"hsl(0, 0%, 0%)"]])
            NSCAssert([developerResults(pair[0], nil)[2].text isEqual:pair[1]], @"%@", pair);
        NSCAssert(!clipTransformations(nil).count && clipTransformations(@"hello").count == 1, @"Applicable actions only");
    }
}
