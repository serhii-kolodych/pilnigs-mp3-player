#import "PlayerWorkspace.h"

static const CGFloat barHeight = 42, headerHeight = 34, grip = 10;
typedef NS_ENUM(NSInteger, DockEdge) { DockLeft, DockTop, DockRight, DockBottom };

// Draw at the display scale, including on Macs predating SF Symbols.
static NSImage *SaveIcon(BOOL onBlue) {
    return [NSImage imageWithSize:NSMakeSize(16,16) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        NSColor *blue = RGB(25,135,245);
        [(onBlue ? NSColor.whiteColor : blue) setFill];
        NSBezierPath *disk = [NSBezierPath bezierPath];
        [disk moveToPoint:NSMakePoint(1,1)];
        [disk lineToPoint:NSMakePoint(12,1)];
        [disk lineToPoint:NSMakePoint(15,4)];
        [disk lineToPoint:NSMakePoint(15,15)];
        [disk lineToPoint:NSMakePoint(1,15)];
        [disk closePath];
        [disk fill];
        [(onBlue ? RGB(0,100,207) : NSColor.whiteColor) setFill];
        NSRectFill(NSMakeRect(4,1,7,5));
        NSRectFill(NSMakeRect(4,9,8,5));
        [(onBlue ? NSColor.whiteColor : blue) setFill];
        NSRectFill(NSMakeRect(8,2,2,3));
        NSRectFill(NSMakeRect(5,10,6,1));
        NSRectFill(NSMakeRect(5,12,6,1));
        return YES;
    }];
}

static NSImage *CheckIcon(void) {
    return [NSImage imageWithSize:NSMakeSize(18,18) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [RGB(15,164,85) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:rect] fill];
        NSBezierPath *tick = [NSBezierPath bezierPath];
        [tick moveToPoint:NSMakePoint(4.5,9)];
        [tick lineToPoint:NSMakePoint(7.5,12)];
        [tick lineToPoint:NSMakePoint(13.5,6)];
        tick.lineCapStyle = NSLineCapStyleRound;
        tick.lineJoinStyle = NSLineJoinStyleRound;
        tick.lineWidth = 2.2;
        [NSColor.whiteColor setStroke];
        [tick stroke];
        return YES;
    }];
}

// The border and shadow belong to the popup, so dismissing it clears both.
@interface SongNotice : FlippedView
@end
@implementation SongNotice
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *panel = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,10,10)
                                                        xRadius:13 yRadius:13];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [NSShadow new];
    shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:.38];
    shadow.shadowBlurRadius = 8;
    shadow.shadowOffset = NSMakeSize(0,-2);
    [shadow set];
    [NSColor.windowBackgroundColor setFill];
    [panel fill];
    [NSGraphicsContext restoreGraphicsState];
    [RGB(245,57,46) setStroke];
    panel.lineWidth = 3;
    [panel stroke];
}
- (NSView *)hitTest:(NSPoint)point {
    NSPoint local = [self convertPoint:point fromView:self.superview];
    return NSPointInRect(local,NSInsetRect(self.bounds,8,8)) ? [super hitTest:point] : nil;
}
@end

@interface NoticeButton : NSButton
@property BOOL primarySave;
@end
@implementation NoticeButton
- (void)drawRect:(NSRect)dirty {
    NSColor *fill = self.primarySave ? RGB(0,100,207) : [NSColor.labelColor colorWithAlphaComponent:.11];
    if (self.highlighted) fill = self.primarySave ? RGB(0,78,165) : [NSColor.labelColor colorWithAlphaComponent:.2];
    [fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7 yRadius:7] fill];
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:self.image ? NSFontWeightSemibold : NSFontWeightRegular],
                            NSForegroundColorAttributeName:self.primarySave ? NSColor.whiteColor : NSColor.labelColor};
    NSSize text = [self.title sizeWithAttributes:attrs];
    NSSize icon = self.image.size;
    CGFloat gap = self.image ? 7 : 0;
    CGFloat x = floor((NSWidth(self.bounds)-icon.width-gap-text.width)/2), y = NSMidY(self.bounds);
    if (self.image) {
        [self.image drawInRect:NSMakeRect(x,floor(y-icon.height/2),icon.width,icon.height)
                      fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        x += icon.width+gap;
    }
    [self.title drawAtPoint:NSMakePoint(x,floor(y-text.height/2)) withAttributes:attrs];
}
@end

// Keep the two song actions in view even when a long panel is scrolled.
@interface SongActionBar : FlippedView
@property (strong) NSButton *saveButton, *exportButton;
@end

@implementation SongActionBar
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    CGFloat w = NSWidth(self.bounds);
    CGFloat saveWidth = MAX(0, MIN(138, floor((w-12)*.46)));
    CGFloat exportWidth = MAX(0, MIN(174, w-12-saveWidth));
    BOOL small = w < 312;
    self.saveButton.imagePosition = saveWidth < 82 ? NSImageOnly : NSImageLeft;
    self.saveButton.title = small ? @"Save" : @"Save (Update)";
    self.exportButton.title = small ? @"Export…" : @"Export as new file…";
    CGFloat left = MAX(6, w-saveWidth-exportWidth-6);
    self.saveButton.frame = NSMakeRect(left,1,saveWidth,28);
    self.exportButton.frame = NSMakeRect(left+saveWidth,1,exportWidth,28);
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(self.bounds);
}
@end

