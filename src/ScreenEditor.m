#import "ScreenEditor.h"
#import "EditorCanvas.h"

static const CGFloat kTop = 56, kSide = 264, kInspector = 250, kMargin = 24;

// ---------------------------------------------------------------- tile

typedef NS_ENUM(NSInteger, TileState) {
    TileNotOnPage, // white
    TileOnPage,    // light blue
    TileSelected,  // blue: selected on the page
};

// One function in the list on the right. Drag it onto the page, or double-click it.
// One click selects it on the page, if it is there.
@interface PaletteTile : NSView <NSDraggingSource>
@property (strong) ControlSpec *spec;
@property (weak) EditorCanvas *canvas;
@property BOOL dragStarted;
@property (nonatomic) TileState state;
@end

@implementation PaletteTile

- (void)setState:(TileState)state {
    if (state == _state) return;
    _state = state;
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirty {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:8 yRadius:8];
    BOOL selected = self.state == TileSelected;
    [(selected ? RGB(0, 122, 255) : self.state == TileOnPage ? [NSColor.systemBlueColor colorWithAlphaComponent:0.18] : NSColor.controlBackgroundColor) setFill];
    [p fill];
    [(self.state == TileNotOnPage ? NSColor.gridColor : RGB(0, 122, 255)) setStroke];
    [p stroke];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat w = self.bounds.size.width - 8;
    [self.spec.icon drawInRect:NSMakeRect(4, 21, w, 22) withAttributes:@{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:15],
        NSForegroundColorAttributeName: selected ? NSColor.whiteColor : NSColor.labelColor,
        NSParagraphStyleAttributeName: ps}];
    [self.spec.name drawInRect:NSMakeRect(4, 5, w, 16) withAttributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:12],
        NSForegroundColorAttributeName: selected ? NSColor.whiteColor : NSColor.labelColor,
        NSParagraphStyleAttributeName: ps}];
}

- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:[NSCursor openHandCursor]]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }

- (void)mouseDown:(NSEvent *)e {
    self.dragStarted = NO;
    if (e.clickCount == 2) {
        [self.window makeFirstResponder:self.canvas];
        [self.canvas addControl:self.spec];
    }
}

- (void)mouseUp:(NSEvent *)e {
    if (self.dragStarted || e.clickCount != 1) return;
    [self.window makeFirstResponder:self.canvas]; // so that arrows and Delete work on it right away
    [self.canvas selectControl:self.spec];
}

- (void)mouseDragged:(NSEvent *)e {
    if (self.dragStarted) return;
    self.dragStarted = YES;
    NSPasteboardItem *data = [NSPasteboardItem new];
    [data setString:self.spec.identifier forType:ControlPasteboardType];
    NSImage *picture = [self picture];
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    NSSize s = picture.size;
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:data];
    [item setDraggingFrame:NSMakeRect(p.x - s.width / 2, p.y - s.height / 2, s.width, s.height) contents:picture];
    [self beginDraggingSessionWithItems:@[item] event:e source:self];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationCopy : NSDragOperationNone;
}

// The function as it will look on the page.
- (NSImage *)picture {
    NSRect r = {NSZeroPoint, self.spec.defaultSize};
    r.size.width = MIN(r.size.width, self.canvas.screen.pageSize.width);
    r.size.height = MIN(r.size.height, self.canvas.screen.pageSize.height);
    NSView *v = [ControlCatalog viewFor:self.spec frame:r textSize:0 target:nil];
    v.appearance = self.effectiveAppearance;
    [ControlCatalog update:v spec:self.spec state:[PlayerState sample]];
    NSImage *image = [[NSImage alloc] initWithSize:r.size];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    if (rep) {
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        [image addRepresentation:rep];
    }
    return image;
}

@end

// ---------------------------------------------------------------- desk

// The grey area around the page. A click on it selects nothing.
@interface DeskView : FlippedView
@property (weak) EditorCanvas *canvas;
@end
@implementation DeskView
- (void)drawRect:(NSRect)dirty {
    [NSColor.gridColor setFill];
    NSRectFill(self.bounds);
}
- (void)mouseDown:(NSEvent *)e {
    [self.window makeFirstResponder:self.canvas];
    [self.canvas clearSelection];
}
@end

// ---------------------------------------------------------------- editor

