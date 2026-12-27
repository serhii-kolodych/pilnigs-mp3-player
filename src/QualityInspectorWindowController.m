#import "QualityInspectorWindowController.h"
#import "Controls.h"

@interface QualityInspectorWindowController () <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) LibraryManager *library;
@property (strong) FileOrganizer *organizer;
@property (strong) DestinationManager *destinations;
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;

@property (strong) NSArray<QualityIssue *> *allIssues;
@property (strong) NSArray<QualityIssue *> *shownIssues;

@property (strong) NSPopUpButton *filterPopup;
@property (strong) NSTableView *table;
@property (strong) NSTextField *statusLabel;
@end

@implementation QualityInspectorWindowController

- (instancetype)initWithLibrary:(LibraryManager *)library
                      organizer:(FileOrganizer *)organizer
                   destinations:(DestinationManager *)destinations
                         player:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    _library = library;
    _organizer = organizer;
    _destinations = destinations;
    _player = player;
    _allIssues = @[];
    _shownIssues = @[];
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    CGFloat W = 840, H = 520;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Music Quality Inspector";
    w.releasedWhenClosed = NO;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    NSButton *scanLib = [NSButton buttonWithTitle:@"Inspect Library" target:self action:@selector(scanLibrary:)];
    scanLib.frame = NSMakeRect(16, 12, 120, 28);
    [root addSubview:scanLib];

    NSButton *scanFld = [NSButton buttonWithTitle:@"Inspect Folder…" target:self action:@selector(scanFolder:)];
    scanFld.frame = NSMakeRect(144, 12, 124, 28);
    [root addSubview:scanFld];

    NSTextField *fLbl = MakeLabel(NSMakeRect(280, 17, 46, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    fLbl.stringValue = @"Filter:";
    [root addSubview:fLbl];

    self.filterPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(328, 13, 190, 26) pullsDown:NO];
    [self.filterPopup addItemsWithTitles:@[
        @"All Issues", @"Errors Only", @"Audio Warnings", @"Corrupted / Empty",
        @"Low Bitrate", @"Excessive Silence", @"Potential Clipping", @"Unusually Quiet",
        @"Missing Metadata", @"Missing Artwork"
    ]];
    self.filterPopup.target = self;
    self.filterPopup.action = @selector(applyFilter:);
    [root addSubview:self.filterPopup];

    self.statusLabel = MakeLabel(NSMakeRect(530, 17, W - 546, 18), 11, NO, NSColor.labelColor, NSTextAlignmentRight);
    self.statusLabel.stringValue = @"Ready to inspect";
    [root addSubview:self.statusLabel];

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 48, W - 32, 416)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:sv.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 22;
    self.table = tv;

    NSArray *cols = @[
        @[@"sev",    @"Level",   @66],
        @[@"kind",   @"Issue",   @142],
        @[@"song",   @"Song",    @240],
        @[@"detail", @"Details", @336],
    ];
    for (NSArray *c in cols) {
        NSTableColumn *tc = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        tc.title = c[1];
        tc.width = [c[2] doubleValue];
        tc.editable = NO;
        [tv addTableColumn:tc];
    }
    sv.documentView = tv;
    [root addSubview:sv];

    NSButton *playBtn = [NSButton buttonWithTitle:@"▶ Play Selected" target:self action:@selector(playSelected:)];
    playBtn.frame = NSMakeRect(16, 476, 124, 28);
    [root addSubview:playBtn];

    NSButton *edBtn = [NSButton buttonWithTitle:@"Open in Editor" target:self action:@selector(openInEditor:)];
    edBtn.frame = NSMakeRect(148, 476, 124, 28);
    [root addSubview:edBtn];

    NSButton *revBtn = [NSButton buttonWithTitle:@"Reveal in Finder" target:self action:@selector(revealInFinder:)];
    revBtn.frame = NSMakeRect(280, 476, 130, 28);
    [root addSubview:revBtn];

    NSButton *rejBtn = [NSButton buttonWithTitle:@"Move to Rejected" target:self action:@selector(moveToRejected:)];
    rejBtn.frame = NSMakeRect(W - 156, 476, 140, 28);
    [root addSubview:rejBtn];
}

- (void)scanLibrary:(id)sender {
    if (!self.window) [self buildWindow];
    [self runScan:[self.library allExistingSongsSync]];
}

- (void)scanFolder:(id)sender {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = NO;
    p.canChooseDirectories = YES;
    if ([p runModal] != NSModalResponseOK || !p.URL) return;
    [self.library scanFolder:p.URL];
    NSString *prefix = p.URL.URLByStandardizingPath.path;
    NSMutableArray<Song *> *songs = [NSMutableArray array];
    for (Song *s in [self.library allExistingSongsSync]) {
        if ([s.url.path hasPrefix:prefix]) [songs addObject:s];
    }
    [self runScan:songs];
}

