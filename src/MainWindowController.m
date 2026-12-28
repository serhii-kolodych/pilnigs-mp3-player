#import "MainWindowController.h"
#import "ScreenEditor.h"
#import "ScreenView.h"

#define kFixed (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
#define kResizable (kFixed | NSWindowStyleMaskResizable)

// A naming or file-management dialog may be open for a different track.
// Keep transport clicks available without allowing a second edit or file operation.
@interface PlaybackWindow : NSWindow
@end
@implementation PlaybackWindow
- (BOOL)worksWhenModal { return YES; }
- (BOOL)canBecomeKeyWindow { return !NSApp.modalWindow && [super canBecomeKeyWindow]; }
- (void)sendEvent:(NSEvent *)event {
    if (NSApp.modalWindow && NSApp.modalWindow != self) {
        if (event.type == NSEventTypeLeftMouseDown) {
            NSView *hit = [self.contentView hitTest:event.locationInWindow];
            if (![hit isKindOfClass:NSButton.class]) return;
            NSButton *button = (NSButton *)hit;
            NSString *action = NSStringFromSelector(button.action);
            if (button.enabled && [@[@"togglePlay:",@"prev:",@"next:",@"stopPlayback:",@"volumeUp:",@"volumeDown:"] containsObject:action])
                [button performClick:nil];
        }
        return;
    }
    [super sendEvent:event];
}
@end

@interface MainWindowController () <NSWindowDelegate, ScreenEditorDelegate, NSDraggingDestination>
@property (strong, readwrite) NSWindow *window;
@property (strong, readwrite) PlayerWorkspace *workspace;
@property (strong, readwrite) NSWindow *designWindow;
@property (strong) ScreenStore *store;
@property (weak) id target;
@property (strong) ScreenLayout *screen;   // the saved design
@property (strong) ScreenView *screenView;
@property (strong) ScreenEditor *editor;   // nil while not editing
@property (strong) PlayerState *lastState;
@end

@implementation MainWindowController

- (instancetype)initWithStore:(ScreenStore *)store target:(id)target {
    self = [super init];
    if (!self) return nil;
    self.store = store;
    self.target = target;
    self.screen = [store load];

    NSSize most = [NSWindow contentRectForFrameRect:NSScreen.mainScreen.visibleFrame styleMask:kResizable].size;
    NSSize page = self.screen.pageSize;
    CGFloat initialScale = MIN(2, MAX(1, MIN(most.width / 1920, most.height / 1200)));
    NSRect frame = NSMakeRect(0,0,MIN(most.width,MAX(610,page.width * initialScale)),
                             MIN(most.height,MAX(390,(page.height + 42) * initialScale)));
    self.window = [[PlaybackWindow alloc] initWithContentRect:frame styleMask:kResizable backing:NSBackingStoreBuffered defer:NO];
    self.window.contentMinSize = NSMakeSize(610,390);
    self.window.releasedWhenClosed = NO;
    self.window.delegate = self;
    self.window.title = @"Pilnigs Mp3 Player";
    self.window.backgroundColor = PlayerBackground();
    self.workspace = [[PlayerWorkspace alloc] initWithFrame:frame target:target];
    self.window.contentView = self.workspace;
    self.window.frameAutosaveName = @"EasyPlayerWorkspace";
    if (![self.window setFrameUsingName:@"EasyPlayerWorkspace"]) [self.window center];
    [self.window registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    [self showScreen];
    return self;
}

- (void)show {
    if (self.onShow) self.onShow();
    [self.window makeKeyAndOrderFront:nil];
}



- (void)refresh:(PlayerState *)state {
    self.lastState = state;
    [self.workspace refreshTransport:state];
    [self.screenView refresh:state];
}

// ---------------------------------------------------------------- what the window shows

- (NSRect)visibleFrame { return (self.window.screen ?: NSScreen.mainScreen).visibleFrame; }

- (void)showScreen {
    self.screenView = [[ScreenView alloc] initWithScreen:self.screen target:self.target];
    if (self.lastState) [self.screenView refresh:self.lastState];
    [self.workspace setPlayerView:self.screenView pageSize:self.screen.pageSize];
}

- (void)editScreen {
    if (self.designWindow) { [self.designWindow makeKeyAndOrderFront:nil]; return; }
    NSRect room = [self visibleFrame];
    NSSize most = [NSWindow contentRectForFrameRect:room styleMask:kResizable].size;
    NSSize want = [ScreenEditor sizeForPage:self.screen.pageSize], min = [ScreenEditor minSize];
    NSSize size = NSMakeSize(MAX(min.width, MIN(want.width, most.width)), MAX(min.height, MIN(want.height, most.height)));
    self.designWindow = [[NSWindow alloc] initWithContentRect:(NSRect){NSZeroPoint,size}
                                                  styleMask:kResizable backing:NSBackingStoreBuffered defer:NO];
    self.designWindow.releasedWhenClosed = NO;
    self.designWindow.title = @"Pilnigs Mp3 Player — Edit Screen";
    self.designWindow.delegate = self;
    self.designWindow.level = self.window.level;
    self.designWindow.contentMinSize = min;
    self.designWindow.backgroundColor = PlayerBackground();
    [self.designWindow center];
    self.designWindow.frameAutosaveName = @"ScreenDesigner";
    self.editor = [[ScreenEditor alloc] initWithFrame:(NSRect){NSZeroPoint,size} screen:[self.screen copy] maxPage:most];
    self.editor.delegate = self;
    self.editor.frame = self.designWindow.contentView.bounds;
    self.designWindow.contentView = self.editor;
    [self.designWindow makeKeyAndOrderFront:nil];
    [self.editor begin];
}

- (void)leaveEditor {
    [self.editor end];
    self.designWindow.delegate = nil;
    [self.designWindow close];
    self.designWindow = nil;
    self.editor = nil;
}

- (BOOL)save {
    NSString *problem = [self.store save:self.editor.screen];
    if (problem) {
        NSAlert *a = [NSAlert new];
        a.messageText = @"Your screen was not saved.";
        a.informativeText = problem;
        [a runModal];
        return NO;
    }
    self.screen = [self.editor.screen copy];
    [self showScreen];
    [self leaveEditor];
    return YES;
}

- (void)editorWantsToSave { [self save]; }
- (void)editorWantsToCancel { [self mayLeaveEditor]; }

- (BOOL)mayLeaveEditor {
    [self.editor commitFields];
    if (self.editor.edited) {
        NSAlert *a = [NSAlert new];
        a.messageText = @"Save the changes to your screen?";
        a.informativeText = @"Without saving, the screen stays as it was before.";
        [a addButtonWithTitle:@"Save"];
        [a addButtonWithTitle:@"Keep editing"];
        [a addButtonWithTitle:@"Don’t save"];
        NSModalResponse r = [a runModal];
        if (r == NSAlertFirstButtonReturn) return [self save];
        if (r != NSAlertThirdButtonReturn) return NO;
    }
    [self leaveEditor];
    return YES;
}

- (BOOL)mayClose { return !self.editor || [self mayLeaveEditor]; }

- (void)windowWillClose:(NSNotification *)n {
    if (n.object == self.window) dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}
- (BOOL)windowShouldClose:(NSWindow *)w {
    if (w == self.designWindow) { [self mayLeaveEditor]; return NO; }
    return [self mayClose];
}


- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    return NSDragOperationCopy;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSArray<NSURL *> *urls = [sender.draggingPasteboard readObjectsForClasses:@[NSURL.class]
                                                                      options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    if (urls.count > 0 && self.onDropFiles) {
        self.onDropFiles(urls);
        return YES;
    }
    return NO;
}

@end