@interface ScreenEditor () <EditorCanvasDelegate>
@property (strong) ScreenLayout *original;
@property NSSize maxPage;
@property (strong) EditorCanvas *canvas;
@property (strong) DeskView *desk;
@property (strong) NSScrollView *deskScroll, *tileScroll;
@property (copy) NSArray<PaletteTile *> *tiles;
@property (strong) FlippedView *topBar, *side, *inspector;
@property (strong) NSButton *cancelButton, *saveButton, *autoText, *frontButton, *removeButton;
@property (strong) NSTextField *selectionLabel, *xField, *yField, *wField, *hField, *textField, *pageW, *pageH;
@end

@implementation ScreenEditor

+ (NSSize)sizeForPage:(NSSize)page {
    return NSMakeSize(page.width + kMargin * 2 + kSide, page.height + kMargin * 2 + kTop);
}
+ (NSSize)minSize { return NSMakeSize(900, 520); }

- (instancetype)initWithFrame:(NSRect)frame screen:(ScreenLayout *)screen maxPage:(NSSize)maxPage {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.original = [screen copy];
    self.maxPage = maxPage;
    self.canvas = [[EditorCanvas alloc] initWithScreen:screen];

    self.desk = [[DeskView alloc] initWithFrame:NSZeroRect];
    self.desk.canvas = self.canvas;
    [self.desk addSubview:self.canvas];
    self.deskScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    self.deskScroll.hasVerticalScroller = self.deskScroll.hasHorizontalScroller = YES;
    self.deskScroll.autohidesScrollers = YES;
    self.deskScroll.documentView = self.desk;
    [self addSubview:self.deskScroll];

    [self buildTopBar];
    [self buildSide];
    self.canvas.delegate = self;
    [self layoutParts];
    [self canvasDidChange:self.canvas];
    return self;
}

- (NSButton *)button:(NSString *)title action:(SEL)action frame:(NSRect)f in:(NSView *)parent {
    NSButton *b = [[NSButton alloc] initWithFrame:f];
    b.bezelStyle = NSBezelStyleRounded;
    b.title = title;
    b.font = [NSFont systemFontOfSize:13];
    b.target = self;
    b.action = action;
    b.refusesFirstResponder = YES; // the arrow keys stay with the page
    [parent addSubview:b];
    return b;
}

- (NSButton *)checkbox:(NSString *)title action:(SEL)action frame:(NSRect)f in:(NSView *)parent {
    NSButton *b = [self button:title action:action frame:f in:parent];
    [b setButtonType:NSButtonTypeSwitch];
    return b;
}

- (void)buildTopBar {
    self.topBar = [[FlippedView alloc] initWithFrame:NSZeroRect];
    [self addSubview:self.topBar];
    [self button:@"Blank page" action:@selector(blankPage:) frame:NSMakeRect(16, 13, 110, 30) in:self.topBar];
    [self button:@"Original screen" action:@selector(originalScreen:) frame:NSMakeRect(130, 13, 130, 30) in:self.topBar];
    [self button:@"Undo" action:@selector(undoChange:) frame:NSMakeRect(276, 13, 80, 30) in:self.topBar];
    [self button:@"Redo" action:@selector(redoChange:) frame:NSMakeRect(360, 13, 80, 30) in:self.topBar];
    NSButton *snap = [self checkbox:@"Snap to grid" action:@selector(snapChanged:) frame:NSMakeRect(460, 13, 130, 30) in:self.topBar];
    snap.state = NSControlStateValueOn;
    self.cancelButton = [self button:@"Cancel" action:@selector(cancel:) frame:NSZeroRect in:self.topBar];
    self.saveButton = [self button:@"Save" action:@selector(save:) frame:NSZeroRect in:self.topBar];
    self.saveButton.font = [NSFont boldSystemFontOfSize:13];
    self.saveButton.keyEquivalent = @"s";
    self.saveButton.keyEquivalentModifierMask = NSEventModifierFlagCommand;
}

