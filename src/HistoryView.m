#import "HistoryView.h"
#import "Controls.h"

@interface HistoryWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@property (strong) HistoryManager *history;
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;
@property (strong) NSView *topBar;
@property (strong) NSSearchField *searchField;
@property (strong) NSSegmentedControl *filterControl;
@property (strong) NSTableView *table;
@property (strong) NSTextField *detailLabel, *countLabel;
@property (strong) NSButton *undoSelectedButton, *undoLatestButton, *revealButton, *exportButton;
@property (copy) NSArray<HistoryEntry *> *entries;
@end

@implementation HistoryWindowController

- (instancetype)initWithHistory:(HistoryManager *)history player:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    self.history = history;
    self.player = player;
    self.entries = @[];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload)
                                                 name:HistoryDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)layoutTopBar {
    CGFloat width = NSWidth(self.topBar.bounds);
    NSRect exportFrame = self.exportButton.frame;
    exportFrame.origin.x = width - 132;
    self.exportButton.frame = exportFrame;

    CGFloat searchWidth = 350;
    CGFloat filterWidth = 340;
    CGFloat available = NSMinX(exportFrame) - 12 - 16 - 12;
    CGFloat deficit = searchWidth + filterWidth - available;
    if (deficit > 0) {
        CGFloat filterReduction = MIN(deficit, filterWidth - 280);
        filterWidth -= filterReduction;
        deficit -= filterReduction;
        searchWidth = MAX(0, searchWidth - deficit);
    }
    self.searchField.frame = NSMakeRect(16, 13, searchWidth, 24);
    self.filterControl.frame = NSMakeRect(NSMaxX(self.searchField.frame) + 12, 12, filterWidth, 26);
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self reload];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    NSRect frame = NSMakeRect(0, 0, 940, 560);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Pilnigs Mp3 Player — History & Recovery";
    w.minSize = NSMakeSize(772, 400);
    w.releasedWhenClosed = NO;
    [w center];
    self.window = w;

    NSView *root = w.contentView;
    root.wantsLayer = YES;

    // Top bar (anchored to top)
    NSView *topBar = [[NSView alloc] initWithFrame:NSMakeRect(0, frame.size.height - 50, frame.size.width, 50)];
    topBar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [root addSubview:topBar];
    self.topBar = topBar;

    self.searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(16, 13, 350, 24)];
    self.searchField.placeholderString = @"Search filename, folder, action, or date…";
    self.searchField.delegate = self;
    self.searchField.target = self;
    self.searchField.action = @selector(reload);
    self.searchField.autoresizingMask = NSViewNotSizable;
    [topBar addSubview:self.searchField];

    self.filterControl = [NSSegmentedControl segmentedControlWithLabels:@[@"All", @"Sorting & Files", @"Undoable", @"Failures"]
                                                           trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                 target:self
                                                                 action:@selector(reload)];
    self.filterControl.frame = NSMakeRect(378, 12, 340, 26);
    self.filterControl.selectedSegment = HistoryFilterOrganiser;
    self.filterControl.autoresizingMask = NSViewNotSizable;
    [topBar addSubview:self.filterControl];

    self.exportButton = [NSButton buttonWithTitle:@"Export CSV…" target:self action:@selector(exportCSV:)];
    self.exportButton.frame = NSMakeRect(frame.size.width - 132, 11, 116, 28);
    self.exportButton.autoresizingMask = NSViewNotSizable;
    [topBar addSubview:self.exportButton];
    topBar.postsFrameChangedNotifications = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(layoutTopBar)
                                                 name:NSViewFrameDidChangeNotification object:topBar];
    [self layoutTopBar];

    // Table in scroll view
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 102, frame.size.width - 32, frame.size.height - 158)];
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scroll.hasVerticalScroller = YES;
    scroll.hasHorizontalScroller = YES;
    scroll.borderType = NSBezelBorder;

    self.table = [[NSTableView alloc] initWithFrame:scroll.bounds];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.usesAlternatingRowBackgroundColors = YES;
    self.table.rowHeight = 22;
    self.table.target = self;
    self.table.doubleAction = @selector(revealSelected:);

    NSArray *cols = @[
        @[@"time",   @"Time",          @118],
        @[@"song",   @"Song",          @185],
        @[@"action", @"Action",        @160],
        @[@"dest",   @"Destination",   @145],
        @[@"status", @"Status",        @72],
        @[@"source", @"Original Path", @220],
    ];
    for (NSArray *c in cols) {
        NSTableColumn *tc = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        tc.title = c[1];
        tc.width = [c[2] doubleValue];
        tc.minWidth = 55;
        tc.resizingMask = NSTableColumnUserResizingMask | NSTableColumnAutoresizingMask;
        [self.table addTableColumn:tc];
    }
    scroll.documentView = self.table;
    [root addSubview:scroll];

    // Bottom detail & action bar
    NSView *bottomBar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, 96)];
    bottomBar.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [root addSubview:bottomBar];

    self.detailLabel = MakeLabel(NSMakeRect(16, 48, frame.size.width - 32, 42), 11.5, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    self.detailLabel.autoresizingMask = NSViewWidthSizable;
    self.detailLabel.selectable = YES;
    self.detailLabel.cell.wraps = YES;
    self.detailLabel.cell.truncatesLastVisibleLine = YES;
    self.detailLabel.stringValue = @"Select a row to inspect paths or restore a file.";
    [bottomBar addSubview:self.detailLabel];

    self.undoSelectedButton = [NSButton buttonWithTitle:@"Undo / Restore Selected" target:self action:@selector(undoSelected:)];
    self.undoSelectedButton.frame = NSMakeRect(16, 12, 185, 28);
    self.undoSelectedButton.autoresizingMask = NSViewMaxXMargin;
    [bottomBar addSubview:self.undoSelectedButton];

    self.undoLatestButton = [NSButton buttonWithTitle:@"Undo Latest" target:self action:@selector(undoLatest:)];
    self.undoLatestButton.frame = NSMakeRect(209, 12, 118, 28);
    self.undoLatestButton.autoresizingMask = NSViewMaxXMargin;
    [bottomBar addSubview:self.undoLatestButton];

    self.revealButton = [NSButton buttonWithTitle:@"Open in Finder" target:self action:@selector(revealSelected:)];
    self.revealButton.frame = NSMakeRect(335, 12, 130, 28);
    self.revealButton.autoresizingMask = NSViewMaxXMargin;
    [bottomBar addSubview:self.revealButton];

    self.countLabel = MakeLabel(NSMakeRect(frame.size.width - 220, 16, 204, 20), 12, NO, NSColor.secondaryLabelColor, NSTextAlignmentRight);
    self.countLabel.autoresizingMask = NSViewMinXMargin;
    [bottomBar addSubview:self.countLabel];
}

- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object == self.searchField) [self reload];
}

- (void)reload {
    if (!self.window) return;
    HistoryFilter f = (HistoryFilter)self.filterControl.selectedSegment;
    self.entries = [self.history entriesMatching:self.searchField.stringValue filter:f limit:2000];
    [self.table reloadData];
    self.countLabel.stringValue = [NSString stringWithFormat:@"%lu entries", (unsigned long)self.entries.count];
    [self updateSelectionUI];
}

- (HistoryEntry *)selectedEntry {
    NSInteger row = self.table.selectedRow;
    if (row < 0 || row >= (NSInteger)self.entries.count) return nil;
    return self.entries[row];
}

- (void)updateSelectionUI {
    HistoryEntry *e = [self selectedEntry];
    self.undoSelectedButton.enabled = (e != nil && e.canUndo);
    self.undoLatestButton.enabled = ([self.history latestUndoableEntry] != nil);
    self.revealButton.enabled = (e != nil && (e.destPath.length > 0 || e.sourcePath.length > 0));
    self.exportButton.enabled = (self.entries.count > 0);

    if (!e) {
        self.detailLabel.stringValue = @"Select a row to inspect original and destination paths, or undo/restore.";
        return;
    }
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (e.sourcePath.length) [lines addObject:[NSString stringWithFormat:@"From: %@", e.sourcePath]];
    if (e.destPath.length)   [lines addObject:[NSString stringWithFormat:@"To: %@", e.destPath]];
    if (!e.ok && e.errorText.length) [lines addObject:[NSString stringWithFormat:@"Error: %@", e.errorText]];
    self.detailLabel.stringValue = [lines componentsJoinedByString:@"   |   "];
}

