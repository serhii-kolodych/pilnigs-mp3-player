#import "WaveformView.h"
#import "Controls.h"
#import <math.h>

typedef NS_ENUM(NSInteger, WFDragMode) {
    WFDragNone = 0,
    WFDragSeek,
    WFDragStartHandle,
    WFDragEndHandle,
    WFDragSelectRegion,
};

@interface WaveformView ()
@property WFDragMode dragMode;
@property double dragAnchorTime;
@end

@implementation WaveformView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (!self) return nil;
    _zoomLevel = 1.0;
    _scrollFraction = 0.0;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setWaveform:(WaveformData *)waveform {
    _waveform = waveform;
    if (!waveform) self.dragMode = WFDragNone;
    [self setNeedsDisplay:YES];
}

- (void)setPlayheadTime:(double)playheadTime {
    _playheadTime = playheadTime;
    if (self.zoomLevel > 1 && self.waveform.duration > 0 && !self.scrubbing) {
        double span = self.waveform.duration / self.zoomLevel;
        double start = self.scrollFraction * (self.waveform.duration-span);
        if (playheadTime < start || playheadTime > start+span)
            self.scrollFraction = (playheadTime-span*.25)/(self.waveform.duration-span);
    }
    [self setNeedsDisplay:YES];
}

- (void)setSelectionStart:(double)selectionStart {
    _selectionStart = selectionStart;
    [self setNeedsDisplay:YES];
}

- (void)setSelectionEnd:(double)selectionEnd {
    _selectionEnd = selectionEnd;
    [self setNeedsDisplay:YES];
}

- (void)setFadeInSeconds:(double)fadeInSeconds {
    _fadeInSeconds = fadeInSeconds;
    [self setNeedsDisplay:YES];
}

- (void)setFadeOutSeconds:(double)fadeOutSeconds {
    _fadeOutSeconds = fadeOutSeconds;
    [self setNeedsDisplay:YES];
}

- (void)setMarkers:(NSArray<NSNumber *> *)markers {
    _markers = [markers copy];
    [self setNeedsDisplay:YES];
}

- (void)setZoomLevel:(double)zoomLevel {
    _zoomLevel = MAX(1.0, MIN(32.0, zoomLevel));
    if (_zoomLevel <= 1.01) _scrollFraction = 0.0;
    [self setPlayheadTime:_playheadTime];
    [self setNeedsDisplay:YES];
}

- (void)setScrollFraction:(double)scrollFraction {
    _scrollFraction = MAX(0.0, MIN(1.0, scrollFraction));
    [self setNeedsDisplay:YES];
}

- (void)visibleTimeStart:(double *)outStart end:(double *)outEnd {
    double dur = self.waveform.duration;
    if (dur <= 0) {
        if (outStart) *outStart = 0;
        if (outEnd) *outEnd = 1;
        return;
    }
    double span = dur / MAX(1.0, self.zoomLevel);
    double maxStart = MAX(0.0, dur - span);
    double t0 = self.scrollFraction * maxStart;
    if (outStart) *outStart = t0;
    if (outEnd) *outEnd = MIN(dur, t0 + span);
}

- (CGFloat)xForTime:(double)t {
    double t0 = 0, t1 = 1;
    [self visibleTimeStart:&t0 end:&t1];
    double span = MAX(0.001, t1 - t0);
    return (CGFloat)((t - t0) / span) * self.bounds.size.width;
}

