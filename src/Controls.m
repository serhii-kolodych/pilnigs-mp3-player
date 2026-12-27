#import "Controls.h"

NSColor *PlayerBackground(void) {
    NSColor *paper = RGB(250,246,238);
    if (@available(macOS 10.15, *)) {
        return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
            NSString *match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
            return [match isEqual:NSAppearanceNameDarkAqua] ? NSColor.blackColor : paper;
        }];
    }
    if (@available(macOS 10.14, *)) {
        NSAppearance *appearance = NSAppearance.currentAppearance ?: NSApp.effectiveAppearance;
        NSString *match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]];
        if ([match isEqual:NSAppearanceNameDarkAqua]) return NSColor.blackColor;
    }
    return paper;
}

NSColor *RGB(int r, int g, int b) {
    return [NSColor colorWithCalibratedRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1];
}

NSTextField *MakeLabel(NSRect f, CGFloat size, BOOL bold, NSColor *color, NSTextAlignment align) {
    NSTextField *t = [[NSTextField alloc] initWithFrame:f];
    t.editable = NO;
    t.selectable = NO;
    t.bezeled = NO;
    t.bordered = NO;
    t.drawsBackground = NO;
    t.font = bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    t.textColor = color;
    t.alignment = align;
    t.stringValue = @"";
    return t;
}

NSString *FormatTime(NSTimeInterval t) {
    if (!(t >= 0)) t = 0;
    long s = (long)t;
    if (s >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, (s / 60) % 60, s % 60];
    return [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

// ---------------------------------------------------------------- button

@implementation BigButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return [@[@"togglePlay:",@"prev:",@"next:",@"volumeUp:",@"volumeDown:"] containsObject:NSStringFromSelector(self.action)] ||
           [super acceptsFirstMouse:event];
}

- (instancetype)initWithFrame:(NSRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    self.bordered = NO;
    self.title = @"";
    self.symbol = @"";
    self.label = @"";
    self.fillColor = NSColor.grayColor;
    self.symbolSize = 46;
    self.labelSize = 26;
    self.focusRingType = NSFocusRingTypeNone;
    self.refusesFirstResponder = YES;
    [self setButtonType:NSButtonTypeMomentaryChange];
    return self;
}

// The screen refreshes four times a second, so redraw only when something is different.
- (void)setFillColor:(NSColor *)c {
    if ([c isEqual:_fillColor]) return;
    _fillColor = c;
    self.needsDisplay = YES;
}
- (void)setSymbol:(NSString *)s {
    if ([s isEqualToString:_symbol]) return;
    _symbol = [s copy];
    self.needsDisplay = YES;
}
- (void)setLabel:(NSString *)s {
    if ([s isEqualToString:_label]) return;
    _label = [s copy];
    self.accessibilityLabel = s;
    self.needsDisplay = YES;
}
- (void)setSymbolSize:(CGFloat)v { _symbolSize = v; self.needsDisplay = YES; }
- (void)setLabelSize:(CGFloat)v { _labelSize = v; self.needsDisplay = YES; }

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]];
}

- (NSAttributedString *)text:(NSString *)s size:(CGFloat)size {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter;
    if (self.singleLine) ps.lineBreakMode = NSLineBreakByTruncatingTail;
    return [[NSAttributedString alloc] initWithString:s attributes:@{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:size],
        NSForegroundColorAttributeName: NSColor.whiteColor,
        NSParagraphStyleAttributeName: ps}];
}

