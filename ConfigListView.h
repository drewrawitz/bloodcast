#import <AppKit/AppKit.h>
@class AppConfig, Snippets;

@interface ConfigListView : NSView
- (instancetype)initWithFrame:(NSRect)frame config:(AppConfig *)config snippetExpander:(Snippets *)expander;
- (instancetype)initWithFrame:(NSRect)frame quicklinks:(AppConfig *)config;
- (void)reload;
- (void)updateExpansionStatus:(BOOL)trusted;
- (void)editSnippet:(NSString *)trigger;
@end
