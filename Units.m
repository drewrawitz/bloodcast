#import "Calculator.h"

@implementation CalculatorAnswer
@end

// Group the integer digits without rounding the clipboard value a second time.
NSString *calculatorTitle(NSString *answer) {
    NSRange point = [answer rangeOfString:@"."];
    NSInteger end = point.location == NSNotFound ? answer.length : point.location;
    NSInteger start = [answer hasPrefix:@"-"] ? 1 : 0;
    if (end - start <= 3 || [answer containsString:@"e"]) return answer;

    NSMutableString *title = [answer mutableCopy];
    for (NSInteger i = end - 3; i > start; i -= 3) [title insertString:@"," atIndex:i];
    return title;
}

// Each family shares a base unit. Offsets are applied before scaling.
typedef struct {
    NSString *__unsafe_unretained names;
    double scale, offset;
} Unit;

static const Unit length[] = {
    {@"mm millimeter millimeters millimetre millimetres", .001, 0},
    {@"cm centimeter centimeters centimetre centimetres", .01, 0},
    {@"m meter meters metre metres", 1, 0},
    {@"km kilometer kilometers kilometre kilometres", 1000, 0},
    {@"in inch inches", .0254, 0}, {@"ft foot feet", .3048, 0},
    {@"yd yard yards", .9144, 0}, {@"mi mile miles", 1609.344, 0}, {0}
};
static const Unit mass[] = {
    {@"mg milligram milligrams", .000001, 0}, {@"g gram grams", .001, 0},
    {@"kg kilo kilos kilogram kilograms", 1, 0}, {@"t tonne tonnes", 1000, 0},
    {@"lb lbs pound pounds", .45359237, 0}, {@"oz ounce ounces", .45359237/16, 0},
    {@"st stone stones", .45359237*14, 0}, {0}
};
static const Unit temperature[] = {
    {@"°C c celsius centigrade ℃", 1, 0}, {@"°F f fahrenheit ℉", 5./9, -32},
    {@"K kelvin", 1, -273.15}, {0}
};
static const Unit volume[] = {
    {@"mL milliliter milliliters millilitre millilitres cc", .001, 0},
    {@"L liter liters litre litres", 1, 0}, {@"gal gallon gallons", 3.785411784, 0},
    {@"qt quart quarts", 3.785411784/4, 0}, {@"pt pint pints", 3.785411784/8, 0},
    {@"cup cups", 3.785411784/16, 0}, {@"floz", 3.785411784/128, 0},
    {@"tbsp tablespoon tablespoons", 3.785411784/256, 0},
    {@"tsp teaspoon teaspoons", 3.785411784/768, 0}, {0}
};
static const Unit duration[] = {
    {@"ms millisecond milliseconds", .001, 0}, {@"s sec secs second seconds", 1, 0},
    {@"min mins minute minutes", 60, 0}, {@"h hr hrs hour hours", 3600, 0},
    {@"d day days", 86400, 0}, {@"wk w week weeks", 604800, 0}, {0}
};
static const Unit speed[] = {
    {@"m/s mps", 1, 0}, {@"km/h kph kmh", 1/3.6, 0}, {@"mph mi/h", .44704, 0},
    {@"kn knot knots", 1.852/3.6, 0}, {0}
};
static const Unit area[] = {
    {@"m² m2 sqm", 1, 0}, {@"km² km2 sqkm", 1e6, 0}, {@"ft² ft2 sqft", .3048*.3048, 0},
    {@"mi² mi2 sqmi", 1609.344*1609.344, 0}, {@"acre acres", 4046.8564224, 0},
    {@"ha hectare hectares", 10000, 0}, {0}
};
static const Unit dataSize[] = {
    {@"bit bits", .125, 0}, {@"B byte bytes", 1, 0}, {@"KB kilobyte kilobytes", 1e3, 0},
    {@"MB megabyte megabytes", 1e6, 0}, {@"GB gigabyte gigabytes", 1e9, 0},
    {@"TB terabyte terabytes", 1e12, 0}, {@"PB petabyte petabytes", 1e15, 0},
    {@"KiB kibibyte kibibytes", 0x1p10, 0}, {@"MiB mebibyte mebibytes", 0x1p20, 0},
    {@"GiB gibibyte gibibytes", 0x1p30, 0}, {@"TiB tebibyte tebibytes", 0x1p40, 0}, {0}
};

CalculatorAnswer *convertUnits(NSString *query) {
    if (query.length > 256 || (![query containsString:@" to "] && ![query containsString:@" in "])) return nil;
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:
            @"^([+-]?(?:(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:[.][0-9]+)?|[.][0-9]+)) *"
             "(fl +oz|sq +[a-z]+|[^ ]+) +(?:to|in) +(fl +oz|sq +[a-z]+|[^ ]+)$" options:0 error:nil];
    });
    NSTextCheckingResult *match = [pattern firstMatchInString:query options:0 range:NSMakeRange(0, query.length)];
    if (!match) return nil;
    double x = [[query substringWithRange:[match rangeAtIndex:1]] stringByReplacingOccurrencesOfString:@"," withString:@""].doubleValue;
    NSString *from = [[query substringWithRange:[match rangeAtIndex:2]] stringByReplacingOccurrencesOfString:@" " withString:@""];
    NSString *to = [[query substringWithRange:[match rangeAtIndex:3]] stringByReplacingOccurrencesOfString:@" " withString:@""];
    static const Unit *families[] = {length, mass, temperature, volume, duration, speed, area, dataSize};
    for (NSUInteger i = 0; i < sizeof families / sizeof *families; i++) {
        const Unit *source = NULL, *target = NULL;
        for (const Unit *u = families[i]; u->names; u++) {
            NSArray *aliases = [u->names.lowercaseString componentsSeparatedByString:@" "];
            if ([aliases containsObject:from]) source = u;
            if ([aliases containsObject:to]) target = u;
        }
        if (!source || !target) continue;
        double y = (x + source->offset) * (source->scale / target->scale) - target->offset;
        if (!isfinite(y)) return nil;
        if (fabs(y) < 1e-12 && families[i] == temperature && source != target) y = 0;
        CalculatorAnswer *answer = [CalculatorAnswer new];
        // Keep four decimal places for everyday quantities and significant
        // digits for tiny values that would otherwise round to zero.
        if (fabs(y) >= 1 && fabs(y) < 1e8) y = round(y * 10000) / 10000;
        answer.text = [NSString stringWithFormat:fabs(y) < 1 ? @"%.5g" : @"%.12g", y == 0 ? 0 : y];
        NSString *symbol = [target->names componentsSeparatedByString:@" "].firstObject;
        answer.title = [NSString stringWithFormat:@"%@ %@", calculatorTitle(answer.text),
                        [symbol isEqual:@"floz"] ? @"fl oz" : symbol];
        return answer;
    }
    return nil;
}
