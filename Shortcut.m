#import "Shortcut.h"
#import <Carbon/Carbon.h>

@implementation Shortcut

+ (NSString *)titleFor:(ShortcutAction)action {
    return @[@"Show Launcher", @"First Third", @"Center Third", @"Last Third", @"Maximize",
             @"Clipboard History"][action];
}

+ (NSString *)configKeyFor:(ShortcutAction)action {
    return @[@"launcherShortcut", @"firstThirdShortcut", @"centerThirdShortcut",
             @"lastThirdShortcut", @"maximizeShortcut", @"clipboardShortcut"][action];
}

+ (instancetype)defaultFor:(ShortcutAction)action {
    return [self parse:@[@"cmd+space", @"ctrl+cmd+left", @"ctrl+cmd+down",
                         @"ctrl+cmd+right", @"ctrl+cmd+space", @"shift+cmd+v"][action]];
}

// Carbon key codes follow physical positions, independent of the active input source.
static NSDictionary<NSString *, NSNumber *> *keys(void) {
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            @"left": @(kVK_LeftArrow), @"down": @(kVK_DownArrow),
            @"right": @(kVK_RightArrow), @"up": @(kVK_UpArrow),
            @"space": @(kVK_Space),
            @"a": @(kVK_ANSI_A), @"b": @(kVK_ANSI_B), @"c": @(kVK_ANSI_C), @"d": @(kVK_ANSI_D),
            @"e": @(kVK_ANSI_E), @"f": @(kVK_ANSI_F), @"g": @(kVK_ANSI_G), @"h": @(kVK_ANSI_H),
            @"i": @(kVK_ANSI_I), @"j": @(kVK_ANSI_J), @"k": @(kVK_ANSI_K), @"l": @(kVK_ANSI_L),
            @"m": @(kVK_ANSI_M), @"n": @(kVK_ANSI_N), @"o": @(kVK_ANSI_O), @"p": @(kVK_ANSI_P),
            @"q": @(kVK_ANSI_Q), @"r": @(kVK_ANSI_R), @"s": @(kVK_ANSI_S), @"t": @(kVK_ANSI_T),
            @"u": @(kVK_ANSI_U), @"v": @(kVK_ANSI_V), @"w": @(kVK_ANSI_W), @"x": @(kVK_ANSI_X),
            @"y": @(kVK_ANSI_Y), @"z": @(kVK_ANSI_Z),
            @"0": @(kVK_ANSI_0), @"1": @(kVK_ANSI_1), @"2": @(kVK_ANSI_2), @"3": @(kVK_ANSI_3),
            @"4": @(kVK_ANSI_4), @"5": @(kVK_ANSI_5), @"6": @(kVK_ANSI_6), @"7": @(kVK_ANSI_7),
            @"8": @(kVK_ANSI_8), @"9": @(kVK_ANSI_9)
        };
    });
    return table;
}

+ (instancetype)parse:(NSString *)name {
    if (![name isKindOfClass:NSString.class]) return nil;
    NSArray *parts = [name.lowercaseString componentsSeparatedByString:@"+"];
    NSNumber *code = keys()[parts.lastObject];
    if (!code) return nil;
    NSDictionary *flags = @{@"ctrl": @(controlKey), @"opt": @(optionKey), @"shift": @(shiftKey), @"cmd": @(cmdKey)};
    UInt32 modifiers = 0;
    for (NSUInteger i = 0; i + 1 < parts.count; i++) {
        UInt32 flag = [flags[parts[i]] unsignedIntValue];
        if (!flag || (modifiers & flag)) return nil;
        modifiers |= flag;
    }
    return [self key:code.unsignedIntValue modifiers:modifiers];
}

+ (instancetype)key:(UInt32)code modifiers:(UInt32)modifiers {
    NSString *key = [keys() allKeysForObject:@(code)].firstObject;
    if (!key || !(modifiers & (controlKey | optionKey | cmdKey)) ||
        (modifiers & ~(controlKey | optionKey | shiftKey | cmdKey))) return nil;
    Shortcut *shortcut = [self new];
    shortcut->_code = code;
    shortcut->_modifiers = modifiers;
    NSMutableArray *parts = [NSMutableArray array];
    NSMutableString *label = [NSMutableString string];
    if (modifiers & controlKey) { [parts addObject:@"ctrl"]; [label appendString:@"⌃"]; }
    if (modifiers & optionKey) { [parts addObject:@"opt"]; [label appendString:@"⌥"]; }
    if (modifiers & shiftKey) { [parts addObject:@"shift"]; [label appendString:@"⇧"]; }
    if (modifiers & cmdKey) { [parts addObject:@"cmd"]; [label appendString:@"⌘"]; }
    [parts addObject:key];
    shortcut->_name = [parts componentsJoinedByString:@"+"];
    NSDictionary *arrows = @{@"left": @"←", @"down": @"↓", @"right": @"→", @"up": @"↑"};
    shortcut->_label = [label stringByAppendingFormat:@" %@", arrows[key] ?: key.capitalizedString];
    return shortcut;
}
@end