@interface DockContent ()
@property (strong) SongActionBar *actionBar;
@property BOOL actionsAvailable;
@property (nonatomic) BOOL actionsBusy;
@end
@implementation DockContent
- (NSView *)songActions { return self.actionBar; }
- (void)installSongActionsWithTarget:(id)target save:(SEL)save export:(SEL)exportAction {
    SongActionBar *bar = [SongActionBar new];
    bar.saveButton = [NSButton buttonWithTitle:@"Save (Update)" target:target action:save];
    bar.saveButton.image = SaveIcon(NO);
    bar.saveButton.imagePosition = NSImageLeft;
    bar.saveButton.accessibilityLabel = @"Save (Update)";
    bar.exportButton = [NSButton buttonWithTitle:@"Export as new file…" target:target action:exportAction];
    bar.saveButton.toolTip = @"Keep the marked range with all edits and effects. Back up the original before updating it.";
    bar.exportButton.toolTip = @"Export the marked range with all edits and effects to a new file";
    for (NSButton *button in @[bar.saveButton,bar.exportButton]) {
        button.refusesFirstResponder = YES;
        [bar addSubview:button];
    }
    self.actionBar = bar;
    [self setSongActionsEnabled:NO];
}
- (void)setSongActionsEnabled:(BOOL)enabled {
    self.actionsAvailable = enabled;
    self.actionBar.saveButton.enabled = self.actionBar.exportButton.enabled = enabled && !self.actionsBusy;
}
- (void)setActionsBusy:(BOOL)busy {
    _actionsBusy = busy;
    [self setSongActionsEnabled:self.actionsAvailable];
}
- (void)setLockedForUpdate:(BOOL)locked {
    if (_lockedForUpdate == locked) return;
    _lockedForUpdate = locked;
    self.alphaValue = locked ? .6 : 1;
    NSResponder *r = self.window.firstResponder;
    if (locked && [r isKindOfClass:NSView.class] && [(NSView *)r isDescendantOf:self])
        [self.window makeFirstResponder:nil];
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return hit && self.lockedForUpdate ? self : hit;
}

- (void)relayout {
    NSScrollView *scroll = self.enclosingScrollView;
    if (!scroll || !self.arrange) return;
    for (int pass = 0; pass < 3; pass++) {
        NSSize room = scroll.contentSize;
        // Keep panel labels near their native size. Narrow panes can scroll.
        CGFloat scale = MAX(.94, MIN(1,room.width/self.minimumWidth));
        CGFloat width = MAX(room.width,ceil(self.minimumWidth*scale));
        room = NSMakeSize(width/scale,room.height/scale);
        CGFloat height = self.arrange(room);
        CGFloat h = MAX(height,room.height);
        NSSize before = scroll.contentSize;
        [self setFrameSize:NSMakeSize(width,round(h*scale))];
        self.bounds = NSMakeRect(0,0,room.width,h);
        [scroll tile];
        if (NSEqualSizes(scroll.contentSize,before)) break;
    }
}
@end

@interface TransportButton : NSButton
@end
@implementation TransportButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
@end

@interface WindowGrip : NSView
@end
@implementation WindowGrip
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor]; }
- (void)mouseDown:(NSEvent *)event { [self.window performWindowDragWithEvent:event]; }
- (void)drawRect:(NSRect)dirty {
    [NSColor.secondaryLabelColor setStroke];
    NSBezierPath *arrows = [NSBezierPath bezierPath];
    for (NSInteger i=0; i<4; i++) {
        [arrows moveToPoint:NSMakePoint(15,15)];
        [arrows lineToPoint:NSMakePoint(15,25)];
        [arrows moveToPoint:NSMakePoint(11,21)];
        [arrows lineToPoint:NSMakePoint(15,25)];
        [arrows lineToPoint:NSMakePoint(19,21)];
        NSAffineTransform *turn = [NSAffineTransform transform];
        [turn translateXBy:15 yBy:15];
        [turn rotateByDegrees:90];
        [turn translateXBy:-15 yBy:-15];
        [arrows transformUsingAffineTransform:turn];
    }
    arrows.lineWidth = 1.5;
    [arrows stroke];
}
@end

@interface PanelDivider : FlippedView
@property BOOL vertical;
@property CGFloat start;
@property (copy) void (^resize)(CGFloat delta);
@end
@implementation PanelDivider
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:self.vertical ? NSCursor.resizeLeftRightCursor : NSCursor.resizeUpDownCursor];
}
- (CGFloat)coordinate:(NSEvent *)e {
    NSPoint p = [self.superview convertPoint:e.locationInWindow fromView:nil];
    return self.vertical ? p.x : p.y;
}
- (void)mouseDown:(NSEvent *)event { self.start = [self coordinate:event]; }
- (void)mouseDragged:(NSEvent *)event {
    CGFloat position = [self coordinate:event];
    self.resize(position - self.start);
    self.start = position;
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(self.bounds);
    [NSColor.gridColor setFill];
    NSRectFill(self.vertical ? NSMakeRect(4,0,1,NSHeight(self.bounds)) : NSMakeRect(0,4,NSWidth(self.bounds),1));
    [NSColor.secondaryLabelColor setFill];
    NSRect handle = NSMakeRect(NSMidX(self.bounds)-2,NSMidY(self.bounds)-18,4,36);
    if (!self.vertical) handle = NSMakeRect(NSMidX(self.bounds)-18,NSMidY(self.bounds)-2,36,4);
    [[NSBezierPath bezierPathWithRoundedRect:handle xRadius:2 yRadius:2] fill];
}
@end

