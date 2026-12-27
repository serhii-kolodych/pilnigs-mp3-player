#import "EditorCanvas.h"

NSPasteboardType const ControlPasteboardType = @"local.easyplayer.control";

static const CGFloat kGrid = 10;
static const CGFloat kHandle = 12;

typedef NS_ENUM(NSInteger, DragMode) { DragNone, DragMove, DragResize, DragSelect };

// Draws the selection above the buttons.
@interface CanvasOverlay : FlippedView
@property (weak) EditorCanvas *canvas;
@end

@interface EditorCanvas ()
@property (strong, readwrite) ScreenLayout *screen;
@property (strong) NSMutableArray<NSView *> *views;   // same order as screen.items
@property (strong) CanvasOverlay *overlay;
@property (strong) NSMutableIndexSet *selection;      // indexes in screen.items

// The drag in progress
@property DragMode mode;
@property BOOL moved;
@property NSPoint dragStart;
@property (strong) ScreenLayout *before;              // the design when the mouse went down
@property (copy) NSIndexSet *selectionBefore;
@property NSUInteger grabbed;                         // item under the mouse
@property NSInteger handleX, handleY;                 // -1, 0 or 1: which side is being pulled
@property NSRect selectRect;                          // the frame drawn around items to select them
@property NSRect dropRect;                            // where a new tile would land
- (void)drawOverlay;
@end

@implementation CanvasOverlay
- (void)drawRect:(NSRect)dirty { [self.canvas drawOverlay]; }
@end

@implementation EditorCanvas

- (instancetype)initWithScreen:(ScreenLayout *)screen {
    self = [super initWithFrame:NSMakeRect(0, 0, screen.pageSize.width, screen.pageSize.height)];
    if (!self) return nil;
    _snap = YES;
    self.screen = [screen copy];
    self.views = [NSMutableArray array];
    self.selection = [NSMutableIndexSet indexSet];
    self.overlay = [[CanvasOverlay alloc] initWithFrame:self.bounds];
    self.overlay.canvas = self;
    [self registerForDraggedTypes:@[ControlPasteboardType]];
    [self rebuild];
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }

// The buttons on the page are only pictures: every click belongs to the page.
- (NSView *)hitTest:(NSPoint)point {
    return NSPointInRect([self convertPoint:point fromView:self.superview], self.bounds) ? self : nil;
}

- (void)setSnap:(BOOL)snap {
    _snap = snap;
    self.needsDisplay = YES;
}

// ---------------------------------------------------------------- showing the design

- (void)rebuild {
    for (NSView *v in self.views) [v removeFromSuperview];
    [self.views removeAllObjects];
    [self setFrameSize:self.screen.pageSize];
    self.overlay.frame = self.bounds;
    PlayerState *sample = [PlayerState sample];
    for (ScreenItem *i in self.screen.items) {
        NSView *v = [ControlCatalog viewFor:i.spec frame:i.frame textSize:i.textSize target:nil];
        [ControlCatalog update:v spec:i.spec state:sample];
        [self addSubview:v];
        [self.views addObject:v];
    }
    [self addSubview:self.overlay positioned:NSWindowAbove relativeTo:nil];
    self.needsDisplay = YES;
    [self selectionChanged];
}

// Moves the pictures after items were moved or resized.
- (void)placeViews {
    [self.screen.items enumerateObjectsUsingBlock:^(ScreenItem *i, NSUInteger n, BOOL *stop) {
        if (!NSEqualRects(self.views[n].frame, i.frame)) {
            [ControlCatalog place:self.views[n] spec:i.spec frame:i.frame textSize:i.textSize];
        }
    }];
    [self selectionChanged];
}

- (void)selectionChanged {
    self.overlay.needsDisplay = YES;
    [self.delegate canvasDidChange:self];
}

