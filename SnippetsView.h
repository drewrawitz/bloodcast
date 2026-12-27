#import <AppKit/AppKit.h>
@class AppConfig, Snippets;

@interface SnippetsView : NSView
- (instancetype)initWithFrame:(NSRect)frame config:(AppConfig *)config expander:(Snippets *)expander;
- (void)reload;
- (void)editSnippet:(NSString *)trigger;
@end