@interface DockPane : FlippedView
@property DockEdge edge;
@property CGFloat weight;
@property (strong) NSSegmentedControl *ordering;
@property (strong) NSPopUpButton *compactMenu;
@property (strong) PanelDivider *innerDivider;
@property (strong) NSSegmentedControl *positions;
@property (strong) NSTextField *title;
@property (strong) NSButton *closeButton;
@property (strong) PanelDivider *divider;
@property (strong) NSScrollView *scroll;
@property (strong) DockContent *content;
@end
@implementation DockPane
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    CGFloat w = NSWidth(self.bounds);
    CGFloat titleWidth = w - (self.ordering.hidden ? 158 : 246);
    BOOL shortPane = self.content.songActions && NSHeight(self.bounds) < 126;
    BOOL compact = w < (self.ordering.hidden ? 205 : 296) || shortPane;
    CGFloat menuWidth = shortPane ? MIN(150,floor(w*.35)) : MAX(36,w-36);
    self.title.hidden = compact;
    self.compactMenu.hidden = !compact;
    self.compactMenu.frame = NSMakeRect(4,4,menuWidth,26);
    self.positions.hidden = compact;
    self.ordering.alphaValue = compact ? 0 : 1;
    self.title.frame = NSMakeRect(10,8,MAX(0,titleWidth),19);
    self.ordering.frame = NSMakeRect(MAX(0,w-234),4,86,26);
    self.positions.frame = NSMakeRect(w-146,4,114,26);
    self.closeButton.frame = NSMakeRect(w-30,4,26,26);
    CGFloat top = headerHeight;
    if (self.content.songActions) {
        // Wide panels have room beside the title. Narrow ones use a second row.
        BOOL inlineBar = w >= (self.ordering.hidden ? 610 : 705);
        CGFloat actionsWidth = inlineBar ? 326 : w;
        if (shortPane) {
            self.content.songActions.frame = NSMakeRect(menuWidth+4,2,MAX(0,w-menuWidth-34),30);
        } else {
            self.content.songActions.frame = NSMakeRect(inlineBar ? 128 : 0,inlineBar ? 2 : top,actionsWidth,30);
            if (!inlineBar) top += 30;
        }
    }
    self.scroll.frame = NSMakeRect(0,top,w,MAX(0,NSHeight(self.bounds)-top));
    [self.content relayout];
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(NSMakeRect(0,0,NSWidth(self.bounds),headerHeight));
}
@end

@interface DockGroup : NSObject
@property BOOL horizontal;
@property CGFloat size;
@property (strong) NSMutableArray<DockPane *> *panes;
@end
@implementation DockGroup
@end

@interface PlayerWorkspace ()
@property (strong) NSArray<DockGroup *> *groups;
@property (weak) id target;
@property (strong) NSArray<DockPane *> *panes;
@property (strong) NSArray<NSButton *> *tabs;
@property (strong) NSScrollView *playerScroll;
@property (strong) ScreenView *playerView;
@property NSSize page;
@property NSInteger zoomSteps;
@property (strong) NSButton *zoomReset, *zoomMinus, *zoomPlus, *mini;
@property (strong) NSArray<NSButton *> *transport;
@property (strong) SongNotice *notice;
@property (strong) NSTextField *noticeTitle, *noticeDetail;
@property (strong) NoticeButton *noticeAction, *noticeDismiss;
@property (copy) void (^actionHandler)(void), (^dismissHandler)(void);
@property BOOL busy;
@property NSRect beforeExpansion, afterExpansion;
@end

