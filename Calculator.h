#import <Foundation/Foundation.h>

// Home passes folded search text. Keep the clock and zone explicit for tests.
@interface CalculatorAnswer : NSObject
@property(copy) NSString *title;
@property(copy) NSString *text;
@property NSTimeInterval refreshInterval;
@end

CalculatorAnswer *convertUnits(NSString *query);
CalculatorAnswer *calculateTime(NSString *query, NSDate *now, NSTimeZone *local);
NSString *calculatorTitle(NSString *number);