- (void)drawRect:(NSRect)dirty {
    [PlayerBackground() setFill];
    NSRectFill(self.bounds);
    if (!self.snap) return;
    NSSize s = self.bounds.size;
    [NSColor.gridColor setFill];
    for (CGFloat x = kGrid; x < s.width; x += kGrid) NSRectFill(NSMakeRect(x, 0, 0.5, s.height));
    for (CGFloat y = kGrid; y < s.height; y += kGrid) NSRectFill(NSMakeRect(0, y, s.width, 0.5));
}

- (void)drawOverlay {
    NSColor *accent = RGB(0, 122, 255);
    [accent set];
    for (ScreenItem *i in self.selectedItems) {
        NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSInsetRect(i.frame, 1, 1)];
        p.lineWidth = 2;
        [p stroke];
    }
    if (self.selection.count == 1) {
        ScreenItem *i = self.selectedItems.firstObject;
        [self eachHandleOf:i.frame do:^BOOL(NSRect r, NSInteger hx, NSInteger hy) {
            NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 1.5, 1.5)];
            p.lineWidth = 2;
            [NSColor.whiteColor setFill];
            [p fill];
            [accent setStroke];
            [p stroke];
            return NO;
        }];
    }
    if (!NSIsEmptyRect(self.selectRect)) {
        [[accent colorWithAlphaComponent:0.12] setFill];
        NSRectFillUsingOperation(self.selectRect, NSCompositingOperationSourceOver);
        [accent setFill];
        NSFrameRect(self.selectRect);
    }
    if (!NSIsEmptyRect(self.dropRect)) {
        NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSInsetRect(self.dropRect, 1, 1)];
        CGFloat dash[] = {8, 5};
        [p setLineDash:dash count:2 phase:0];
        p.lineWidth = 2;
        [accent setStroke];
        [p stroke];
    }
}

// Calls the block for each handle until it returns YES. Corners come first, because they win when the item is small.
- (void)eachHandleOf:(NSRect)f do:(BOOL (^)(NSRect r, NSInteger hx, NSInteger hy))block {
    static const NSInteger all[8][2] = {{1, 1}, {-1, -1}, {1, -1}, {-1, 1}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}};
    for (int n = 0; n < 8; n++) {
        NSInteger hx = all[n][0], hy = all[n][1];
        if (hx == 0 && f.size.width < kHandle * 4) continue;
        if (hy == 0 && f.size.height < kHandle * 4) continue;
        CGFloat x = hx < 0 ? NSMinX(f) : (hx > 0 ? NSMaxX(f) : NSMidX(f));
        CGFloat y = hy < 0 ? NSMinY(f) : (hy > 0 ? NSMaxY(f) : NSMidY(f));
        NSRect r = NSMakeRect(x - kHandle / 2, y - kHandle / 2, kHandle, kHandle);
        // Keep handles at the edge of the page fully visible.
        r.origin.x = MAX(0, MIN(r.origin.x, self.bounds.size.width - kHandle));
        r.origin.y = MAX(0, MIN(r.origin.y, self.bounds.size.height - kHandle));
        if (block(r, hx, hy)) return;
    }
}

// ---------------------------------------------------------------- changes and undo

- (NSArray<ScreenItem *> *)selectedItems { return [self.screen.items objectsAtIndexes:self.selection]; }

// Call after changing self.screen. "before" is the design to go back to.
- (void)finishChange:(NSString *)undoName from:(ScreenLayout *)before {
    if ([before isEqualToLayout:self.screen]) {
        [self selectionChanged];
        return;
    }
    [self.undoManager registerUndoWithTarget:self selector:@selector(restore:) object:before];
    if (!self.undoManager.undoing && !self.undoManager.redoing) [self.undoManager setActionName:undoName];
    [self rebuild];
}

- (void)restore:(ScreenLayout *)old {
    ScreenLayout *current = self.screen;
    self.mode = DragNone; // undo in the middle of a drag ends the drag
    if (old.items.count != current.items.count) [self.selection removeAllIndexes];
    self.screen = [old copy];
    [self finishChange:@"" from:current];
}

- (void)replaceWith:(ScreenLayout *)screen undoName:(NSString *)undoName {
    ScreenLayout *before = self.screen;
    [self.selection removeAllIndexes];
    self.screen = [screen copy];
    [self finishChange:undoName from:before];
}

