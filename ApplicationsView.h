#import <AppKit/AppKit.h>
@class AppConfig;

@interface ApplicationsView : NSView
- (instancetype)initWithFrame:(NSRect)frame config:(AppConfig *)config;
- (void)reloadWithURLs:(NSArray<NSURL *> *)urls;
@end