- (void)runScan:(NSArray<Song *> *)songs {
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Inspecting %lu song(s)…", (unsigned long)songs.count];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<QualityIssue *> *issues = [QualityInspector inspectSongs:songs progress:^(NSUInteger done, NSUInteger total) {
            if (done % 5 == 0 || done == total) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.statusLabel.stringValue = [NSString stringWithFormat:@"Inspected %lu / %lu…", (unsigned long)done, (unsigned long)total];
                });
            }
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.allIssues = issues;
            [self applyFilter:nil];
        });
    });
}

- (void)applyFilter:(id)sender {
    NSInteger idx = self.filterPopup.indexOfSelectedItem;
    NSMutableArray<QualityIssue *> *f = [NSMutableArray array];
    for (QualityIssue *q in self.allIssues) {
        BOOL match = YES;
        switch (idx) {
            case 1: match = [q.severity isEqualToString:@"Error"]; break;
            case 2: match = [q.severity isEqualToString:@"Warning"]; break;
            case 3: match = (q.kind == QualityIssueCorrupted || q.kind == QualityIssueEmpty); break;
            case 4: match = (q.kind == QualityIssueLowBitrate); break;
            case 5: match = (q.kind == QualityIssueExcessiveSilence); break;
            case 6: match = (q.kind == QualityIssueClipping); break;
            case 7: match = (q.kind == QualityIssueUnusuallyQuiet); break;
            case 8: match = (q.kind == QualityIssueMissingMetadata); break;
            case 9: match = (q.kind == QualityIssueMissingArtwork); break;
            default: break;
        }
        if (match) [f addObject:q];
    }
    self.shownIssues = f;
    [self.table reloadData];
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Showing %lu of %lu issue(s)",
                                    (unsigned long)f.count, (unsigned long)self.allIssues.count];
}

- (QualityIssue *)selectedIssue {
    NSInteger r = self.table.selectedRow;
    return (r >= 0 && r < (NSInteger)self.shownIssues.count) ? self.shownIssues[r] : nil;
}

- (void)playSelected:(id)sender {
    QualityIssue *q = [self selectedIssue];
    if (q.song.url) [self.player playList:AllSongsID() name:@"Quality Inspector" songs:@[q.song.url] startAt:0];
}

- (void)openInEditor:(id)sender {
    QualityIssue *q = [self selectedIssue];
    if (q.song.url && self.onOpenInEditor) self.onOpenInEditor(q.song.url);
}

- (void)revealInFinder:(id)sender {
    QualityIssue *q = [self selectedIssue];
    if (q.song.url) [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[q.song.url]];
}

- (void)moveToRejected:(id)sender {
    QualityIssue *q = [self selectedIssue];
    if (!q.song.url) return;
    NSURL *rej = [self.destinations resolvedFolderFor:[self.destinations destinationForSlot:0] sourceFolder:q.song.url.URLByDeletingLastPathComponent];
    NSURL *dst = nil;
    if ([self.organizer reject:q.song.url toFolder:rej details:@{@"qualityInspector": @YES} resultingURL:&dst renamed:nil error:nil]) {
        if (dst) [self.library noteMoved:q.song.url to:dst];
        NSMutableArray *rem = [self.allIssues mutableCopy];
        [rem removeObjectsInArray:[self.allIssues filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(QualityIssue *x, NSDictionary *b) {
            return [x.song.url.path isEqualToString:q.song.url.path];
        }]]];
        self.allIssues = rem;
        [self applyFilter:nil];
        if (self.onDidChangeLibrary) self.onDidChangeLibrary();
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.shownIssues.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tc row:(NSInteger)row {
    QualityIssue *q = self.shownIssues[row];
    NSTextField *tf = [tv makeViewWithIdentifier:tc.identifier owner:self];
    if (!tf) {
        tf = MakeLabel(NSMakeRect(0, 0, tc.width, 20), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
        tf.identifier = tc.identifier;
        tf.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    if ([tc.identifier isEqualToString:@"sev"]) {
        tf.stringValue = q.severity;
        tf.textColor = [q.severity isEqualToString:@"Error"] ? RGB(180, 35, 35) :
                       ([q.severity isEqualToString:@"Warning"] ? RGB(170, 95, 10) : RGB(75, 95, 120));
    } else if ([tc.identifier isEqualToString:@"kind"]) {
        tf.stringValue = q.kindDisplayName;
        tf.textColor = NSColor.labelColor;
    } else if ([tc.identifier isEqualToString:@"song"]) {
        tf.stringValue = q.song.url.lastPathComponent ?: @"";
        tf.textColor = NSColor.labelColor;
    } else {
        tf.stringValue = q.detail ?: @"";
        tf.textColor = NSColor.labelColor;
    }
    return tf;
}

@end