- (void)buildSide {
    self.side = [[FlippedView alloc] initWithFrame:NSZeroRect];
    [self addSubview:self.side];
    NSColor *dark = NSColor.labelColor, *grey = NSColor.secondaryLabelColor;

    NSTextField *hint = MakeLabel(NSMakeRect(12, 8, kSide - 24, 18), 13, YES, dark, NSTextAlignmentLeft);
    hint.stringValue = @"Drag to add. Blue = on the page";
    [self.side addSubview:hint];

    NSArray<ControlSpec *> *all = [ControlCatalog all];
    CGFloat w = (kSide - 32) / 2, h = 46, gap = 8;
    NSUInteger rows = (all.count + 1) / 2;
    FlippedView *tiles = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, kSide, rows * (h + gap))];
    NSMutableArray<PaletteTile *> *list = [NSMutableArray array];
    [all enumerateObjectsUsingBlock:^(ControlSpec *spec, NSUInteger n, BOOL *stop) {
        PaletteTile *t = [[PaletteTile alloc] initWithFrame:NSMakeRect(12 + (n % 2) * (w + gap), (n / 2) * (h + gap), w, h)];
        t.spec = spec;
        t.canvas = self.canvas;
        t.toolTip = @"Drag onto the page or double-click to add. Click to find it on the page.";
        [tiles addSubview:t];
        [list addObject:t];
    }];
    self.tiles = list;
    self.tileScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    self.tileScroll.drawsBackground = NO;
    self.tileScroll.hasVerticalScroller = YES;
    self.tileScroll.autohidesScrollers = YES;
    self.tileScroll.scrollerStyle = NSScrollerStyleOverlay;
    self.tileScroll.documentView = tiles;
    [self.side addSubview:self.tileScroll];

    self.inspector = [[FlippedView alloc] initWithFrame:NSZeroRect];
    [self.side addSubview:self.inspector];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(12, 0, kSide - 24, 1)];
    line.boxType = NSBoxSeparator;
    [self.inspector addSubview:line];

    self.selectionLabel = MakeLabel(NSMakeRect(12, 10, kSide - 24, 18), 13, YES, dark, NSTextAlignmentLeft);
    self.selectionLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.inspector addSubview:self.selectionLabel];
    self.wField = [self field:@"Width" x:12 y:36];
    self.hField = [self field:@"Height" x:134 y:36];
    self.xField = [self field:@"Left" x:12 y:66];
    self.yField = [self field:@"Top" x:134 y:66];
    self.textField = [self field:@"Text" x:12 y:96];
    self.autoText = [self checkbox:@"Auto size" action:@selector(autoTextChanged:) frame:NSMakeRect(138, 96, 110, 24) in:self.inspector];
    self.frontButton = [self button:@"To front" action:@selector(toFront:) frame:NSMakeRect(8, 128, 122, 30) in:self.inspector];
    self.removeButton = [self button:@"Remove" action:@selector(removeSelected:) frame:NSMakeRect(132, 128, 122, 30) in:self.inspector];

    NSTextField *page = MakeLabel(NSMakeRect(12, 170, kSide - 24, 18), 13, YES, dark, NSTextAlignmentLeft);
    page.stringValue = @"Page (window size)";
    [self.inspector addSubview:page];
    self.pageW = [self field:@"Width" x:12 y:194];
    self.pageH = [self field:@"Height" x:134 y:194];
    NSTextField *keys = MakeLabel(NSMakeRect(12, 226, kSide - 24, 16), 11, NO, grey, NSTextAlignmentLeft);
    keys.stringValue = @"Arrows move, Delete removes, Shift adds";
    [self.inspector addSubview:keys];

    NSArray<NSTextField *> *order = @[self.wField, self.hField, self.xField, self.yField, self.textField, self.pageW, self.pageH];
    for (NSUInteger n = 0; n < order.count; n++) order[n].nextKeyView = order[(n + 1) % order.count];
}

- (NSTextField *)field:(NSString *)title x:(CGFloat)x y:(CGFloat)y {
    NSTextField *label = MakeLabel(NSMakeRect(x, y + 3, 46, 18), 12, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    label.stringValue = title;
    [self.inspector addSubview:label];
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(x + 48, y, 66, 24)];
    f.font = [NSFont systemFontOfSize:13];
    f.alignment = NSTextAlignmentRight;
    f.target = self;
    f.action = @selector(fieldChanged:);
    f.cell.sendsActionOnEndEditing = YES;
    [self.inspector addSubview:f];
    return f;
}

// ---------------------------------------------------------------- arranging the parts

- (void)resizeSubviewsWithOldSize:(NSSize)old { [self layoutParts]; }

