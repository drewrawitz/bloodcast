#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <objc/runtime.h>

@protocol TestConfig
- (instancetype)initWithFile:(NSURL *)file;
@end

@protocol TestLauncher
- (void)buildPanel;
- (void)showHistory;
@property id history, poll;
- (void)refresh;
@property(readonly) NSPanel *panel;
@property(readonly) NSTextField *search;
@property(readonly) NSTableView *table;
@property(readonly) NSArray *rows;
@property(readonly) NSTimer *clockRefresh;
@property NSArray *projects;
@property id settings, config;
@end

static void press(NSPanel *panel, NSString *text, unsigned short key) {
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:panel.windowNumber context:nil
        characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:key]];
}

static void type(id<TestLauncher> launcher, NSString *query) {
    launcher.search.stringValue = @"";
    [launcher refresh];
    [launcher.panel makeKeyAndOrderFront:nil];
    [launcher.panel makeFirstResponder:launcher.search];
    for (NSUInteger i = 0; i < query.length; i++)
        press(launcher.panel, [query substringWithRange:NSMakeRange(i, 1)], 0);
    NSCAssert([launcher.search.stringValue isEqual:query], @"Typed %@", query);
}
