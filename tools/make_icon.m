// Draws the app icon (1024x1024 PNG). Usage: make_icon out.png
#import <Cocoa/Cocoa.h>

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2) return 1;
        NSInteger S = 1024;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:S pixelsHigh:S
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        NSRect r = NSMakeRect(100, 100, 824, 824);
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:185 yRadius:185];
        NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:1.0 green:0.62 blue:0.2 alpha:1]
                                                      endingColor:[NSColor colorWithCalibratedRed:0.9 green:0.3 blue:0.25 alpha:1]];
        [g drawInBezierPath:p angle:-90];
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
        ps.alignment = NSTextAlignmentCenter;
        NSDictionary *a = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:560],
                            NSForegroundColorAttributeName: NSColor.whiteColor,
                            NSParagraphStyleAttributeName: ps};
        NSString *note = @"♫︎";
        NSSize sz = [note sizeWithAttributes:a];
        [note drawInRect:NSMakeRect(100, (S - sz.height) / 2 - 10, 824, sz.height) withAttributes:a];
        [NSGraphicsContext restoreGraphicsState];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return [png writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES] ? 0 : 1;
    }
}