- (void)changeSelection:(NSString *)undoName with:(void (^)(ScreenItem *))block {
    if (self.selection.count == 0) return;
    ScreenLayout *before = [self.screen copy];
    for (ScreenItem *i in self.selectedItems) {
        block(i);
        [self.screen fitItem:i];
    }
    [self finishChange:undoName from:before];
}

- (void)removeSelection {
    if (self.selection.count == 0) return;
    ScreenLayout *before = [self.screen copy];
    [self.screen.items removeObjectsAtIndexes:self.selection];
    [self.selection removeAllIndexes];
    [self finishChange:@"Remove" from:before];
}

- (void)bringSelectionToFront {
    if (self.selection.count == 0) return;
    ScreenLayout *before = [self.screen copy];
    NSArray<ScreenItem *> *items = self.selectedItems;
    [self.screen.items removeObjectsAtIndexes:self.selection];
    [self.screen.items addObjectsFromArray:items];
    [self selectLast:items.count];
    [self finishChange:@"Bring to Front" from:before];
}

- (void)setPageSize:(NSSize)size {
    ScreenLayout *before = [self.screen copy];
    self.screen.pageSize = size;
    for (ScreenItem *i in self.screen.items) [self.screen fitItem:i];
    [self finishChange:@"Page Size" from:before];
}

- (void)selectLast:(NSUInteger)count {
    [self.selection removeAllIndexes];
    [self.selection addIndexesInRange:NSMakeRange(self.screen.items.count - count, count)];
}

- (void)clearSelection {
    [self.selection removeAllIndexes];
    [self selectionChanged];
}

- (void)selectControl:(ControlSpec *)spec {
    NSIndexSet *found = [self.screen.items indexesOfObjectsPassingTest:^BOOL(ScreenItem *i, NSUInteger n, BOOL *stop) {
        return i.spec == spec;
    }];
    if (found.count == 0) return;
    [self.selection removeAllIndexes];
    [self.selection addIndexes:found];
    [self scrollRectToVisible:self.screen.items[found.firstIndex].frame];
    [self selectionChanged];
}

// ---------------------------------------------------------------- adding

- (CGFloat)snapped:(CGFloat)v { return self.snap ? round(v / kGrid) * kGrid : round(v); }

- (ScreenItem *)newItem:(ControlSpec *)spec center:(NSPoint)c {
    NSSize s = spec.defaultSize;
    s.width = MIN(s.width, self.screen.pageSize.width);
    s.height = MIN(s.height, self.screen.pageSize.height);
    NSRect f = NSMakeRect([self snapped:c.x - s.width / 2], [self snapped:c.y - s.height / 2], s.width, s.height);
    ScreenItem *i = [ScreenItem itemWithSpec:spec frame:f];
    [self.screen fitItem:i];
    return i;
}

- (void)addItem:(ScreenItem *)item {
    ScreenLayout *before = [self.screen copy];
    [self.screen.items addObject:item];
    [self selectLast:1];
    [self finishChange:@"Add" from:before];
}

- (void)addControl:(ControlSpec *)spec {
    NSPoint c = NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds));
    ScreenItem *item = [self newItem:spec center:c];
    // Not exactly on top of an item that was added the same way.
    for (int n = 1; n < 10; n++) {
        BOOL taken = NO;
        for (ScreenItem *i in self.screen.items) if (NSEqualPoints(i.frame.origin, item.frame.origin)) taken = YES;
        if (!taken) break;
        item = [self newItem:spec center:NSMakePoint(c.x + n * kGrid * 2, c.y + n * kGrid * 2)];
    }
    [self addItem:item];
}