- (void)drawRect:(NSRect)dirty {
    NSColor *c = self.fillColor;
    if (!self.isEnabled) c = NSColor.disabledControlTextColor;
    else if (self.isHighlighted) c = [c shadowWithLevel:0.35];
    NSSize size = self.bounds.size;
    CGFloat radius = MIN(24, size.height * 0.375);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 2, 2) xRadius:radius yRadius:radius];
    [c setFill];
    [p fill];
    [NSGraphicsContext saveGraphicsState];
    [p addClip]; // text that was made too big stays inside the button

    NSMutableAttributedString *t = [NSMutableAttributedString new];
    if (self.symbol.length) [t appendAttributedString:[self text:self.symbol size:self.symbolSize]];
    if (self.label.length) {
        if (t.length) [t appendAttributedString:[self text:@"\n" size:self.symbolSize]];
        [t appendAttributedString:[self text:self.label size:self.labelSize]];
    }
    CGFloat side = MIN(10, size.width * 0.05);
    CGFloat w = size.width - side * 2;
    NSRect br = [t boundingRectWithSize:NSMakeSize(w, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin];
    NSRect tr = NSMakeRect(side, floor((size.height - br.size.height) / 2), w, ceil(br.size.height));
    [t drawWithRect:tr options:NSStringDrawingUsesLineFragmentOrigin];
    [NSGraphicsContext restoreGraphicsState];
}

@end

// ---------------------------------------------------------------- volume bar

@implementation VolumeBar
- (BOOL)isFlipped { return YES; }
- (void)setLevel:(float)level {
    if (level == _level) return;
    _level = level;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    int n = 10;
    CGFloat gap = MIN(6, self.bounds.size.width / 30);
    CGFloat w = (self.bounds.size.width - gap * (n - 1)) / n;
    CGFloat H = self.bounds.size.height;
    CGFloat radius = MIN(4, w / 2);
    int filled = (int)lroundf(self.level * n);
    for (int i = 0; i < n; i++) {
        CGFloat h = H * (0.3 + 0.7 * (i + 1) / (CGFloat)n);
        NSRect r = NSMakeRect(i * (w + gap), H - h, w, h);
        [(i < filled ? RGB(110, 80, 190) : NSColor.quaternaryLabelColor) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
    }
}
@end

// ---------------------------------------------------------------- seek bar

@interface SeekBar ()
@property BOOL dragging;
@end

@implementation SeekBar

- (BOOL)isFlipped { return YES; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilitySliderRole; }
- (NSString *)accessibilityLabel { return @"Position in the song"; }
- (id)accessibilityValue { return @(self.position); }

- (void)setPosition:(double)p {
    if (self.dragging) return;
    [self show:p];
}
- (void)show:(double)p {
    p = p >= 0 ? MIN(p, 1) : 0; // also turns "not a number" into 0
    if (p == _position) return;
    _position = p;
    self.needsDisplay = YES;
}
- (void)setActive:(BOOL)active {
    if (active == _active) return;
    _active = active;
    if (!active) self.dragging = NO;
    self.needsDisplay = YES;
}

- (CGFloat)knobSize { return MAX(8, MIN(self.bounds.size.height - 2, self.bounds.size.width / 4)); }

- (void)drawRect:(NSRect)dirty {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, k = self.knobSize;
    CGFloat t = MAX(4, k * 0.35);
    CGFloat x = (W - k) * self.position;
    NSRect track = NSMakeRect(k / 2, (H - t) / 2, W - k, t);
    [NSColor.quaternaryLabelColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:t / 2 yRadius:t / 2] fill];
    if (!self.active) return;
    [RGB(45, 120, 210) setFill];
    if (x > 0) {
        track.size.width = x;
        CGFloat radius = MIN(t, x) / 2;
        [[NSBezierPath bezierPathWithRoundedRect:track xRadius:radius yRadius:radius] fill];
    }
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, (H - k) / 2, k, k)] fill];
}

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]];
}

- (void)follow:(NSEvent *)e {
    CGFloat k = self.knobSize, room = self.bounds.size.width - k;
    if (room <= 0) return;
    [self show:([self convertPoint:e.locationInWindow fromView:nil].x - k / 2) / room];
    [NSApp sendAction:self.action to:self.target from:self];
}
- (void)mouseDown:(NSEvent *)e {
    if (!self.active) return;
    self.dragging = YES;
    [self follow:e];
}
- (void)mouseDragged:(NSEvent *)e { if (self.dragging) [self follow:e]; }
- (void)mouseUp:(NSEvent *)e { self.dragging = NO; }

@end
