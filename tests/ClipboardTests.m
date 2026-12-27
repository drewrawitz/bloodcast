#import "../Clipboard.h"

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(10, 49, 640, 322);
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        ClipboardHistory *history = [ClipboardHistory new];
        @try {
            NSData *png = [NSData dataWithContentsOfFile:@"resources/Bloodcast.png"];
            NSImage *image = [[NSImage alloc] initWithData:png];
            NSCAssert([board writeObjects:@[image]], @"AppKit image fixture");
            NSCAssert([history captureFrom:board], @"AppKit image capture");
            Clip *first = history.items.firstObject;
            NSCAssert(first.thumbnail && [first matches:@"image"], @"thumbnail and search");
            NSCAssert([first writeTo:board] && [NSImage canInitWithPasteboard:board], @"pasteable image");

            [board clearContents];
            [board setData:png forType:NSPasteboardTypePNG];
            [board setString:@"image URL" forType:NSPasteboardTypeString];
            NSCAssert([history captureFrom:board], @"mixed pasteboard");
            Clip *second = history.items.firstObject;
            NSImageView *preview = (NSImageView *)[second previewInFrame:frame];
            NSCAssert([preview isKindOfClass:NSImageView.class] && NSEqualRects(preview.frame, frame) &&
                      preview.image.size.width > second.thumbnail.size.width, @"preview decodes the original");
            NSCAssert(second.thumbnail && [second writeTo:board], @"prefer image over URL");
            NSCAssert([[board dataForType:NSPasteboardTypePNG] isEqual:png], @"full PNG round trip");
            NSUInteger count = history.items.count;
            NSCAssert([history captureFrom:board] && history.items.count == count, @"deduplicate images");
            NSCAssert(![history removeClip:second] && history.items.count == count, @"stale reference cannot delete a fresh copy");
            [board setData:NSData.data forType:@"org.nspasteboard.ConcealedType"];
            NSCAssert(![history captureFrom:board], @"ignore concealed images");

            [board clearContents];
            NSString *original = @"Résumé\nNotes";
            [board setString:original forType:NSPasteboardTypeString];
            NSCAssert([history captureFrom:board], @"text capture");
            Clip *text = history.items.firstObject;
            NSCAssert(!text.thumbnail && [text matches:@"resume"], @"text filtering");
            NSCAssert([text.title isEqual:@"Résumé Notes"], @"one-line title");
            NSCAssert([text writeTo:board] && [[board stringForType:NSPasteboardTypeString] isEqual:original],
                      @"preserve original line breaks");
            Clip *oldImage = history.items[1];
            NSCAssert([history removeClip:oldImage] && ![history removeClip:oldImage] &&
                      history.items.firstObject == text && history.items.count == count, @"delete only the selected clip");
            NSCAssert([[board stringForType:NSPasteboardTypeString] isEqual:original], @"delete leaves pasteboard alone");
            NSString *longText = [original stringByPaddingToLength:65536 withString:@"\nLine of text" startingAtIndex:0];
            [board clearContents];
            [board setString:longText forType:NSPasteboardTypeString];
            NSCAssert([history captureFrom:board], @"long text capture");
            NSScrollView *scroll = (NSScrollView *)[history.items.firstObject previewInFrame:frame];
            NSCAssert([scroll isKindOfClass:NSScrollView.class] && scroll.hasVerticalScroller &&
                      NSEqualRects(scroll.frame, frame), @"scrollable preview");
            NSTextView *body = scroll.documentView;
            NSCAssert([body.string isEqual:longText] && !body.editable && !body.selectable, @"full text without focus");
            for (NSUInteger i = 0; i < 101; i++) {
                [board clearContents];
                [board setString:@(i).stringValue forType:NSPasteboardTypeString];
                NSCAssert([history captureFrom:board], @"insert");
            }
            NSCAssert(history.items.count == 100 && [history.items.lastObject.title isEqual:@"1"], @"history limit");
            [history clear];
            NSCAssert(!history.items.count, @"clear");
        } @finally {
            [board releaseGlobally];
        }
    }
}
