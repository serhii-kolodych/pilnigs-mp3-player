#import "Support.h"
#import "EffectsWindowController.h"

static void PumpEvents(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:end];
    }
}

// Render native AppKit controls directly. Higher density is useful for article screenshots.
static void Capture(NSView *view, NSURL *directory, NSString *name) {
    if (!directory) return;
    [view layoutSubtreeIfNeeded];
    PumpEvents(.25);
    NSSize size = view.bounds.size;
    double density = MIN(4, MAX(2, [NSProcessInfo.processInfo.environment[@"PILNIGS_CAPTURE_SCALE"] doubleValue]));
    NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:round(size.width*density) pixelsHigh:round(size.height*density) bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bytesPerRow:0 bitsPerPixel:0];
    image.size = size;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
    NSURL *url = [directory URLByAppendingPathComponent:name];
    Check([[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:url atomically:YES]);
}

static void CheckLayout(PlayerWorkspace *workspace, ScreenView *screen) {
    NSScrollView *scroll = screen.enclosingScrollView;
    Check(NSContainsRect(workspace.bounds, scroll.frame));
    Check(NSWidth(scroll.frame) > 0 && NSHeight(scroll.frame) > 0);
    Check(NSWidth(screen.frame) >= NSWidth(screen.bounds) * .65 - .01);
    Check(NSContainsRect([scroll.documentView bounds], screen.frame));
    for (NSView *a in workspace.subviews) {
        if (a.hidden || ![a isKindOfClass:NSButton.class]) continue;
        Check(NSContainsRect(workspace.bounds, a.frame));
        for (NSView *b in workspace.subviews) {
            if (a != b && !b.hidden && [b isKindOfClass:NSButton.class])
                Check(!NSIntersectsRect(a.frame, b.frame));
        }
    }
}

void TestWorkspace(PlayerController *player, LibraryWindowController *library,
                   HistoryManager *history, NSURL *captures) {
    ScreenLayout *page = ScreenLayout.originalLayout;
    Check([page isEqualToLayout:[ScreenLayout layoutFromJSON:page.JSON]]);
    Check(![ScreenLayout layoutFromJSON:@"invalid"]);
    ScreenLayout *copy = page.copy;
    copy.items.firstObject.frame = NSMakeRect(-30, -20, 1, 1);
    [copy fitItem:copy.items.firstObject];
    Check(NSContainsRect((NSRect){NSZeroPoint, page.pageSize}, copy.items.firstObject.frame));
    Check(![copy isEqualToLayout:page]);
    NSRect rect = NSMakeRect(0,0,1100,740);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:rect styleMask:NSWindowStyleMaskBorderless
        backing:NSBackingStoreBuffered defer:NO];
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    PlayerWorkspace *workspace = [[PlayerWorkspace alloc] initWithFrame:rect target:nil];
    [window.contentView addSubview:workspace];
    ScreenView *screen = [[ScreenView alloc] initWithScreen:page target:nil];
    [screen refresh:player.state];
    [workspace setPlayerView:screen pageSize:page.pageSize];
    [workspace refreshTransport:player.state];
    [workspace adjustZoom:0];
    Capture(workspace, captures, @"player.png");
    [library show];
    [workspace showPanel:PanelLibrary content:library.panel];
    [window setContentSize:NSMakeSize(1200,650)];
    [workspace setFrameSize:NSMakeSize(1200,650)];
    PumpEvents(.3);
    Check([workspace isOpen:PanelLibrary]);
    Capture(workspace, captures, @"overview.png");
    [workspace closePanels];
    Check(![workspace isOpen:PanelLibrary]);
    AudioEditorWindowController *editor = [[AudioEditorWindowController alloc] initWithPlayer:player history:history];
    editor.workspace = workspace;
    [editor loadSongURL:player.currentSong];
    [workspace showPanel:PanelEditor content:editor.panel];
    [window setContentSize:NSMakeSize(940,850)];
    [workspace setFrameSize:NSMakeSize(940,850)];
    WaveformView *wave = [editor valueForKey:@"waveformView"];
    for (int i = 0; i < 100 && !wave.waveform; i++) PumpEvents(.05);
    Check(wave.waveform);
    wave.playheadTime = 2;
    [editor setStartPoint:nil];
    wave.playheadTime = 10;
    [editor setEndPoint:nil];
    Check(wave.selectionStart == 2 && wave.selectionEnd == 10);
    [editor zoomIn:nil];
    Check(wave.zoomLevel > 1);
    [editor zoomOut:nil];
    Check(wave.zoomLevel == 1);
    Capture(workspace, captures, @"editor.png");
    [editor trimSelection:nil];
    Check(fabs(wave.waveform.duration - 8) < .01);
    [editor undoEdit:nil];
    Check(fabs(wave.waveform.duration - 12) < .01);
    [workspace showPanel:PanelLibrary content:library.panel];
    EffectsWindowController *effects = [[EffectsWindowController alloc] initWithSound:[player valueForKey:@"sound"] player:player];
    [effects show];
    [workspace showPanel:PanelEffects content:effects.panel];
    Check([workspace isOpen:PanelEffects]);
    for (NSNumber *width in @[@610,@789,@790,@1024,@1280,@1440,@1920,@2560,@3840]) {
        [workspace setFrameSize:NSMakeSize(width.doubleValue, round(width.doubleValue * .625) + 10)];
        Check(NSWidth(workspace.bounds) <= 1920);
        CheckLayout(workspace, screen);
        CGFloat initial = NSWidth(screen.frame);
        [workspace adjustZoom:2];
        Check(NSWidth(screen.frame) > initial);
        [workspace adjustZoom:-7];
        CheckLayout(workspace, screen);
        CGFloat small = NSWidth(screen.frame);
        [workspace adjustZoom:1];
        Check(NSWidth(screen.frame) > small);
        [workspace adjustZoom:0];
        Check(fabs(NSWidth(screen.frame) - initial) < .1);
    }
    Check(NSWidth(workspace.frame) / NSWidth(workspace.bounds) > 1.5);
    if (captures) {
        [window setContentSize:NSMakeSize(3840,2350)];
        [workspace setFrameSize:NSMakeSize(3840,2350)];
        Capture(workspace, captures, @"large.png");
        [window setContentSize:NSMakeSize(1800,1200)];
        [workspace setFrameSize:NSMakeSize(1800,1200)];
        Capture(workspace, captures, @"workspace-wide.png");
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        Capture(workspace, captures, @"workspace-dark.png");
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        NSArray *panes = [workspace valueForKey:@"panes"];
        for (NSInteger index = 0; index < PanelCount; index++) {
            NSSegmentedControl *positions = [panes[index] valueForKey:@"positions"];
            positions.selectedSegment = 3;
            [NSApp sendAction:NSSelectorFromString(@"dock:") to:workspace from:positions];
        }
        NSArray *groups = [workspace valueForKey:@"groups"];
        [groups[3] setValue:@NO forKey:@"horizontal"];
        [groups[3] setValue:@1750 forKey:@"size"];
        [window setContentSize:NSMakeSize(700,2450)];
        [workspace setFrameSize:NSMakeSize(700,2450)];
        Capture(workspace, captures, @"workspace-stacked.png");
    }
    [workspace setFrameSize:NSMakeSize(1024,700)];
    Check(NSEqualSizes(workspace.frame.size, workspace.bounds.size));
    [workspace closePanels];
    Check(![workspace isOpen:PanelEditor]);
}