@implementation PlayerWorkspace
- (void)drawRect:(NSRect)dirty {
    [PlayerBackground() setFill];
    NSRectFill(self.bounds);
}
- (instancetype)initWithFrame:(NSRect)frame target:(id)target {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.target = target;
    self.playerScroll = [self scrollView];
    self.playerScroll.documentView = [[FlippedView alloc] initWithFrame:self.bounds];
    [self addSubview:self.playerScroll];
    WindowGrip *move = [[WindowGrip alloc] initWithFrame:NSMakeRect(7,6,30,30)];
    move.toolTip = @"Drag to move Pilnigs Mp3 Player";
    [self addSubview:move];
    NSMutableArray *tabs = [NSMutableArray array], *panes = [NSMutableArray array];
    self.groups = @[[DockGroup new],[DockGroup new],[DockGroup new],[DockGroup new]];
    for (NSInteger e = 0; e < 4; e++) {
        DockGroup *group = self.groups[e];
        group.horizontal = e == DockTop || e == DockBottom;
        group.size = group.horizontal ? 352 : (e == DockLeft ? 510 : 560);
        group.panes = [NSMutableArray array];
    }
    NSArray *titles = @[@"Library", @"Audio Editor", @"Audio Effects"];
    for (NSInteger i = 0; i < PanelCount; i++) {
        NSButton *tab = [self button:titles[i] action:@selector(toggleTab:)];
        [tab setButtonType:NSButtonTypePushOnPushOff];
        tab.tag = i;
        [tabs addObject:tab];
        DockPane *pane = [self paneWithTitle:titles[i] index:i];
        [panes addObject:pane];
    }
    self.tabs = tabs;
    self.panes = panes;
    [self restoreArrangement];
    self.zoomMinus = [self button:@"−" action:@selector(zoomOut:)];
    self.zoomMinus.toolTip = @"Smaller player buttons (⌘−)";
    self.zoomReset = [self button:@"100%" action:@selector(resetZoom:)];
    self.zoomReset.toolTip = @"Reset player size (⌘0)";
    self.zoomPlus = [self button:@"+" action:@selector(zoomIn:)];
    self.zoomPlus.toolTip = @"Larger player buttons (⌘+)";
    self.mini = [self button:@"Mini Player" action:@selector(showMiniPlayer:)];
    self.mini.target = target;
    NSMutableArray *transport = [NSMutableArray array];
    NSArray *actions = @[@"prev:",@"togglePlay:",@"stopPlayback:",@"next:"];
    for (NSInteger i=0; i<4; i++) {
        NSButton *button = [TransportButton buttonWithTitle:@[@"⏮",@"▶",@"■",@"⏭"][i]
                        target:target action:NSSelectorFromString(actions[i])];
        button.toolTip = @[@"Previous song (⌘←)",@"Play (Space)",@"Stop and return to the start",@"Next song (⌘→)"][i];
        button.accessibilityLabel = button.toolTip;
        button.refusesFirstResponder = YES;
        [self addSubview:button];
        [transport addObject:button];
    }
    self.transport = transport;
    self.notice = [SongNotice new];
    self.notice.hidden = YES;
    self.noticeTitle = MakeLabel(NSZeroRect,15,YES,NSColor.labelColor,NSTextAlignmentLeft);
    self.noticeTitle.lineBreakMode = NSLineBreakByTruncatingMiddle;
    self.noticeDetail = MakeLabel(NSZeroRect,13,NO,NSColor.labelColor,NSTextAlignmentLeft);
    self.noticeDetail.lineBreakMode = NSLineBreakByWordWrapping;
    self.noticeAction = [NoticeButton buttonWithTitle:@"" target:self action:@selector(resolveNotice:)];
    self.noticeDismiss = [NoticeButton buttonWithTitle:@"" target:self action:@selector(resolveNotice:)];
    self.noticeAction.bordered = self.noticeDismiss.bordered = NO;
    for (NSView *v in @[self.noticeTitle,self.noticeDetail,self.noticeAction,self.noticeDismiss])
        [self.notice addSubview:v];
    [self addSubview:self.notice];
    self.zoomSteps = MAX(-5, MIN(7, [NSUserDefaults.standardUserDefaults integerForKey:@"playerZoomSteps"]));
    return self;
}
- (NSButton *)button:(NSString *)title action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action];
    button.refusesFirstResponder = YES;
    [self addSubview:button];
    return button;
}
- (void)refreshTransport:(PlayerState *)state {
    self.transport[0].enabled = state.canGoBack;
    self.transport[1].enabled = state.hasSongs;
    NSString *symbol = state.playing ? @"⏸" : @"▶";
    if (![self.transport[1].title isEqual:symbol]) {
        self.transport[1].title = symbol;
        self.transport[1].accessibilityLabel = self.transport[1].toolTip = state.playing ? @"Pause (Space)" : @"Play (Space)";
    }
    self.transport[2].enabled = state.loaded;
    self.transport[3].enabled = state.canGoForward;
}
- (void)setSongActionsBusy:(BOOL)busy {
    self.busy = busy;
    for (DockPane *pane in self.panes) pane.content.actionsBusy = busy;
}
- (void)showNotice:(PlayerNoticeStyle)style title:(NSString *)title detail:(NSString *)detail
       actionTitle:(NSString *)actionTitle action:(void (^)(void))action
      dismissTitle:(NSString *)dismissTitle dismiss:(void (^)(void))dismiss {
    self.noticeTitle.toolTip = self.noticeTitle.stringValue = title;
    self.noticeDetail.toolTip = self.noticeDetail.stringValue = detail ?: @"";
    self.noticeAction.primarySave = style == NoticeConfirmUpdate;
    self.noticeAction.image = self.noticeAction.primarySave ? SaveIcon(YES) : nil;
    self.noticeDismiss.image = style == NoticeComplete || style == NoticeMessage ? CheckIcon() : nil;
    self.noticeAction.title = actionTitle ?: @"";
    self.noticeAction.hidden = !actionTitle;
    self.noticeDismiss.title = dismissTitle ?: @"";
    self.noticeDismiss.hidden = !dismissTitle;
    self.noticeAction.accessibilityLabel = actionTitle;
    self.noticeDismiss.accessibilityLabel = dismissTitle;
    self.actionHandler = action;
    self.dismissHandler = dismiss;
    [self positionNotice];
    self.notice.hidden = NO;
    NSAccessibilityPostNotificationWithUserInfo(self, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey:title, NSAccessibilityPriorityKey:@(NSAccessibilityPriorityHigh)});
}
- (void)resolveNotice:(NSButton *)sender {
    void (^handler)(void) = sender == self.noticeAction ? self.actionHandler : self.dismissHandler;
    self.notice.hidden = YES;
    self.actionHandler = self.dismissHandler = nil;
    if (handler) handler();
}
// Float below the transport bar without moving the editor, waveform or dividers.
- (void)positionNotice {
    CGFloat w = MIN(860,NSWidth(self.bounds));
    BOOL hasButtons = !self.noticeAction.hidden || !self.noticeDismiss.hidden;
    BOOL two = !self.noticeAction.hidden && !self.noticeDismiss.hidden;
    CGFloat textWidth = w-60-(hasButtons ? 174 : 0);
    CGFloat detailHeight = self.noticeDetail.stringValue.length ?
        MIN(140,ceil([self.noticeDetail.cell cellSizeForBounds:NSMakeRect(0,0,textWidth,CGFLOAT_MAX)].height)+2) : 0;
    CGFloat body = MAX(two ? 72 : 38,24+detailHeight);
    self.notice.frame = NSMakeRect(floor((NSWidth(self.bounds)-w)/2),barHeight-3,w,body+48);
    CGFloat top = 24+floor((body-24-detailHeight)/2);
    self.noticeTitle.frame = NSMakeRect(28,top,textWidth,21);
    self.noticeDetail.frame = NSMakeRect(28,top+24,textWidth,detailHeight);
    // Keep the main choice above the alternative in either state.
    CGFloat y = 24+floor((body-(two ? 72 : 32))/2);
    BOOL saveFirst = self.noticeAction.primarySave;
    self.noticeAction.frame = NSMakeRect(w-182,y+(two && !saveFirst ? 40 : 0),154,32);
    self.noticeDismiss.frame = NSMakeRect(w-182,y+(two && saveFirst ? 40 : 0),154,32);
}
- (void)arrangeToolbar {
    CGFloat w = NSWidth(self.bounds);
    BOOL small = w < 790;
    CGFloat x = 40;
    NSArray *titles = small ? @[@"Library",@"Editor",@"Effects"] : @[@"Library",@"Audio Editor",@"Audio Effects"];
    for (NSInteger i=0; i<3; i++) {
        NSButton *tab = self.tabs[i];
        tab.title = titles[i];
        CGFloat width = small ? (i==1 ? 62 : 72) : (i==0 ? 78 : 110);
        tab.frame = NSMakeRect(x,6,width,30);
        x += width + 2;
    }
    x += small ? 2 : 8;
    self.zoomMinus.frame = NSMakeRect(x,6,34,30);
    self.zoomReset.frame = NSMakeRect(x+34,6,62,30);
    self.zoomPlus.frame = NSMakeRect(x+96,6,34,30);
    self.mini.title = small ? @"Mini" : @"Mini Player";
    self.mini.frame = NSMakeRect(x+134,6,small ? 56 : 102,30);
    CGFloat width = small ? 39 : 46;
    for (NSInteger i=0; i<4; i++) self.transport[i].frame = NSMakeRect(w-6-width*(4-i),6,width,30);
    if (!self.notice.hidden) [self positionNotice];
}
- (NSScrollView *)scrollView {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = scroll.hasHorizontalScroller = YES;
    scroll.autohidesScrollers = YES;
    return scroll;
}
- (DockPane *)paneWithTitle:(NSString *)name index:(NSInteger)i {
    DockPane *pane = [[DockPane alloc] initWithFrame:NSZeroRect];
    pane.hidden = YES;
    pane.edge = i == PanelLibrary ? DockLeft : i == PanelEditor ? DockBottom : DockRight;
    pane.weight = 1;
    [self.groups[pane.edge].panes addObject:pane];
    pane.ordering = [NSSegmentedControl segmentedControlWithLabels:@[@"↑",@"↓",@"⇆"]
                          trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reorder:)];
    pane.ordering.tag = i;
    pane.ordering.selectedSegment = -1;
    for (NSInteger j=0;j<3;j++) [pane.ordering setWidth:24 forSegment:j];
    [pane.ordering setToolTip:@"Move earlier" forSegment:0];
    [pane.ordering setToolTip:@"Move later" forSegment:1];
    [pane addSubview:pane.ordering];
    pane.title = MakeLabel(NSZeroRect,13,YES,NSColor.labelColor,NSTextAlignmentLeft);
    pane.title.stringValue = name;
    pane.title.lineBreakMode = NSLineBreakByTruncatingTail;
    [pane addSubview:pane.title];
    NSMutableArray *icons = [NSMutableArray array];
    for (NSInteger j=0; j<4; j++) {
        NSImage *icon = [NSImage imageWithSize:NSMakeSize(16,14) flipped:YES drawingHandler:^BOOL(NSRect rect) {
            [NSColor.blackColor set];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(.5,1.5,15,11) xRadius:1.5 yRadius:1.5] stroke];
            NSRect bars[] = {NSMakeRect(2,3,4,8),NSMakeRect(2,3,12,3),NSMakeRect(10,3,4,8),NSMakeRect(2,8,12,3)};
            NSRectFill(bars[j]);
            return YES;
        }];
        icon.template = YES;
        icon.accessibilityDescription = @[@"Dock left",@"Dock above",@"Dock right",@"Dock below"][j];
        [icons addObject:icon];
    }
    pane.positions = [NSSegmentedControl segmentedControlWithImages:icons
                         trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(dock:)];
    pane.positions.tag = i;
    pane.positions.selectedSegment = pane.edge;
    for (NSInteger j = 0; j < 4; j++) {
        [pane.positions setWidth:25 forSegment:j];
        [pane.positions setToolTip:@[@"Dock left",@"Dock above",@"Dock right",@"Dock below"][j] forSegment:j];
    }
    [pane addSubview:pane.positions];
    pane.closeButton = [NSButton buttonWithTitle:@"×" target:self action:@selector(closePanel:)];
    pane.closeButton.font = [NSFont systemFontOfSize:18];
    pane.closeButton.bordered = NO;
    pane.closeButton.toolTip = [@"Close " stringByAppendingString:name];
    pane.closeButton.tag = i;
    [pane addSubview:pane.closeButton];
    pane.compactMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    pane.compactMenu.toolTip = name;
    pane.compactMenu.menu.autoenablesItems = NO;
    [pane.compactMenu addItemWithTitle:name];
    for (NSString *label in @[@"Dock left",@"Dock above",@"Dock right",@"Dock below",
                               @"Move earlier",@"Move later",@"Change arrangement"]) {
        NSMenuItem *item = [pane.compactMenu.menu addItemWithTitle:label action:@selector(compactAction:) keyEquivalent:@""];
        item.tag = i;
        item.target = self;
    }
    [pane addSubview:pane.compactMenu];
    pane.scroll = [self scrollView];
    [pane addSubview:pane.scroll];
    pane.divider = [[PanelDivider alloc] initWithFrame:NSZeroRect];
    pane.divider.hidden = YES;
    pane.divider.toolTip = [@"Drag to resize " stringByAppendingString:name];
    __weak PlayerWorkspace *weakSelf = self;
    pane.divider.resize = ^(CGFloat delta) { [weakSelf resizePanel:i delta:delta]; };
    [self addSubview:pane];
    [self addSubview:pane.divider];
    pane.innerDivider = [[PanelDivider alloc] initWithFrame:NSZeroRect];
    pane.innerDivider.hidden = YES;
    pane.innerDivider.toolTip = @"Drag to resize neighbouring panels";
    pane.innerDivider.resize = ^(CGFloat delta) { [weakSelf resizeNeighbours:i delta:delta]; };
    [self addSubview:pane.innerDivider];
    return pane;
}
- (void)setPlayerView:(ScreenView *)view pageSize:(NSSize)page {
    [self.playerView removeFromSuperview];
    self.page = page;
    self.playerView = view;
    [self.playerScroll.documentView addSubview:view];
    [self arrange];
}
- (void)toggleTab:(NSButton *)button {
    if ([self isOpen:button.tag]) { [self closePanel:button]; return; }
    SEL actions[] = {@selector(showLibrary:), @selector(showEditor:), @selector(showEffects:)};
    [NSApp sendAction:actions[button.tag] to:self.target from:button];
}
- (BOOL)isOpen:(PlayerPanel)i { return !self.panes[i].hidden; }
- (BOOL)containsResponder:(NSResponder *)r inPanel:(PlayerPanel)i {
    return [self isOpen:i] && [r isKindOfClass:NSView.class] && [(NSView *)r isDescendantOf:self.panes[i]];
}
- (void)showPanel:(PlayerPanel)i content:(DockContent *)content {
    DockPane *pane = self.panes[i];
    [self.window makeFirstResponder:nil];
    if (!pane.hidden) return;
    if (!pane.content) {
        pane.content = content;
        content.actionsBusy = self.busy;
        pane.scroll.documentView = content;
        if (content.songActions) [pane addSubview:content.songActions];
    }
    self.tabs[i].state = NSControlStateValueOn;
    BOOL newEdge = [self visiblePanes:pane.edge].count == 0;
    pane.hidden = NO;
    NSRect old = self.window.frame, room = self.window.screen.visibleFrame;
    if (!NSEqualRects(old,self.afterExpansion)) self.beforeExpansion = old;
    if (newEdge && !(self.window.styleMask & NSWindowStyleMaskFullScreen) && !NSIsEmptyRect(room)) {
        NSRect f = old;
        BOOL side = pane.edge == DockLeft || pane.edge == DockRight;
        CGFloat extent = self.groups[pane.edge].size * NSWidth(self.frame) / MAX(1,NSWidth(self.bounds));
        f.size.width = MIN(NSWidth(room), NSWidth(old) + (side ? extent : 0));
        f.size.height = MIN(NSHeight(room), NSHeight(old) + (side ? 0 : extent));
        f.origin.x = MAX(NSMinX(room), MIN(NSMaxX(room)-NSWidth(f), NSMidX(old)-NSWidth(f)/2));
        f.origin.y = MAX(NSMinY(room), NSMaxY(old)-NSHeight(f));
        [self.window setFrame:NSIntegralRect(f) display:YES];
    }
    self.afterExpansion = self.window.frame;
    [self arrange];
}
- (void)closePanel:(NSButton *)button {
    DockPane *pane = self.panes[button.tag];
    if (pane.hidden) return;
    [self.window makeFirstResponder:nil];
    self.tabs[button.tag].state = NSControlStateValueOff;
    pane.hidden = YES;
    if (pane.content.onHide) pane.content.onHide();
    for (DockPane *p in self.panes) if (!p.hidden) { [self arrange]; return; }
    if (NSEqualRects(self.window.frame,self.afterExpansion) && !NSIsEmptyRect(self.beforeExpansion)
        && !(self.window.styleMask & NSWindowStyleMaskFullScreen))
        [self.window setFrame:self.beforeExpansion display:YES];
    self.afterExpansion = NSZeroRect;
    [self arrange];
}
- (void)closePanels { for (NSButton *button in self.tabs) [self closePanel:button]; }
- (NSArray<DockPane *> *)visiblePanes:(DockEdge)edge {
    NSMutableArray *visible = [NSMutableArray array];
    for (DockPane *pane in self.groups[edge].panes) if (!pane.hidden) [visible addObject:pane];
    return visible;
}
// Store placement independently of which panels are currently open.
- (void)saveArrangement {
    NSMutableArray *edges = [NSMutableArray array];
    for (DockGroup *g in self.groups) {
        NSMutableArray *items = [NSMutableArray array];
        for (DockPane *p in g.panes) [items addObject:@[@(p.positions.tag),@(p.weight)]];
        [edges addObject:@{@"size":@(g.size),@"horizontal":@(g.horizontal),@"items":items}];
    }
    [NSUserDefaults.standardUserDefaults setObject:edges forKey:@"panelArrangement"];
}
- (void)restoreArrangement {
    NSArray *edges = [NSUserDefaults.standardUserDefaults arrayForKey:@"panelArrangement"];
    if (edges.count != self.groups.count) return;
    NSMutableIndexSet *seen = [NSMutableIndexSet indexSet];
    for (NSDictionary *entry in edges) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"items"] isKindOfClass:NSArray.class]) return;
        for (NSArray *item in entry[@"items"]) {
            if (![item isKindOfClass:NSArray.class] || item.count!=2 ||
                ![item[0] isKindOfClass:NSNumber.class] || ![item[1] isKindOfClass:NSNumber.class]) return;
            NSUInteger i = [item[0] unsignedIntegerValue];
            if (i>=PanelCount || [seen containsIndex:i]) return;
            [seen addIndex:i];
        }
    }
    if (seen.count!=PanelCount) return;
    for (NSInteger e=0;e<4;e++) {
        DockGroup *g = self.groups[e];
        [g.panes removeAllObjects];
        g.horizontal = [edges[e][@"horizontal"] boolValue];
        g.size = MAX(120,[edges[e][@"size"] doubleValue]);
        for (NSArray *item in edges[e][@"items"]) {
            DockPane *p = self.panes[[item[0] integerValue]];
            p.edge = e;
            p.positions.selectedSegment = e;
            p.weight = MAX(.01,[item[1] doubleValue]);
            [g.panes addObject:p];
        }
    }
}
- (void)compactAction:(NSMenuItem *)item {
    DockPane *pane = self.panes[item.tag];
    NSInteger action = [item.menu indexOfItem:item]-1;
    if (action < 4) {
        pane.positions.selectedSegment = action;
        [self dock:pane.positions];
    } else {
        pane.ordering.selectedSegment = action-4;
        [self reorder:pane.ordering];
    }
}
- (void)dock:(NSSegmentedControl *)sender {
    DockPane *pane = self.panes[sender.tag];
    if (sender.selectedSegment == pane.edge) return;
    [self.groups[pane.edge].panes removeObject:pane];
    pane.edge = sender.selectedSegment;
    pane.weight = 1;
    [self.groups[pane.edge].panes addObject:pane];
    [self saveArrangement];
    [self arrange];
}
- (void)reorder:(NSSegmentedControl *)sender {
    DockPane *pane = self.panes[sender.tag];
    DockGroup *group = self.groups[pane.edge];
    NSArray *visible = [self visiblePanes:pane.edge];
    NSInteger action = sender.selectedSegment;
    sender.selectedSegment = -1;
    if (action == 2) {
        group.horizontal = !group.horizontal;
        if (group.horizontal && (pane.edge == DockLeft || pane.edge == DockRight))
            group.size = MAX(group.size,MIN(NSWidth(self.bounds)*.66,430*visible.count));
    } else {
        NSInteger dest = (NSInteger)[visible indexOfObject:pane] + (action == 0 ? -1 : 1);
        if (dest < 0 || dest >= (NSInteger)visible.count) return;
        [group.panes exchangeObjectAtIndex:[group.panes indexOfObject:pane]
                         withObjectAtIndex:[group.panes indexOfObject:visible[dest]]];
    }
    [self saveArrangement];
    [self arrange];
}
- (void)resizeNeighbours:(NSInteger)i delta:(CGFloat)delta {
    DockPane *pane = self.panes[i];
    DockGroup *group = self.groups[pane.edge];
    NSArray<DockPane *> *row = [self visiblePanes:pane.edge];
    NSUInteger next = [row indexOfObject:pane] + 1;
    if (next >= row.count) return;
    CGFloat sum = 0;
    for (DockPane *p in row) {
        p.weight = group.horizontal ? NSWidth(p.frame) : NSHeight(p.frame);
        sum += p.weight;
    }
    CGFloat minimum = MIN(group.horizontal ? 242 : 98, floor(sum/row.count*.78));
    delta = MAX(minimum-pane.weight,MIN(row[next].weight-minimum,delta));
    pane.weight += delta;
    row[next].weight -= delta;
    for (DockPane *p in row) p.weight *= row.count / sum;
    [self saveArrangement];
    [self arrange];
}
- (void)resizePanel:(NSInteger)i delta:(CGFloat)delta {
    DockPane *pane = self.panes[i];
    if (pane.edge == DockBottom || pane.edge == DockRight) delta = -delta;
    BOOL side = pane.divider.vertical;
    CGFloat current = 0;
    // The full group extent is the distance from the outer edge to the divider.
    switch (pane.edge) {
        case DockLeft: current = NSMinX(pane.divider.frame); break;
        case DockRight: current = NSWidth(self.bounds)-NSMaxX(pane.divider.frame); break;
        case DockTop: current = NSMinY(pane.divider.frame)-barHeight; break;
        case DockBottom: current = NSHeight(self.bounds)-NSMaxY(pane.divider.frame); break;
    }
    DockEdge opposite = (pane.edge+2)%4;
    CGFloat length = side ? NSWidth(self.bounds) : NSHeight(self.bounds)-barHeight;
    BOOL paired = [self visiblePanes:opposite].count > 0;
    CGFloat available = length - grip*(paired ? 2 : 1) - MIN(side ? 370 : 245,length*.35);
    CGFloat minimum = MIN(side ? 246 : 145,floor(available/(paired ? 2 : 1)));
    CGFloat size = MAX(minimum,MIN(current+delta,available-(paired ? minimum : 0)));
    self.groups[pane.edge].size = size;
    if (paired) self.groups[opposite].size = MIN(self.groups[opposite].size,available-size);
    [self saveArrangement];
    [self arrange];
}
- (void)placeEdge:(DockEdge)edge inRect:(NSRect)room divider:(NSRect)divider {
    DockGroup *group = self.groups[edge];
    NSArray<DockPane *> *row = [self visiblePanes:edge];
    BOOL horizontal = group.horizontal;
    PanelDivider *outer = row.firstObject.divider;
    outer.vertical = edge == DockLeft || edge == DockRight;
    outer.frame = divider;
    outer.hidden = NO;
    CGFloat length = (horizontal ? NSWidth(room) : NSHeight(room)) - grip*(row.count-1);
    CGFloat minimum = MIN(horizontal ? 242 : 98, floor(length/row.count*.78));
    CGFloat sum = 0;
    for (DockPane *p in row) sum += p.weight;
    for (NSUInteger j=0;j<row.count;j++) {
        DockPane *pane = row[j];
        BOOL last = j+1 == row.count;
        pane.ordering.hidden = row.count == 1;
        [pane.compactMenu itemAtIndex:5].enabled = j>0;
        [pane.compactMenu itemAtIndex:6].enabled = !last;
        [pane.compactMenu itemAtIndex:7].enabled = row.count > 1;
        [pane.compactMenu itemAtIndex:7].title = horizontal ? @"Stack vertically" : @"Arrange side by side";
        [pane.ordering setLabel:horizontal ? @"←" : @"↑" forSegment:0];
        [pane.ordering setLabel:horizontal ? @"→" : @"↓" forSegment:1];
        [pane.ordering setLabel:horizontal ? @"⇅" : @"⇆" forSegment:2];
        [pane.ordering setToolTip:horizontal ? @"Stack vertically" : @"Arrange side by side" forSegment:2];
        [pane.ordering setEnabled:j>0 forSegment:0];
        [pane.ordering setEnabled:!last forSegment:1];
        NSRect rect = room;
        if (!last) {
            NSRectEdge cut = horizontal ? NSMinXEdge : NSMinYEdge;
            CGFloat size = MAX(minimum,MIN(round(length*pane.weight/sum),length-minimum*(row.count-j-1)));
            NSDivideRect(room,&rect,&room,size,cut);
            NSRect handle;
            NSDivideRect(room,&handle,&room,grip,cut);
            pane.innerDivider.vertical = horizontal;
            pane.innerDivider.frame = handle;
            pane.innerDivider.hidden = NO;
            length -= size;
            sum -= pane.weight;
        }
        BOOL sameSize = NSEqualSizes(pane.frame.size,rect.size);
        pane.frame = rect;
        if (sameSize) [pane resizeSubviewsWithOldSize:rect.size];
    }
}
- (void)setFrameSize:(NSSize)size {
    // AppKit can preserve an existing bounds transform after the resize callback.
    [super setFrameSize:size];
    [self arrange];
}
- (void)resizeSubviewsWithOldSize:(NSSize)old { [self arrange]; }
- (void)arrange {
    if (!self.playerView) return;
    // Work in points so Retina backing pixels never trigger a second zoom.
    NSSize size = self.frame.size;
    NSSize display = self.window.screen.frame.size;
    CGFloat displayScale = MIN(display.width / 1920, display.height / 1200);
    CGFloat windowScale = MIN(size.width / 1800, size.height / 1080);
    // Reserve room for the default player and each open dock before magnifying.
    CGFloat neededWidth = 980, neededHeight = 712;
    for (DockEdge edge = DockLeft; edge <= DockBottom; edge++) {
        if (![self visiblePanes:edge].count) continue;
        if (edge == DockLeft || edge == DockRight) neededWidth += self.groups[edge].size + grip;
        else neededHeight += self.groups[edge].size + grip;
    }
    CGFloat capacity = MIN(size.width / neededWidth, size.height / neededHeight);
    CGFloat uiScale = MIN(2, MAX(1, MAX(windowScale, MIN(displayScale, capacity))));
    NSSize logical = NSMakeSize(size.width / uiScale, size.height / uiScale);
    if (!NSEqualSizes(self.bounds.size, logical)) [self setBoundsSize:logical];
    [self arrangeToolbar];
    NSRect room = NSMakeRect(0,barHeight,NSWidth(self.bounds),MAX(0,NSHeight(self.bounds)-barHeight));
    for (DockPane *pane in self.panes) {
        NSArray *visible = [self visiblePanes:pane.edge];
        pane.divider.hidden = visible.firstObject != pane;
        pane.innerDivider.hidden = pane.hidden || visible.lastObject == pane;
    }
    for (int axis = 0; axis < 2; axis++) {
        BOOL side = axis == 1;
        DockEdge first = side ? DockLeft : DockTop, last = side ? DockRight : DockBottom;
        CGFloat length = side ? NSWidth(room) : NSHeight(room);
        NSInteger count = ([self visiblePanes:first].count > 0) + ([self visiblePanes:last].count > 0);
        if (!count) continue;
        CGFloat available = length - grip*count - MIN(side ? 370 : 245,length*.35);
        CGFloat minimum = MIN(side ? 246 : 145, floor(available/count));
        for (DockEdge edge = first; edge <= last; edge += 2) {
            if (![self visiblePanes:edge].count) continue;
            CGFloat size = MAX(minimum,MIN(self.groups[edge].size,available-minimum*(count-1)));
            if (count == 2 && size + self.groups[last].size > available)
                size = MAX(minimum,MIN(size,round(available*size/(size+self.groups[last].size))));
            NSRect panel, divider;
            NSRectEdge edges[] = {NSMinXEdge, NSMinYEdge, NSMaxXEdge, NSMaxYEdge};
            NSDivideRect(room,&panel,&room,size,edges[edge]);
            NSDivideRect(room,&divider,&room,grip,edges[edge]);
            [self placeEdge:edge inRect:panel divider:divider];
            available -= size;
            count--;
        }
    }
    self.playerScroll.frame = room;
    [self fitPlayer];
}
- (void)fitPlayer {
    CGFloat zoom = pow(1.12,self.zoomSteps);
    NSView *doc = self.playerScroll.documentView;
    NSSize area = self.playerScroll.frame.size;
    CGFloat fit = MIN(area.width/self.page.width,area.height/self.page.height);
    // Avoid shrinking a 980-point player to a few hundred points when docks open.
    // The existing scroll view keeps every control reachable, including custom layouts.
    CGFloat base = MAX(.68, fit);
    CGFloat scale = MAX(.65, base * zoom);
    self.zoomReset.title = [NSString stringWithFormat:@"%.0f%%",100 * scale / base];
    self.zoomMinus.enabled = scale > .65 && self.zoomSteps > -5;
    self.zoomPlus.enabled = self.zoomSteps < 7;
    NSSize scaled = NSMakeSize(self.page.width*scale,self.page.height*scale);
    // Account for legacy scrollbars on Macs configured to always show them.
    CGFloat bar = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:self.playerScroll.scrollerStyle];
    if (self.playerScroll.scrollerStyle == NSScrollerStyleLegacy) {
        if (round(scaled.height) > area.height) area.width -= bar;
        if (round(scaled.width) > area.width) area.height -= bar;
    }
    doc.frame = NSMakeRect(0,0,MAX(area.width,ceil(scaled.width)),MAX(area.height,ceil(scaled.height)));
    self.playerView.frame = NSMakeRect(floor((NSWidth(doc.frame)-scaled.width)/2),floor((NSHeight(doc.frame)-scaled.height)/2),
                                       scaled.width,scaled.height);
    self.playerView.bounds = (NSRect){NSZeroPoint,self.page};
}
- (void)adjustZoom:(NSInteger)steps {
    if (steps < 0 && !self.zoomMinus.enabled) return;
    if (steps > 0 && self.zoomSteps < 0 && !self.zoomMinus.enabled) {
        // A smaller viewport may have clamped several zoom steps to the same size.
        NSSize room = self.playerScroll.frame.size;
        CGFloat base = MAX(.68, MIN(room.width/self.page.width, room.height/self.page.height));
        self.zoomSteps = MAX(self.zoomSteps, (NSInteger)floor(log(.65/base)/log(1.12)));
    }
    self.zoomSteps = steps ? MAX(-5,MIN(7,self.zoomSteps+steps)) : 0;
    [NSUserDefaults.standardUserDefaults setInteger:self.zoomSteps forKey:@"playerZoomSteps"];
    [self fitPlayer];
}
- (void)zoomIn:(id)sender { [self adjustZoom:1]; }
- (void)zoomOut:(id)sender { [self adjustZoom:-1]; }
- (void)resetZoom:(id)sender { [self adjustZoom:0]; }
@end