- (double)timeForX:(CGFloat)x {
    double t0 = 0, t1 = 1;
    [self visibleTimeStart:&t0 end:&t1];
    double frac = MAX(0.0, MIN(1.0, (double)x / MAX(1.0, (double)self.bounds.size.width)));
    return t0 + frac * (t1 - t0);
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    CGFloat rulerH = 22.0;
    NSRect waveRect = NSMakeRect(0, rulerH, b.size.width, MAX(1.0, b.size.height - rulerH));

    // Timeline
    [PlayerBackground() setFill];
    NSRectFill(b);

    // Ruler background
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(NSMakeRect(0, 0, b.size.width, rulerH));

    [NSColor.gridColor setStroke];
    NSBezierPath *sep = [NSBezierPath bezierPath];
    [sep moveToPoint:NSMakePoint(0, rulerH)];
    [sep lineToPoint:NSMakePoint(b.size.width, rulerH)];
    [sep stroke];

    if (!self.waveform || self.waveform.binCount == 0 || self.waveform.duration <= 0) {
        NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13],
                                NSForegroundColorAttributeName: NSColor.secondaryLabelColor};
        NSString *msg = @"Load or play a song to view its waveform";
        NSSize sz = [msg sizeWithAttributes:attrs];
        [msg drawAtPoint:NSMakePoint((b.size.width - sz.width) * 0.5, rulerH + (waveRect.size.height - sz.height) * 0.5)
          withAttributes:attrs];
        return;
    }

    double t0 = 0, t1 = self.waveform.duration;
    [self visibleTimeStart:&t0 end:&t1];
    double span = MAX(0.001, t1 - t0);

    // Time ticks on ruler
    double rawStep = span / 8.0;
    double niceSteps[] = {0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300};
    double step = 60.0;
    for (size_t i = 0; i < sizeof(niceSteps)/sizeof(niceSteps[0]); i++) {
        if (niceSteps[i] >= rawStep) { step = niceSteps[i]; break; }
    }
    NSDictionary *tickAttrs = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular],
                                NSForegroundColorAttributeName: NSColor.secondaryLabelColor};
    double firstTick = ceil(t0 / step) * step;
    for (double t = firstTick; t <= t1 + 0.001; t += step) {
        CGFloat x = [self xForTime:t];
        [NSColor.gridColor setStroke];
        NSBezierPath *g = [NSBezierPath bezierPath];
        [g moveToPoint:NSMakePoint(x, rulerH)];
        [g lineToPoint:NSMakePoint(x, b.size.height)];
        [g stroke];

        NSString *lbl = FormatTime(t);
        CGFloat labelWidth = [lbl sizeWithAttributes:tickAttrs].width;
        if (x + 5 + labelWidth <= NSWidth(b))
            [lbl drawAtPoint:NSMakePoint(x + 3, 4) withAttributes:tickAttrs];
    }

    // Center zero line
    CGFloat midY = waveRect.origin.y + waveRect.size.height * 0.5;
    [NSColor.gridColor setStroke];
    NSBezierPath *centerLine = [NSBezierPath bezierPath];
    [centerLine moveToPoint:NSMakePoint(0, midY)];
    [centerLine lineToPoint:NSMakePoint(b.size.width, midY)];
    [centerLine stroke];

    // Selection highlight
    CGFloat selX0 = [self xForTime:self.selectionStart];
    CGFloat selX1 = [self xForTime:self.selectionEnd];
    CGFloat clampedX0 = MAX(0, MIN(b.size.width, selX0));
    CGFloat clampedX1 = MAX(0, MIN(b.size.width, selX1));
    if (clampedX1 > clampedX0) {
        [[NSColor colorWithCalibratedRed:0.18 green:0.49 blue:0.86 alpha:0.14] setFill];
        NSRectFillUsingOperation(NSMakeRect(clampedX0, waveRect.origin.y, clampedX1 - clampedX0, waveRect.size.height),
                                 NSCompositingOperationSourceOver);
    }
    // Subtle dim outside selection
    if (clampedX0 > 0) {
        [[NSColor colorWithCalibratedWhite:0.0 alpha:0.06] setFill];
        NSRectFillUsingOperation(NSMakeRect(0, waveRect.origin.y, clampedX0, waveRect.size.height),
                                 NSCompositingOperationSourceOver);
    }
    if (clampedX1 < b.size.width) {
        [[NSColor colorWithCalibratedWhite:0.0 alpha:0.06] setFill];
        NSRectFillUsingOperation(NSMakeRect(clampedX1, waveRect.origin.y, b.size.width - clampedX1, waveRect.size.height),
                                 NSCompositingOperationSourceOver);
    }

    // Waveform bars
    const float *peaks = (const float *)self.waveform.peaks.bytes;
    NSUInteger nBins = self.waveform.binCount;
    double dur = self.waveform.duration;
    CGFloat halfH = waveRect.size.height * 0.44;

    NSColor *selColor = NSColor.systemBlueColor;
    NSColor *outColor = RGB(148, 152, 160);

    NSInteger pxCount = (NSInteger)ceil(b.size.width);
    for (NSInteger px = 0; px < pxCount; px++) {
        double pt0 = [self timeForX:(CGFloat)px];
        double pt1 = [self timeForX:(CGFloat)(px + 1)];
        NSUInteger b0 = (NSUInteger)MAX(0, MIN((NSInteger)nBins - 1, (NSInteger)floor((pt0 / dur) * nBins)));
        NSUInteger b1 = (NSUInteger)MAX((NSInteger)b0, MIN((NSInteger)nBins - 1, (NSInteger)ceil((pt1 / dur) * nBins)));

        float pMin = 0.0f, pMax = 0.0f;
        for (NSUInteger k = b0; k <= b1; k++) {
            float mn = peaks[k * 2];
            float mx = peaks[k * 2 + 1];
            if (mn < pMin) pMin = mn;
            if (mx > pMax) pMax = mx;
        }
        CGFloat yTop = midY - (CGFloat)pMax * halfH;
        CGFloat yBot = midY - (CGFloat)pMin * halfH;
        if (yBot - yTop < 1.5) { yTop = midY - 0.75; yBot = midY + 0.75; }

        BOOL inSel = (pt0 >= self.selectionStart - 0.001 && pt0 <= self.selectionEnd + 0.001);
        [(inSel ? selColor : outColor) setFill];
        NSRectFill(NSMakeRect((CGFloat)px, yTop, 1.0, yBot - yTop));
    }

    // Fade-in & fade-out curve overlays
    if (self.fadeInSeconds > 0.05) {
        CGFloat fx0 = [self xForTime:0.0];
        CGFloat fx1 = [self xForTime:MIN(dur, self.fadeInSeconds)];
        NSBezierPath *fp = [NSBezierPath bezierPath];
        [fp moveToPoint:NSMakePoint(fx0, waveRect.origin.y + waveRect.size.height)];
        [fp lineToPoint:NSMakePoint(fx1, waveRect.origin.y)];
        [fp setLineWidth:2.0];
        [RGB(46, 154, 92) setStroke];
        [fp stroke];
    }
    if (self.fadeOutSeconds > 0.05) {
        CGFloat fx0 = [self xForTime:MAX(0.0, dur - self.fadeOutSeconds)];
        CGFloat fx1 = [self xForTime:dur];
        NSBezierPath *fp = [NSBezierPath bezierPath];
        [fp moveToPoint:NSMakePoint(fx0, waveRect.origin.y)];
        [fp lineToPoint:NSMakePoint(fx1, waveRect.origin.y + waveRect.size.height)];
        [fp setLineWidth:2.0];
        [RGB(46, 154, 92) setStroke];
        [fp stroke];
    }

    // Split markers (orange vertical lines + top triangle)
    for (NSNumber *m in self.markers) {
        CGFloat mx = [self xForTime:m.doubleValue];
        if (mx < -2 || mx > b.size.width + 2) continue;
        [RGB(224, 128, 24) setStroke];
        NSBezierPath *mp = [NSBezierPath bezierPath];
        [mp moveToPoint:NSMakePoint(mx, rulerH)];
        [mp lineToPoint:NSMakePoint(mx, b.size.height)];
        [mp setLineWidth:1.5];
        [mp stroke];

        NSBezierPath *flag = [NSBezierPath bezierPath];
        [flag moveToPoint:NSMakePoint(mx - 5, rulerH)];
        [flag lineToPoint:NSMakePoint(mx + 5, rulerH)];
        [flag lineToPoint:NSMakePoint(mx, rulerH + 7)];
        [flag closePath];
        [RGB(224, 128, 24) setFill];
        [flag fill];
    }

    // Selection start/end handle bars
    NSColor *handleColor = RGB(24, 96, 184);
    for (int h = 0; h < 2; h++) {
        CGFloat hx = (h == 0) ? selX0 : selX1;
        if (hx < -8 || hx > b.size.width + 8) continue;
        [handleColor setStroke];
        NSBezierPath *hp = [NSBezierPath bezierPath];
        [hp moveToPoint:NSMakePoint(hx, rulerH)];
        [hp lineToPoint:NSMakePoint(hx, b.size.height)];
        [hp setLineWidth:2.0];
        [hp stroke];

        CGFloat knobX = MAX(6,MIN(hx,b.size.width-6));
        NSRect knob = NSMakeRect(knobX - 6, rulerH, 12, 14);
        [handleColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:knob xRadius:2 yRadius:2] fill];
        NSString *tag = (h == 0) ? @"0" : @"1";
        NSDictionary *ka = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:9],
                             NSForegroundColorAttributeName: NSColor.whiteColor};
        NSSize ks = [tag sizeWithAttributes:ka];
        [tag drawAtPoint:NSMakePoint(knobX - ks.width * 0.5, rulerH + 1) withAttributes:ka];
    }

    // Playhead (red)
    CGFloat px = [self xForTime:self.playheadTime];
    if (px >= -2 && px <= b.size.width + 2) {
        [NSColor.systemRedColor setStroke];
        [NSColor.systemRedColor setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(px-6,5,12,12)] fill];
        NSBezierPath *pp = [NSBezierPath bezierPath];
        [pp moveToPoint:NSMakePoint(px, 0)];
        [pp lineToPoint:NSMakePoint(px, b.size.height)];
        [pp setLineWidth:2.0];
        [pp stroke];
    }

    // Border
    [NSColor.gridColor setStroke];
    [NSBezierPath strokeRect:NSInsetRect(b, 0.5, 0.5)];
}

