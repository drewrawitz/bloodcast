#import "Toast.h"

// A single click-through panel. Each new message replaces the previous one.
void showToast(NSString *message) {
    static NSPanel *panel;
    static NSTextField *label;
    static NSTimer *dismiss;
    if (!panel) {
        panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 300, 42)
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        panel.level = NSStatusWindowLevel;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        panel.hidesOnDeactivate = NO;
        panel.ignoresMouseEvents = YES;
        panel.opaque = NO;
        panel.backgroundColor = NSColor.clearColor;
        panel.hasShadow = YES;
        NSView *body = panel.contentView;
        body.wantsLayer = YES;
        body.layer.cornerRadius = 21;
        body.layer.backgroundColor = [NSColor colorWithWhite:0.13 alpha:0.96].CGColor;
        body.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.16].CGColor;
        body.layer.borderWidth = 1;
        NSImageView *mark = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
        mark.frame = NSMakeRect(9, 7, 28, 28);
        [body addSubview:mark];
        label = [NSTextField labelWithString:@""];
        label.font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
        label.textColor = NSColor.whiteColor;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [body addSubview:label];
    }
    [dismiss invalidate];
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens)
        if (NSPointInRect(NSEvent.mouseLocation, candidate.frame)) screen = candidate;
    NSRect area = screen.visibleFrame;
    label.stringValue = message;
    CGFloat width = MIN(ceil(label.intrinsicContentSize.width) + 64, NSWidth(area) - 40);
    label.frame = NSMakeRect(42, 12, width - 59, 19);
    [panel setFrame:NSMakeRect(round(NSMidX(area) - width / 2), NSMinY(area) + 54, width, 42) display:YES];
    panel.alphaValue = 1;
    [panel orderFrontRegardless];
    dismiss = [NSTimer scheduledTimerWithTimeInterval:1.6 repeats:NO block:^(NSTimer *timer) {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.18;
            panel.animator.alphaValue = 0;
        } completionHandler:^{
            if (dismiss == timer) [panel orderOut:nil];
        }];
    }];
}
