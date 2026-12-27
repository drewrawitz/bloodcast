#import "../Snippets.h"
#import <Carbon/Carbon.h>
#import "../ConfigListView.h"
#import "../AppConfig.h"

@interface TestConfig : AppConfig
@end
@implementation TestConfig
- (BOOL)snippetsEnabled { return YES; }
- (NSDictionary *)snippets { return @{@":sample": @"Example"}; }
@end

@interface TestListener : Snippets
@property BOOL listening;
@end
@implementation TestListener
- (BOOL)active { return self.listening; }
@end

static void testExpansionStatus(void) {
    TestListener *listener = [TestListener new];
    ConfigListView *view = [[ConfigListView alloc] initWithFrame:NSMakeRect(0, 0, 508, 416)
        config:[TestConfig new] snippetExpander:listener];
    NSTextField *status = [view valueForKey:@"status"];
    [view updateExpansionStatus:NO];
    NSCAssert([status.stringValue containsString:@"Accessibility"], @"missing access diagnosis");
    [view updateExpansionStatus:YES];
    NSCAssert([status.stringValue containsString:@"listener"], @"misdiagnosed listener failure");
    NSCAssert(status.intrinsicContentSize.width <= status.frame.size.width, @"listener message clipped");
    listener.listening = YES;
    [view updateExpansionStatus:YES];
    NSCAssert([status.stringValue containsString:@"trigger"], @"stale warning after recovering");
    [view updateExpansionStatus:NO];
    NSCAssert([status.stringValue containsString:@"paused"], @"revoked access must take priority");
}

// Deliver the same events as the session tap to a real editor without global input permissions.
static void type(SnippetMatcher *matcher, NSTextView *view, NSString *input) {
    void (^send)(CGEventRef) = ^(CGEventRef key) {
        if (CGEventGetType(key) == kCGEventKeyDown) [view keyDown:[NSEvent eventWithCGEvent:key]];
    };
    for (NSUInteger i = 0; i < input.length; i++) {
        UniChar c = [input characterAtIndex:i];
        CGEventRef key = CGEventCreateKeyboardEvent(NULL, kVK_ANSI_A, true);
        CGEventSetFlags(key, 0);
        CGEventKeyboardSetUnicodeString(key, 1, &c);
        if (![matcher expandKey:key send:send]) send(key);
        CFRelease(key);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testExpansionStatus();
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 500)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSTextView *view = [[NSTextView alloc] initWithFrame:window.contentView.bounds];
        view.automaticQuoteSubstitutionEnabled = NO;
        view.automaticSpellingCorrectionEnabled = NO;
        [window.contentView addSubview:view];
        [window makeFirstResponder:view];
        NSString *longText = [@"123456789012345🌱 This is a test. " stringByPaddingToLength:415
            withString:@"Long replacement. " startingAtIndex:0];
        SnippetMatcher *matcher = [[SnippetMatcher alloc] initWithEntries:@{@":long":longText, @":literal":@":long"}];
        type(matcher, view, @"x:long!:literal");
        NSCAssert(([view.string isEqual:[NSString stringWithFormat:@"x%@!:long", longText]]), @"replacement or surrounding text changed");
        view.string = @"";
        type(matcher, view, @":lo");
        [matcher reset];
        type(matcher, view, @"ng:date:LOng");
        NSCAssert([view.string isEqual:@":long:date:LOng"], @"expanded after reset or matched an unknown trigger");
    }
}