// ---------------------------------------------------------------- table data source & delegate

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv {
    return (NSInteger)self.entries.count;
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    NSString *cid = col.identifier;
    NSTextField *cell = [tv makeViewWithIdentifier:cid owner:self];
    if (!cell) {
        cell = [NSTextField labelWithString:@""];
        cell.identifier = cid;
        cell.font = [NSFont systemFontOfSize:12];
        cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
    }
    HistoryEntry *e = self.entries[row];
    cell.textColor = [NSColor labelColor];

    if ([cid isEqualToString:@"time"])        cell.stringValue = e.formattedTime;
    else if ([cid isEqualToString:@"song"])   cell.stringValue = e.songName;
    else if ([cid isEqualToString:@"action"]) cell.stringValue = e.actionDisplayName;
    else if ([cid isEqualToString:@"dest"])   cell.stringValue = e.destinationDisplayName;
    else if ([cid isEqualToString:@"status"]) {
        cell.stringValue = e.statusDisplayName;
        if (!e.ok) cell.textColor = RGB(200, 45, 40);
        else if (e.isUndone) cell.textColor = NSColor.secondaryLabelColor;
        else cell.textColor = RGB(35, 135, 65);
    } else if ([cid isEqualToString:@"source"]) {
        cell.stringValue = e.sourcePath ?: @"";
        cell.textColor = [NSColor secondaryLabelColor];
    }
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)n {
    [self updateSelectionUI];
}

// ---------------------------------------------------------------- actions

- (void)tellError:(NSString *)title error:(NSError *)err {
    NSAlert *a = [NSAlert new];
    a.messageText = title;
    a.informativeText = err.localizedDescription ?: @"The file may no longer be at that location.";
    [a beginSheetModalForWindow:self.window completionHandler:nil];
}

- (void)undoSelected:(id)sender {
    HistoryEntry *e = [self selectedEntry];
    if (!e || !e.canUndo) return;
    NSError *err = nil;
    if (![self.player undoHistoryEntry:e error:&err]) {
        [self tellError:@"Could not undo this action." error:err];
    } else if (self.onDidUndo) {
        self.onDidUndo();
    }
    [self reload];
}

- (void)undoLatest:(id)sender {
    NSError *err = nil;
    if (![self.player undoLastAction:&err]) {
        [self tellError:@"Could not undo the latest action." error:err];
    } else if (self.onDidUndo) {
        self.onDidUndo();
    }
    [self reload];
}

- (void)revealSelected:(id)sender {
    HistoryEntry *e = [self selectedEntry];
    if (!e) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = nil;
    if (e.destPath.length && [fm fileExistsAtPath:e.destPath]) path = e.destPath;
    else if (e.sourcePath.length && [fm fileExistsAtPath:e.sourcePath]) path = e.sourcePath;
    else if (e.destPath.length && [fm fileExistsAtPath:e.destPath.stringByDeletingLastPathComponent]) path = e.destPath.stringByDeletingLastPathComponent;
    else if (e.sourcePath.length && [fm fileExistsAtPath:e.sourcePath.stringByDeletingLastPathComponent]) path = e.sourcePath.stringByDeletingLastPathComponent;

    if (!path) {
        [self tellError:@"Location not found." error:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError
                                                                     userInfo:@{NSLocalizedDescriptionKey: @"Neither the file nor its folder currently exists."}]];
        return;
    }
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
}

- (void)exportCSV:(id)sender {
    NSSavePanel *sp = [NSSavePanel savePanel];
    sp.allowedFileTypes = @[@"csv"];
    sp.nameFieldStringValue = @"Pilnigs-Mp3-Player-History.csv";
    sp.prompt = @"Export CSV";
    [sp beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSModalResponseOK || !sp.URL) return;
        NSError *err = nil;
        if (![self.history exportEntries:self.entries toCSVURL:sp.URL error:&err]) {
            [self tellError:@"Could not export CSV." error:err];
        }
    }];
}

@end