- (void)mouseDown:(NSEvent *)event {
    if (!self.waveform || self.waveform.duration <= 0) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat sx0 = [self xForTime:self.selectionStart];
    CGFloat sx1 = [self xForTime:self.selectionEnd];

    if (event.clickCount == 2) {
        self.selectionStart = 0.0;
        self.selectionEnd = self.waveform.duration;
        if ([self.delegate respondsToSelector:@selector(waveformView:didChangeSelectionStart:end:)]) {
            [self.delegate waveformView:self didChangeSelectionStart:self.selectionStart end:self.selectionEnd];
        }
        return;
    }

    [self.window makeFirstResponder:self];
    BOOL onHead = fabs(p.x - [self xForTime:self.playheadTime]) <= 8 && (p.y < 22 || p.y > 38);
    if (event.modifierFlags & NSEventModifierFlagShift) {
        self.dragMode = WFDragSelectRegion;
        self.dragAnchorTime = [self timeForX:p.x];
    } else if (!onHead && p.y >= 22 && fabs(p.x-sx0) <= 11) {
        self.dragMode = WFDragStartHandle;
    } else if (!onHead && p.y >= 22 && fabs(p.x-sx1) <= 11) {
        self.dragMode = WFDragEndHandle;
    } else {
        self.dragMode = WFDragSeek;
        self.playheadTime = [self timeForX:p.x];
    }
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)scrubbing { return self.dragMode == WFDragSeek; }