- (ControlSpec *)specFrom:(id<NSDraggingInfo>)info {
    NSString *identifier = [info.draggingPasteboard stringForType:ControlPasteboardType];
    return identifier ? [ControlCatalog specFor:identifier] : nil;
}
- (ScreenItem *)itemFrom:(id<NSDraggingInfo>)info {
    ControlSpec *spec = [self specFrom:info];
    return spec ? [self newItem:spec center:[self convertPoint:info.draggingLocation fromView:nil]] : nil;
}
- (void)showDrop:(NSRect)r {
    self.dropRect = r;
    self.overlay.needsDisplay = YES;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info { return [self draggingUpdated:info]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    ScreenItem *item = [self itemFrom:info];
    if (!item) return NSDragOperationNone;
    [self showDrop:item.frame];
    return NSDragOperationCopy;
}
- (void)draggingExited:(id<NSDraggingInfo>)info { [self showDrop:NSZeroRect]; }
- (void)draggingEnded:(id<NSDraggingInfo>)info { [self showDrop:NSZeroRect]; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    ScreenItem *item = [self itemFrom:info];
    if (!item) return NO;
    [self.window makeFirstResponder:self]; // so that arrows and Delete work on it right away
    [self addItem:item];
    return YES;
}

// ---------------------------------------------------------------- mouse

- (NSUInteger)itemAt:(NSPoint)p {
    for (NSUInteger n = self.screen.items.count; n > 0; n--) {
        if (NSPointInRect(p, self.screen.items[n - 1].frame)) return n - 1;
    }
    return NSNotFound;
}

- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    BOOL shift = (e.modifierFlags & NSEventModifierFlagShift) != 0;
    self.dragStart = p;
    self.moved = NO;
    self.mode = DragNone;
    self.before = [self.screen copy];

    if (self.selection.count == 1 && !shift) {
        [self eachHandleOf:self.selectedItems.firstObject.frame do:^BOOL(NSRect r, NSInteger hx, NSInteger hy) {
            if (!NSPointInRect(p, NSInsetRect(r, -2, -2))) return NO;
            self.mode = DragResize;
            self.handleX = hx;
            self.handleY = hy;
            return YES;
        }];
        if (self.mode == DragResize) return;
    }

    self.grabbed = [self itemAt:p];
    if (self.grabbed == NSNotFound) {
        if (!shift) [self.selection removeAllIndexes];
        self.selectionBefore = self.selection;
        self.mode = DragSelect;
    } else if (shift && [self.selection containsIndex:self.grabbed]) {
        [self.selection removeIndex:self.grabbed];
    } else {
        if (!shift && ![self.selection containsIndex:self.grabbed]) [self.selection removeAllIndexes];
        [self.selection addIndex:self.grabbed];
        self.mode = DragMove;
    }
    [self selectionChanged];
}

- (void)mouseDragged:(NSEvent *)e {
    if (self.mode == DragNone) return;
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    CGFloat dx = p.x - self.dragStart.x, dy = p.y - self.dragStart.y;
    if (!self.moved && fabs(dx) < 3 && fabs(dy) < 3) return; // a click with a shaky hand is not a drag
    self.moved = YES;
    switch (self.mode) {
        case DragMove:   [self moveByX:dx y:dy]; break;
        case DragResize: [self resizeByX:dx y:dy]; break;
        case DragSelect: [self selectTo:p]; break;
        case DragNone:   break;
    }
}

- (void)mouseUp:(NSEvent *)e {
    DragMode mode = self.mode;
    self.mode = DragNone;
    self.selectRect = NSZeroRect;
    if (self.moved && mode == DragMove) {
        [self finishChange:@"Move" from:self.before];
    } else if (self.moved && mode == DragResize) {
        [self finishChange:@"Resize" from:self.before];
    } else {
        // A plain click on one of several selected items selects only that one.
        if (mode == DragMove && !(e.modifierFlags & NSEventModifierFlagShift)) {
            [self.selection removeAllIndexes];
            [self.selection addIndex:self.grabbed];
        }
        [self selectionChanged];
    }
    self.before = nil;
}

