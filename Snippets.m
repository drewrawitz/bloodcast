#import "Snippets.h"
#import <Carbon/Carbon.h>

@implementation SnippetMatcher {
    NSString *_prefix;
    NSDictionary *_entries;
}

- (instancetype)initWithEntries:(NSDictionary *)entries {
    if ((self = [super init])) _entries = entries.copy;
    return self;
}

- (void)reset { _prefix = nil; }

- (NSString *)consume:(unichar)character {
    if (character == ':') {
        _prefix = @":";
        return nil;
    }
    if (!_prefix) return nil;
    NSString *candidate = [_prefix stringByAppendingFormat:@"%C", character];
    _prefix = nil;
    NSString *replacement = _entries[candidate];
    if (!replacement) {
        for (NSString *key in _entries) {
            if ([key hasPrefix:candidate]) {
                _prefix = candidate;
                break;
            }
        }
    }
    return replacement;
}

// Post downstream of our tap, before the next physical keystroke.
static void sendKey(void (^send)(CGEventRef), CGKeyCode code, const UniChar *text, NSUInteger length) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef key = CGEventCreateKeyboardEvent(NULL, code, down);
        CGEventSetFlags(key, 0);
        CGEventKeyboardSetUnicodeString(key, length, text);
        send(key);
        CFRelease(key);
    }
}

- (BOOL)expandKey:(CGEventRef)event send:(void (^)(CGEventRef))send {
    if (CGEventGetFlags(event) & (kCGEventFlagMaskCommand | kCGEventFlagMaskControl | kCGEventFlagMaskAlternate) ||
        CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat)) {
        [self reset];
        return NO;
    }
    UniChar chars[16];
    UniCharCount count;
    CGEventKeyboardGetUnicodeString(event, 16, &count, chars);
    if (count != 1 || chars[0] < ' ') {
        [self reset];
        return NO;
    }
    NSUInteger typed = _prefix.length;
    NSString *replacement = [self consume:chars[0]];
    if (!replacement) return NO;
    // Suppress the last trigger key. Only its prefix reached the application.
    UniChar backspace = NSDeleteCharacter;
    for (NSUInteger i = 0; i < typed; i++) sendKey(send, kVK_Delete, &backspace, 1);
    for (NSUInteger i = 0; i < replacement.length;) {
        NSUInteger n = MIN(16, replacement.length - i);
        [replacement getCharacters:chars range:NSMakeRange(i, n)];
        if (CFStringIsSurrogateHighCharacter(chars[n - 1])) n--;
        sendKey(send, 0, chars, n);
        i += n;
    }
    return YES;
}

@end

@implementation Snippets {
    SnippetMatcher *_matcher;
    CFMachPortRef _tap;
}

static CGEventRef handleKey(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    Snippets *self = (__bridge Snippets *)context;
    if (type != kCGEventKeyDown || NSApp.active || NSApp.keyWindow || IsSecureEventInputEnabled()) {
        [self->_matcher reset];
        if (type == kCGEventTapDisabledByTimeout) CGEventTapEnable(self->_tap, true);
        return event;
    }
    BOOL expanded = [self->_matcher expandKey:event send:^(CGEventRef key) {
        CGEventTapPostEvent(proxy, key);
    }];
    return expanded ? NULL : event;
}

- (BOOL)active { return _tap && CGEventTapIsEnabled(_tap); }

- (void)stop {
    if (!_tap) return;
    CFMachPortInvalidate(_tap);
    CFRelease(_tap);
    _tap = NULL;
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
}

- (void)dealloc { [self stop]; }

- (void)setEntries:(NSDictionary *)entries {
    _entries = entries.copy;
    _matcher = [[SnippetMatcher alloc] initWithEntries:_entries];
    if (!entries.count || !AXIsProcessTrusted()) { [self stop]; return; }
    if (_tap && !CFMachPortIsValid(_tap)) [self stop];
    if (_tap) { CGEventTapEnable(_tap, true); return; }
    CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventLeftMouseDown)
        | CGEventMaskBit(kCGEventRightMouseDown) | CGEventMaskBit(kCGEventOtherMouseDown);
    _tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                            mask, handleKey, (__bridge void *)self);
    if (!_tap) return;
    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, _tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CFRelease(source);
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(appChanged:)
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
}

- (void)appChanged:(NSNotification *)notification { [_matcher reset]; }
@end
