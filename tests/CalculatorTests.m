#import "../Calculator.h"

static void check(NSString *instant, NSDictionary *cases) {
    NSDate *now = [[NSISO8601DateFormatter new] dateFromString:instant];
    NSCAssert(now, @"Invalid fixture %@", instant);
    NSTimeZone *local = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    for (NSString *query in cases) {
        CalculatorAnswer *answer = calculateTime(query, now, local);
        NSCAssert([(answer.text ?: @"") isEqual:cases[query]], @"%@ at %@ gave %@, expected %@",
                  query, instant, answer.text, cases[query]);
    }
}

int main(void) {
    @autoreleasepool {
        NSDictionary *units = @{
            @"72f to c":@"22.2222 °C", @"-40 °c in fahrenheit":@"-40 °F",
            @"273.15 k to c":@"0 °C", @"185 lbs to kg":@"83.9146 kg",
            @"16gb to mb":@"16,000 MB", @"1 gib in mib":@"1,024 MiB",
            @"8 bits to bytes":@"1 B", @"1,000 meters to km":@"1 km",
            @"1 in in cm":@"2.54 cm", @"1 mile to feet":@"5,280 ft",
            @".5 hours to minutes":@"30 min", @"1 cup to fl oz":@"8 fl oz",
            @"60 mph to km/h":@"96.5606 km/h", @"1 acre to sq ft":@"43,560 ft²",
            @"1 mg to kg":@"1e-06 kg"
        };
        for (NSString *query in units) {
            CalculatorAnswer *answer = convertUnits(query);
            NSCAssert([answer.title isEqual:units[query]], @"%@ gave %@", query, answer.title);
        }
        NSCAssert([convertUnits(@"16gb to mb").text isEqual:@"16000"], @"copy ungrouped number");
        for (NSString *bad in @[@"1", @"1..2 kg to lb", @"12,34 lb to kg", @"5m to s", @"10 oz to ml",
                                 @"km to mi", @"2 km to miles extra", @"1gb to", @"5 usd to eur"])
            NSCAssert(!convertUnits(bad), @"reject %@", bad);
        check(@"2024-01-01T18:00:00Z", @{
            @"days until 2024-04-01":@"91", @"days since 2023-12-31":@"1",
            @"2024-07-01 3pm pt in london":@"2024-07-01 23:00 UTC+01:00",
            @"tomorrow 10:30 in tokyo":@"2024-01-03 03:30 UTC+09:00",
            @"now + 30s":@"2024-01-01 10:00:30 UTC-08:00",
            @"time in  new   york":@"2024-01-01 13:00 UTC-05:00",
            @"90 days from today":@"2024-03-31", @"yesterday":@"2023-12-31",
            @"tomorrow + 2 weeks":@"2024-01-16", @"next monday":@"2024-01-08",
            @"last monday":@"2023-12-25", @"2 days ago":@"2023-12-30",
            @"2024-01-31 + 1 month":@"2024-02-29", @"1 year after 2024-02-29":@"2025-02-28",
            @"1 day before 2025-01-01":@"2024-12-31", @"2023-02-29":@"", @"2024-13-01":@"",
            @"time in tokyo":@"2024-01-02 03:00 UTC+09:00", @"3pm pst in london":@"2024-01-01 23:00 UTC+00:00",
            @"23:30 + 90 min":@"2024-01-02 01:00 UTC-08:00", @"12am - 1h":@"2023-12-31 23:00 UTC-08:00",
            @"12pm to utc":@"2024-01-01 20:00 UTC+00:00", @"9am tokyo to local":@"2024-01-01 16:00 UTC-08:00",
            @"09:00 utc+05:30 in utc":@"2024-01-01 03:30 UTC+00:00",
            @"time in ist":@"", @"3pm cst to london":@"", @"25:00 to utc":@"", @"13pm to utc":@"",
            @"9:60 to utc":@"", @"3 to london":@"", @"time in nowhere":@"", @"time in utc+15":@"",
            @"1 day from":@"", @"time":@"", @"in":@"", @"caf 45m":@"", @"now + 999999 years":@""
        });
        check(@"2024-07-01T17:00:00Z", @{
            @"3pm pst in london":@"2024-07-02 00:00 UTC+01:00",
            @"3pm pt in london":@"2024-07-01 23:00 UTC+01:00",
            @"15:00 america/los_angeles to new york":@"2024-07-01 18:00 UTC-04:00"
        });
        check(@"2024-03-10T07:30:00Z", @{
            @"today":@"2024-03-09", @"now + 1 day":@"2024-03-10 23:30 UTC-07:00",
            @"in 24h":@"2024-03-11 00:30 UTC-07:00"
        });
        check(@"2024-03-10T09:30:00Z", @{
            @"2:30am pt in utc":@"", @"1:30am + 1 hour":@"2024-03-10 03:30 UTC-07:00"
        });
        check(@"2024-11-03T08:00:00Z", @{
            @"1:30am pt in utc":@"", @"1:30am pst in utc":@"2024-11-03 09:30 UTC+00:00"
        });
    }
}
