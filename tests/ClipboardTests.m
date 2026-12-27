#import "../Clipboard.h"

int main(void) {
    @autoreleasepool {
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
            NSCAssert(second.thumbnail && [second writeTo:board], @"prefer image over URL");
            NSCAssert([[board dataForType:NSPasteboardTypePNG] isEqual:png], @"full PNG round trip");
            NSUInteger count = history.items.count;
            NSCAssert([history captureFrom:board] && history.items.count == count, @"deduplicate images");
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