- (void)mouseDragged:(NSEvent *)event {
    if (!self.waveform || self.waveform.duration <= 0) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    double t = MAX(0.0, MIN(self.waveform.duration, [self timeForX:p.x]));

    if (self.dragMode == WFDragStartHandle) {
        self.selectionStart = MIN(t, MAX(0.0, self.selectionEnd - 0.05));
        if ([self.delegate respondsToSelector:@selector(waveformView:didChangeSelectionStart:end:)]) {
            [self.delegate waveformView:self didChangeSelectionStart:self.selectionStart end:self.selectionEnd];
        }
    } else if (self.dragMode == WFDragEndHandle) {
        self.selectionEnd = MAX(t, MIN(self.waveform.duration, self.selectionStart + 0.05));
        if ([self.delegate respondsToSelector:@selector(waveformView:didChangeSelectionStart:end:)]) {
            [self.delegate waveformView:self didChangeSelectionStart:self.selectionStart end:self.selectionEnd];
        }
    } else if (self.dragMode == WFDragSelectRegion) {
        self.dragMode = WFDragSelectRegion;
        self.selectionStart = MIN(self.dragAnchorTime, t);
        self.selectionEnd = MAX(self.dragAnchorTime, t);
        if ([self.delegate respondsToSelector:@selector(waveformView:didChangeSelectionStart:end:)]) {
            [self.delegate waveformView:self didChangeSelectionStart:self.selectionStart end:self.selectionEnd];
        }
    } else if (self.dragMode == WFDragSeek) {
        self.playheadTime = t;
    }
}

- (void)mouseUp:(NSEvent *)event {
    BOOL seek = self.scrubbing;
    if (seek) [self mouseDragged:event];
    self.dragMode = WFDragNone;
    if (seek && [self.delegate respondsToSelector:@selector(waveformView:didSeekToTime:)])
        [self.delegate waveformView:self didSeekToTime:self.playheadTime];
}

- (void)scrollWheel:(NSEvent *)event {
    if (self.zoomLevel > 1.01 && (event.scrollingDeltaX || (event.modifierFlags & NSEventModifierFlagShift))) {
        double delta = (event.scrollingDeltaX != 0) ? -event.scrollingDeltaX : -event.scrollingDeltaY;
        self.scrollFraction = self.scrollFraction + delta * 0.002 / self.zoomLevel;
    } else [super scrollWheel:event];
}

@end