- (void)moveByX:(CGFloat)dx y:(CGFloat)dy {
    NSArray<ScreenItem *> *old = self.before.items;
    // The grabbed item sticks to the grid. The others keep their distance to it.
    NSPoint o = old[self.grabbed].frame.origin;
    dx = [self snapped:o.x + dx] - o.x;
    dy = [self snapped:o.y + dy] - o.y;
    // The whole group stays on the page.
    __block NSRect all = NSZeroRect;
    [self.selection enumerateIndexesUsingBlock:^(NSUInteger n, BOOL *stop) { all = NSUnionRect(all, old[n].frame); }];
    NSSize page = self.screen.pageSize;
    dx = MAX(-NSMinX(all), MIN(dx, page.width - NSMaxX(all)));
    dy = MAX(-NSMinY(all), MIN(dy, page.height - NSMaxY(all)));
    [self.selection enumerateIndexesUsingBlock:^(NSUInteger n, BOOL *stop) {
        self.screen.items[n].frame = NSOffsetRect(old[n].frame, dx, dy);
    }];
    [self placeViews];
}

- (void)resizeByX:(CGFloat)dx y:(CGFloat)dy {
    NSUInteger n = self.selection.firstIndex;
    ScreenItem *item = self.screen.items[n];
    NSRect f = self.before.items[n].frame;
    NSSize min = item.spec.minSize, page = self.screen.pageSize;
    CGFloat left = NSMinX(f), right = NSMaxX(f), top = NSMinY(f), bottom = NSMaxY(f);
    if (self.handleX < 0) left = MIN(MAX(0, [self snapped:left + dx]), right - min.width);
    if (self.handleX > 0) right = MAX(MIN(page.width, [self snapped:right + dx]), left + min.width);
    if (self.handleY < 0) top = MIN(MAX(0, [self snapped:top + dy]), bottom - min.height);
    if (self.handleY > 0) bottom = MAX(MIN(page.height, [self snapped:bottom + dy]), top + min.height);
    item.frame = NSMakeRect(left, top, right - left, bottom - top);
    [self placeViews];
}

- (void)selectTo:(NSPoint)p {
    NSPoint s = self.dragStart;
    NSRect r = NSMakeRect(MIN(s.x, p.x), MIN(s.y, p.y), MAX(1, fabs(p.x - s.x)), MAX(1, fabs(p.y - s.y)));
    self.selectRect = NSIntersectionRect(r, self.bounds);
    [self.selection removeAllIndexes];
    [self.selection addIndexes:self.selectionBefore];
    [self.screen.items enumerateObjectsUsingBlock:^(ScreenItem *i, NSUInteger n, BOOL *stop) {
        if (NSIntersectsRect(i.frame, self.selectRect)) [self.selection addIndex:n];
    }];
    [self selectionChanged];
}

// ---------------------------------------------------------------- keyboard

- (void)keyDown:(NSEvent *)e {
    // Keys during a drag would change the design under the mouse.
    if (self.mode != DragNone) return;
    CGFloat step = (e.modifierFlags & NSEventModifierFlagShift) ? kGrid : 1;
    switch (e.keyCode) {
        case 123: [self nudgeX:-step y:0]; return;  // left
        case 124: [self nudgeX:step y:0]; return;   // right
        case 125: [self nudgeX:0 y:step]; return;   // down
        case 126: [self nudgeX:0 y:-step]; return;  // up
        case 51: case 117: [self removeSelection]; return; // backspace, delete
        case 53: [self clearSelection]; return;     // esc
    }
    [super keyDown:e];
}

- (void)nudgeX:(CGFloat)dx y:(CGFloat)dy {
    // Stop the whole group at the edge, so that its items do not slide together.
    NSRect all = NSZeroRect;
    for (ScreenItem *i in self.selectedItems) all = NSUnionRect(all, i.frame);
    NSSize page = self.screen.pageSize;
    dx = MAX(-NSMinX(all), MIN(dx, page.width - NSMaxX(all)));
    dy = MAX(-NSMinY(all), MIN(dy, page.height - NSMaxY(all)));
    [self changeSelection:@"Move" with:^(ScreenItem *i) { i.frame = NSOffsetRect(i.frame, dx, dy); }];
}

- (void)selectAll:(id)sender {
    [self selectLast:self.screen.items.count];
    [self selectionChanged];
}

@end