- (void)layoutParts {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat left = MAX(0, W - kSide), below = MAX(0, H - kTop);
    self.topBar.frame = NSMakeRect(0, 0, W, kTop);
    self.cancelButton.frame = NSMakeRect(W - 216, 13, 100, 30);
    self.saveButton.frame = NSMakeRect(W - 112, 13, 100, 30);
    self.side.frame = NSMakeRect(left, kTop, kSide, below);
    self.tileScroll.frame = NSMakeRect(0, 32, kSide, MAX(0, below - 32 - kInspector));
    self.inspector.frame = NSMakeRect(0, MAX(0, below - kInspector), kSide, kInspector);
    self.deskScroll.frame = NSMakeRect(0, kTop, left, below);
    [self layoutDesk];
}

// Keeps the page in the middle, or scrollable if it does not fit.
- (void)layoutDesk {
    NSSize page = self.canvas.frame.size;
    // Twice, because a scroll bar that appears takes some of the space.
    for (int n = 0; n < 2; n++) {
        NSSize room = self.deskScroll.contentSize;
        NSSize s = NSMakeSize(MAX(room.width, page.width + kMargin * 2), MAX(room.height, page.height + kMargin * 2));
        if (!NSEqualSizes(self.desk.frame.size, s)) [self.desk setFrameSize:s];
        [self.deskScroll tile];
    }
    NSSize s = self.desk.frame.size;
    NSPoint o = NSMakePoint(floor((s.width - page.width) / 2), floor((s.height - page.height) / 2));
    if (!NSEqualPoints(self.canvas.frame.origin, o)) {
        [self.canvas setFrameOrigin:o];
        self.desk.needsDisplay = YES;
    }
}

// ---------------------------------------------------------------- numbers

// The number that all selected items share, or empty text if they differ.
- (NSString *)common:(CGFloat (^)(ScreenItem *i))value {
    NSArray<ScreenItem *> *items = self.canvas.selectedItems;
    if (items.count == 0) return @"";
    CGFloat first = value(items.firstObject);
    for (ScreenItem *i in items) if (value(i) != first) return @"";
    return [NSString stringWithFormat:@"%g", first];
}

// Shows in the list what is on the page and what is selected there.
- (void)updateTiles {
    NSSet<ControlSpec *> *onPage = [NSSet setWithArray:[self.canvas.screen.items valueForKey:@"spec"]];
    NSSet<ControlSpec *> *selected = [NSSet setWithArray:[self.canvas.selectedItems valueForKey:@"spec"]];
    for (PaletteTile *t in self.tiles) {
        TileState state = [selected containsObject:t.spec] ? TileSelected : [onPage containsObject:t.spec] ? TileOnPage : TileNotOnPage;
        BOOL justSelected = state == TileSelected && t.state != TileSelected;
        t.state = state;
        if (justSelected && selected.count == 1) [t scrollRectToVisible:t.bounds];
    }
}

- (void)canvasDidChange:(EditorCanvas *)canvas {
    [self updateTiles];
    NSArray<ScreenItem *> *items = canvas.selectedItems;
    BOOL some = items.count > 0, hasText = NO, allAuto = YES;
    for (ScreenItem *i in items) {
        if (i.spec.textSize <= 0) continue;
        hasText = YES;
        if (i.textSize > 0) allAuto = NO;
    }
    self.selectionLabel.stringValue = !some ? @"Click something on the page"
        : items.count == 1 ? items.firstObject.spec.name
        : [NSString stringWithFormat:@"%lu selected", (unsigned long)items.count];
    self.wField.stringValue = [self common:^(ScreenItem *i) { return i.frame.size.width; }];
    self.hField.stringValue = [self common:^(ScreenItem *i) { return i.frame.size.height; }];
    self.xField.stringValue = [self common:^(ScreenItem *i) { return i.frame.origin.x; }];
    self.yField.stringValue = [self common:^(ScreenItem *i) { return i.frame.origin.y; }];
    self.textField.stringValue = !hasText ? @"" : [self common:^(ScreenItem *i) {
        return i.spec.textSize > 0 ? [ControlCatalog textSizeFor:i.spec frame:i.frame textSize:i.textSize] : 0;
    }];
    self.autoText.state = hasText && allAuto ? NSControlStateValueOn : NSControlStateValueOff;
    for (NSControl *c in @[self.wField, self.hField, self.xField, self.yField, self.frontButton, self.removeButton]) c.enabled = some;
    self.textField.enabled = self.autoText.enabled = hasText;
    self.pageW.stringValue = [NSString stringWithFormat:@"%g", canvas.screen.pageSize.width];
    self.pageH.stringValue = [NSString stringWithFormat:@"%g", canvas.screen.pageSize.height];
    [self layoutDesk];
}

