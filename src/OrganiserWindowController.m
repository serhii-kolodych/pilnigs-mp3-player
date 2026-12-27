#import "OrganiserWindowController.h"
#import "Controls.h"

@interface OrganiserRowViews : NSObject
@property NSInteger slot;
@property (strong) NSTextField *nameField;
@property (strong) NSPopUpButton *actionPopup;
@property (strong) NSTextField *folderLabel;
@property (strong) NSButton *chooseButton;
@property (strong) NSPopUpButton *playlistPopup;
@property (strong) NSPopUpButton *categoryPopup;
@property (strong) NSButton *applyButton;
@end
@implementation OrganiserRowViews
@end

// Draw the sorting progress directly so the fill always matches the current session.
@interface OrganiserProgressBar : NSView
@property (nonatomic) double doubleValue;
@end

@implementation OrganiserProgressBar
- (void)setDoubleValue:(double)value {
    double clamped = isfinite(value) ? MIN(100.0, MAX(0.0, value)) : 0.0;
    if (_doubleValue == clamped) return;
    _doubleValue = clamped;
    self.needsDisplay = YES;
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
}

- (void)drawRect:(NSRect)dirtyRect {
    CGFloat height = 8;
    NSRect track = NSMakeRect(NSMinX(self.bounds), NSMidY(self.bounds) - height / 2,
                              NSWidth(self.bounds), height);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:track xRadius:height / 2 yRadius:height / 2];
    [RGB(211, 211, 211) setFill];
    [path fill];
    if (self.doubleValue <= 0) return;

    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    NSRect fill = track;
    fill.size.width = NSWidth(track) * self.doubleValue / 100.0;
    [RGB(0, 122, 255) setFill];
    NSRectFill(fill);
    [NSGraphicsContext restoreGraphicsState];
}

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityProgressIndicatorRole; }
- (NSString *)accessibilityLabel { return @"Sorting progress"; }
- (id)accessibilityValue { return @(self.doubleValue); }
- (id)accessibilityMinValue { return @0; }
- (id)accessibilityMaxValue { return @100; }
@end

@interface OrganiserWindowController () <NSTextFieldDelegate>
@property (strong) DestinationManager *destinations;
@property (strong) SortSessionManager *sessions;
@property (strong) PlaylistManager *playlists;
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;

@property (strong) NSTextField *sessionTitleLabel, *sessionProgressLabel, *sessionDetailLabel;
@property (strong) OrganiserProgressBar *progressBar;
@property (strong) NSButton *autoPlayCheck, *resetSessionButton;
@property (strong) NSMutableArray<OrganiserRowViews *> *rows;
@property (copy) NSArray<Playlist *> *cachedPlaylists;
@end

@implementation OrganiserWindowController