- (void)fieldChanged:(NSTextField *)f {
    double v = 0;
    NSScanner *scan = [NSScanner scannerWithString:f.stringValue];
    BOOL number = [scan scanDouble:&v] && scan.atEnd && fabs(v) < 100000;
    if (!number) {
        [self canvasDidChange:self.canvas]; // empty or not a number: show the old value again
        return;
    }
    if (f == self.pageW || f == self.pageH) {
        NSSize now = self.canvas.screen.pageSize, min = [ScreenLayout minPageSize], s = now;
        // A page made on a bigger display may stay as big as it is.
        if (f == self.pageW) s.width = MAX(min.width, MIN(round(v), MAX(self.maxPage.width, now.width)));
        else s.height = MAX(min.height, MIN(round(v), MAX(self.maxPage.height, now.height)));
        [self.canvas setPageSize:s];
        return;
    }
    if (f == self.textField) {
        // Tabbing through the field must not switch off the automatic size.
        NSString *shown = [self common:^(ScreenItem *i) {
            return i.spec.textSize > 0 ? [ControlCatalog textSizeFor:i.spec frame:i.frame textSize:i.textSize] : 0;
        }];
        if (shown.length && v == shown.doubleValue) return;
        CGFloat size = MAX(6, MIN(v, 300));
        [self.canvas changeSelection:@"Text Size" with:^(ScreenItem *i) { if (i.spec.textSize > 0) i.textSize = size; }];
        return;
    }
    [self.canvas changeSelection:(f == self.wField || f == self.hField) ? @"Resize" : @"Move" with:^(ScreenItem *i) {
        NSRect r = i.frame;
        if (f == self.wField) r.size.width = v;
        if (f == self.hField) r.size.height = v;
        if (f == self.xField) r.origin.x = v;
        if (f == self.yField) r.origin.y = v;
        i.frame = r;
    }];
}

- (void)commitFields { [self.window makeFirstResponder:self.canvas]; }

- (void)autoTextChanged:(NSButton *)b {
    BOOL on = b.state == NSControlStateValueOn;
    [self commitFields];
    [self.canvas changeSelection:@"Text Size" with:^(ScreenItem *i) {
        if (i.spec.textSize <= 0) return;
        i.textSize = on ? 0 : [ControlCatalog textSizeFor:i.spec frame:i.frame textSize:i.textSize];
    }];
}

// ---------------------------------------------------------------- buttons

- (void)toFront:(id)sender { [self commitFields]; [self.canvas bringSelectionToFront]; }
- (void)removeSelected:(id)sender { [self commitFields]; [self.canvas removeSelection]; }
- (void)snapChanged:(NSButton *)b { self.canvas.snap = b.state == NSControlStateValueOn; }

- (void)blankPage:(id)sender {
    [self commitFields];
    ScreenLayout *blank = [ScreenLayout new];
    blank.pageSize = self.canvas.screen.pageSize;
    [self.canvas replaceWith:blank undoName:@"Blank Page"];
}
- (void)originalScreen:(id)sender {
    [self commitFields];
    [self.canvas replaceWith:[ScreenLayout originalLayout] undoName:@"Original Screen"];
}
- (void)undoChange:(id)sender {
    [self commitFields];
    if (self.window.undoManager.canUndo) [self.window.undoManager undo];
}
- (void)redoChange:(id)sender {
    [self commitFields];
    if (self.window.undoManager.canRedo) [self.window.undoManager redo];
}
- (void)save:(id)sender { [self commitFields]; [self.delegate editorWantsToSave]; }
- (void)cancel:(id)sender { [self commitFields]; [self.delegate editorWantsToCancel]; }

- (void)begin { [self.window makeFirstResponder:self.canvas]; }
- (void)end { [self.window.undoManager removeAllActions]; }
- (ScreenLayout *)screen { return self.canvas.screen; }
- (BOOL)edited { return ![self.canvas.screen isEqualToLayout:self.original]; }

@end