- (instancetype)initWithDestinations:(DestinationManager *)destinations
                            sessions:(SortSessionManager *)sessions
                           playlists:(PlaylistManager *)playlists
                              player:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    self.destinations = destinations;
    self.sessions = sessions;
    self.playlists = playlists;
    self.player = player;
    self.rows = [NSMutableArray array];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refresh) name:DestinationsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:SortSessionDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:LibraryDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self refresh];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    NSRect frame = NSMakeRect(0, 0, 860, 560);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Pilnigs Mp3 Player — Quick Sort & Destinations";
    w.releasedWhenClosed = NO;
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:frame];
    w.contentView = root;

    // --- Sorting Session Card ---
    NSBox *sessionBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 12, frame.size.width - 32, 112)];
    sessionBox.title = @"Sorting Session";
    FlippedView *sbContent = [[FlippedView alloc] initWithFrame:sessionBox.contentView.bounds];
    sessionBox.contentView = sbContent;
    [root addSubview:sessionBox];

    self.sessionTitleLabel = MakeLabel(NSMakeRect(12, 8, 560, 20), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    self.sessionTitleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [sbContent addSubview:self.sessionTitleLabel];

    self.resetSessionButton = [NSButton buttonWithTitle:@"Reset Session" target:self action:@selector(resetSession:)];
    self.resetSessionButton.frame = NSMakeRect(frame.size.width - 176, 4, 122, 26);
    [sbContent addSubview:self.resetSessionButton];

    self.progressBar = [[OrganiserProgressBar alloc] initWithFrame:NSMakeRect(12, 34, 480, 16)];
    self.progressBar.doubleValue = 0;
    [sbContent addSubview:self.progressBar];

    self.sessionProgressLabel = MakeLabel(NSMakeRect(504, 33, 280, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    [sbContent addSubview:self.sessionProgressLabel];

    self.sessionDetailLabel = MakeLabel(NSMakeRect(12, 58, 460, 18), 12, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    [sbContent addSubview:self.sessionDetailLabel];

    self.autoPlayCheck = [NSButton checkboxWithTitle:@"Automatically play next song after sorting"
                                              target:self action:@selector(toggleAutoPlay:)];
    self.autoPlayCheck.frame = NSMakeRect(480, 56, 315, 22);
    [sbContent addSubview:self.autoPlayCheck];

    // --- Column Headers ---
    CGFloat y = 136;
    [root addSubview:MakeLabel(NSMakeRect(20,  y, 34,  18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentCenter)];
    NSTextField *hKey = root.subviews.lastObject; hKey.stringValue = @"Key";
    [root addSubview:MakeLabel(NSMakeRect(60,  y, 130, 18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentLeft)];
    ((NSTextField *)root.subviews.lastObject).stringValue = @"Name";
    [root addSubview:MakeLabel(NSMakeRect(198, y, 128, 18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentLeft)];
    ((NSTextField *)root.subviews.lastObject).stringValue = @"Action";
    [root addSubview:MakeLabel(NSMakeRect(334, y, 276, 18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentLeft)];
    ((NSTextField *)root.subviews.lastObject).stringValue = @"Destination Folder or Playlist";
    [root addSubview:MakeLabel(NSMakeRect(618, y, 118, 18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentLeft)];
    ((NSTextField *)root.subviews.lastObject).stringValue = @"Category";
    [root addSubview:MakeLabel(NSMakeRect(744, y, 96,  18), 11, YES, NSColor.secondaryLabelColor, NSTextAlignmentCenter)];
    ((NSTextField *)root.subviews.lastObject).stringValue = @"Quick Sort";

    // --- 10 Destination Rows (1..9, then 0) ---
    y += 22;
    NSArray<SortDestination *> *dests = [self.destinations allDestinations];
    for (NSUInteger i = 0; i < dests.count; i++) {
        SortDestination *d = dests[i];
        OrganiserRowViews *rv = [OrganiserRowViews new];
        rv.slot = d.slot;

        NSTextField *keyBadge = MakeLabel(NSMakeRect(20, y + 4, 34, 22), 13, YES,
                                          d.slot == 0 ? RGB(190, 45, 40) : RGB(45, 100, 185), NSTextAlignmentCenter);
        keyBadge.stringValue = d.keyLabel;
        [root addSubview:keyBadge];

        rv.nameField = [[NSTextField alloc] initWithFrame:NSMakeRect(60, y + 2, 130, 24)];
        rv.nameField.font = [NSFont systemFontOfSize:12];
        rv.nameField.tag = d.slot;
        rv.nameField.delegate = self;
        [root addSubview:rv.nameField];

        rv.actionPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(196, y + 1, 132, 26) pullsDown:NO];
        [rv.actionPopup addItemsWithTitles:@[@"Move to folder", @"Copy to folder", @"Add to playlist"]];
        rv.actionPopup.tag = d.slot;
        rv.actionPopup.target = self;
        rv.actionPopup.action = @selector(actionChanged:);
        [root addSubview:rv.actionPopup];

        rv.folderLabel = MakeLabel(NSMakeRect(334, y + 5, 186, 18), 11.5, NO, NSColor.labelColor, NSTextAlignmentLeft);
        rv.folderLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [root addSubview:rv.folderLabel];

        rv.chooseButton = [NSButton buttonWithTitle:@"Choose…" target:self action:@selector(chooseFolderForSlot:)];
        rv.chooseButton.frame = NSMakeRect(524, y + 1, 86, 26);
        rv.chooseButton.tag = d.slot;
        [root addSubview:rv.chooseButton];

        rv.playlistPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(332, y + 1, 278, 26) pullsDown:NO];
        rv.playlistPopup.tag = d.slot;
        rv.playlistPopup.target = self;
        rv.playlistPopup.action = @selector(playlistChanged:);
        [root addSubview:rv.playlistPopup];

        rv.categoryPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(616, y + 1, 122, 26) pullsDown:NO];
        [rv.categoryPopup addItemsWithTitles:@[@"Kept", @"Needs editing", @"Rejected"]];
        rv.categoryPopup.tag = d.slot;
        rv.categoryPopup.target = self;
        rv.categoryPopup.action = @selector(categoryChanged:);
        [root addSubview:rv.categoryPopup];

        rv.applyButton = [NSButton buttonWithTitle:d.slot == 0 ? @"Reject (0)" : [NSString stringWithFormat:@"Sort (%ld)", (long)d.slot]
                                            target:self action:@selector(applySlot:)];
        rv.applyButton.frame = NSMakeRect(744, y + 1, 96, 26);
        rv.applyButton.tag = d.slot;
        [root addSubview:rv.applyButton];

        [self.rows addObject:rv];
        y += 35;
    }

    NSTextField *hint = MakeLabel(NSMakeRect(16, frame.size.height - 32, frame.size.width - 32, 20), 11.5, NO, NSColor.secondaryLabelColor, NSTextAlignmentCenter);
    hint.stringValue = @"Keyboard shortcuts:  1–9 Sort   ·   0 Reject   ·   F Favourite   ·   Space Play/Pause   ·   ←/→ Prev/Next   ·   ⌘Z Undo";
    [root addSubview:hint];
}

- (void)refresh {
    if (!self.window) return;

    // Session card
    SortSession *s = self.sessions.currentSession;
    if (s && !self.player.listID) {
        self.sessionTitleLabel.stringValue = [NSString stringWithFormat:@"Folder: %@", s.sourcePath];
        self.progressBar.doubleValue = s.progress * 100.0;
        self.sessionProgressLabel.stringValue = [NSString stringWithFormat:@"%ld / %ld reviewed (%d%%)",
                                                 (long)s.reviewedCount, (long)s.totalCount, (int)lround(s.progress * 100.0)];
        self.sessionDetailLabel.stringValue = s.detailText;
        self.resetSessionButton.enabled = YES;
    } else {
        self.sessionTitleLabel.stringValue = self.player.listID ? @"Playing a playlist (open a folder for a sorting session)" : @"No folder open";
        self.progressBar.doubleValue = 0;
        self.sessionProgressLabel.stringValue = @"0 / 0 reviewed";
        self.sessionDetailLabel.stringValue = @"0 kept   ·   0 rejected   ·   0 need editing";
        self.resetSessionButton.enabled = NO;
    }
    self.autoPlayCheck.state = self.destinations.autoPlayNext ? NSControlStateValueOn : NSControlStateValueOff;

    // Playlists list
    self.cachedPlaylists = [self.playlists all];

    // Destination rows
    for (OrganiserRowViews *rv in self.rows) {
        SortDestination *d = [self.destinations destinationForSlot:rv.slot];
        if (!d) continue;
        if (self.window.firstResponder != rv.nameField.currentEditor) {
            rv.nameField.stringValue = d.name ?: @"";
        }
        [rv.actionPopup selectItemAtIndex:d.action];
        [rv.categoryPopup selectItemAtIndex:d.category];

        BOOL isPlaylist = (d.action == DestinationActionPlaylist);
        rv.folderLabel.hidden = isPlaylist;
        rv.chooseButton.hidden = isPlaylist;
        rv.playlistPopup.hidden = !isPlaylist;

        if (isPlaylist) {
            [rv.playlistPopup removeAllItems];
            if (self.cachedPlaylists.count == 0) {
                [rv.playlistPopup addItemWithTitle:@"No playlists yet (create in Library)"];
                rv.playlistPopup.enabled = NO;
            } else {
                rv.playlistPopup.enabled = YES;
                [rv.playlistPopup addItemWithTitle:@"Choose playlist…"];
                NSInteger sel = 0;
                for (NSUInteger i = 0; i < self.cachedPlaylists.count; i++) {
                    Playlist *p = self.cachedPlaylists[i];
                    [rv.playlistPopup addItemWithTitle:p.name];
                    if (d.playlistID && [p.playlistID isEqual:d.playlistID]) sel = (NSInteger)i + 1;
                }
                [rv.playlistPopup selectItemAtIndex:sel];
            }
        } else {
            if (d.folderPath.length > 0) {
                rv.folderLabel.stringValue = d.folderPath;
                rv.folderLabel.textColor = NSColor.labelColor;
            } else if (d.slot == 0) {
                rv.folderLabel.stringValue = @"<Source Folder>/Rejected (default)";
                rv.folderLabel.textColor = NSColor.secondaryLabelColor;
            } else {
                rv.folderLabel.stringValue = @"Not configured";
                rv.folderLabel.textColor = NSColor.secondaryLabelColor;
            }
        }
        rv.applyButton.enabled = self.player.hasSongs;
    }
}

// ---------------------------------------------------------------- actions

- (void)toggleAutoPlay:(NSButton *)sender {
    self.destinations.autoPlayNext = (sender.state == NSControlStateValueOn);
}

- (void)resetSession:(id)sender {
    [self.player resetCurrentSortSession];
    [self refresh];
}

- (void)controlTextDidEndEditing:(NSNotification *)n {
    NSTextField *tf = n.object;
    if (![tf isKindOfClass:NSTextField.class]) return;
    SortDestination *d = [self.destinations destinationForSlot:tf.tag];
    if (!d) return;
    d.name = tf.stringValue;
    [self.destinations saveDestination:d];
}

- (void)actionChanged:(NSPopUpButton *)sender {
    SortDestination *d = [self.destinations destinationForSlot:sender.tag];
    if (!d) return;
    d.action = (DestinationAction)sender.indexOfSelectedItem;
    [self.destinations saveDestination:d];
}

- (void)categoryChanged:(NSPopUpButton *)sender {
    SortDestination *d = [self.destinations destinationForSlot:sender.tag];
    if (!d) return;
    d.category = (DestinationCategory)sender.indexOfSelectedItem;
    [self.destinations saveDestination:d];
}

- (void)playlistChanged:(NSPopUpButton *)sender {
    SortDestination *d = [self.destinations destinationForSlot:sender.tag];
    if (!d) return;
    NSInteger idx = sender.indexOfSelectedItem - 1;
    d.playlistID = (idx >= 0 && idx < (NSInteger)self.cachedPlaylists.count) ? self.cachedPlaylists[idx].playlistID : nil;
    [self.destinations saveDestination:d];
}

- (void)chooseFolderForSlot:(NSButton *)sender {
    SortDestination *d = [self.destinations destinationForSlot:sender.tag];
    if (!d) return;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseDirectories = YES;
    p.canChooseFiles = NO;
    p.canCreateDirectories = YES;
    p.allowsMultipleSelection = NO;
    p.prompt = @"Use this folder";
    p.message = [NSString stringWithFormat:@"Choose destination folder for key %@ (%@)", d.keyLabel, d.name];
    if (d.folderPath.length) p.directoryURL = [NSURL fileURLWithPath:d.folderPath isDirectory:YES];
    else if (self.player.folder) p.directoryURL = self.player.folder;
    [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSModalResponseOK || !p.URL) return;
        d.folderPath = p.URL.URLByStandardizingPath.path;
        [self.destinations saveDestination:d];
    }];
}

- (void)applySlot:(NSButton *)sender {
    if (self.onSortSlot) self.onSortSlot(sender.tag);
}

@end
