#import "DuplicateFinderWindowController.h"
#import "AudioEngine.h"
#import "Controls.h"

@interface DuplicateFinderWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate>
@property (strong) LibraryManager *library;
@property (strong) FileOrganizer *organizer;
@property (strong) DestinationManager *destinations;
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;

@property (strong) NSMutableArray<DuplicatePair *> *pairs;
@property (strong) AudioEngine *previewEngine;
@property (strong) NSURL *previewingURL;

@property (strong) NSTableView *table;
@property (strong) NSTextField *statusLabel;
@property (strong) NSTextField *infoA;
@property (strong) NSTextField *infoB;
@property (strong) NSButton *listenABtn;
@property (strong) NSButton *listenBBtn;
@property (strong) NSButton *keepABtn;
@property (strong) NSButton *keepBBtn;
@property (strong) NSButton *keepBothBtn;
@end

@implementation DuplicateFinderWindowController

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
    _pairs = [NSMutableArray array];
    _previewEngine = [[AudioEngine alloc] init];
    _previewEngine.volume = 0.85f;
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self.previewEngine unload];
}

- (void)buildWindow {
    CGFloat W = 820, H = 560;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Duplicate Finder";
    w.releasedWhenClosed = NO;
    w.delegate = self;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    NSButton *scanLib = [NSButton buttonWithTitle:@"Scan Library" target:self action:@selector(scanLibrary:)];
    scanLib.frame = NSMakeRect(16, 12, 118, 28);
    [root addSubview:scanLib];

    NSButton *scanFld = [NSButton buttonWithTitle:@"Scan Folder…" target:self action:@selector(scanFolder:)];
    scanFld.frame = NSMakeRect(142, 12, 120, 28);
    [root addSubview:scanFld];

    self.statusLabel = MakeLabel(NSMakeRect(274, 17, W - 290, 18), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.statusLabel.stringValue = @"Click Scan Library or Scan Folder to detect exact and acoustic duplicates.";
    [root addSubview:self.statusLabel];

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 50, W - 32, 240)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:sv.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 22;
    self.table = tv;

    NSArray *cols = @[
        @[@"a", @"Version A", @240],
        @[@"b", @"Version B", @240],
        @[@"reason", @"Match Reason", @286],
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

    // Comparison cards A vs B
    NSBox *boxA = [[NSBox alloc] initWithFrame:NSMakeRect(16, 302, (W - 44) * 0.5, 198)];
    boxA.title = @"Version A";
    FlippedView *ca = [[FlippedView alloc] initWithFrame:boxA.contentView.bounds];
    boxA.contentView = ca;
    [root addSubview:boxA];

    self.infoA = MakeLabel(NSMakeRect(10, 8, ca.bounds.size.width - 20, 128), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.infoA.maximumNumberOfLines = 8;
    self.infoA.stringValue = @"Select a duplicate pair above to compare.";
    [ca addSubview:self.infoA];

    self.listenABtn = [NSButton buttonWithTitle:@"▶ Listen to A" target:self action:@selector(listenA:)];
    self.listenABtn.frame = NSMakeRect(10, 140, 114, 26);
    [ca addSubview:self.listenABtn];

    self.keepABtn = [NSButton buttonWithTitle:@"Keep A (Reject B)" target:self action:@selector(keepA:)];
    self.keepABtn.frame = NSMakeRect(132, 140, 152, 26);
    [ca addSubview:self.keepABtn];

    NSBox *boxB = [[NSBox alloc] initWithFrame:NSMakeRect(28 + (W - 44) * 0.5, 302, (W - 44) * 0.5, 198)];
    boxB.title = @"Version B";
    FlippedView *cb = [[FlippedView alloc] initWithFrame:boxB.contentView.bounds];
    boxB.contentView = cb;
    [root addSubview:boxB];

    self.infoB = MakeLabel(NSMakeRect(10, 8, cb.bounds.size.width - 20, 128), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.infoB.maximumNumberOfLines = 8;
    self.infoB.stringValue = @"";
    [cb addSubview:self.infoB];

    self.listenBBtn = [NSButton buttonWithTitle:@"▶ Listen to B" target:self action:@selector(listenB:)];
    self.listenBBtn.frame = NSMakeRect(10, 140, 114, 26);
    [cb addSubview:self.listenBBtn];

    self.keepBBtn = [NSButton buttonWithTitle:@"Keep B (Reject A)" target:self action:@selector(keepB:)];
    self.keepBBtn.frame = NSMakeRect(132, 140, 152, 26);
    [cb addSubview:self.keepBBtn];

    self.keepBothBtn = [NSButton buttonWithTitle:@"Keep Both / Skip Pair" target:self action:@selector(keepBoth:)];
    self.keepBothBtn.frame = NSMakeRect(W - 186, 514, 170, 28);
    [root addSubview:self.keepBothBtn];

    NSTextField *note = MakeLabel(NSMakeRect(16, 519, W - 210, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    note.stringValue = @"Files are never deleted permanently: discarded duplicates are moved to your Rejected folder (undoable in History).";
    [root addSubview:note];

    [self updateComparison];
}

- (void)scanLibrary:(id)sender {
    if (!self.window) [self buildWindow];
    self.statusLabel.stringValue = @"Scanning library for duplicates…";
    NSArray<Song *> *songs = [self.library allExistingSongsSync];
    [self runScanOnSongs:songs];
}

- (void)scanFolder:(id)sender {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = NO;
    p.canChooseDirectories = YES;
    p.allowsMultipleSelection = NO;
    if ([p runModal] != NSModalResponseOK || !p.URL) return;
    [self.library scanFolder:p.URL];
    NSString *prefix = p.URL.URLByStandardizingPath.path;
    NSMutableArray<Song *> *filtered = [NSMutableArray array];
    for (Song *s in [self.library allExistingSongsSync]) {
        if ([s.url.path hasPrefix:prefix]) [filtered addObject:s];
    }
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Scanning %lu songs in %@…", (unsigned long)filtered.count, p.URL.lastPathComponent];
    [self runScanOnSongs:filtered];
}

- (void)runScanOnSongs:(NSArray<Song *> *)songs {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<DuplicatePair *> *found = [DuplicateFinder findDuplicatesInSongs:songs library:self.library
                                                                        progress:^(NSUInteger done, NSUInteger total) {
            if (done % 5 == 0 || done == total) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.statusLabel.stringValue = [NSString stringWithFormat:@"Analysing %lu / %lu songs…", (unsigned long)done, (unsigned long)total];
                });
            }
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.pairs = [found mutableCopy];
            [self.table reloadData];
            self.statusLabel.stringValue = found.count == 0
                ? [NSString stringWithFormat:@"No duplicates found across %lu songs.", (unsigned long)songs.count]
                : [NSString stringWithFormat:@"Found %lu potential duplicate pair(s) across %lu songs.", (unsigned long)found.count, (unsigned long)songs.count];
            if (found.count > 0) [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [self updateComparison];
        });
    });
}

- (DuplicatePair *)selectedPair {
    NSInteger r = self.table.selectedRow;
    if (r < 0 || r >= (NSInteger)self.pairs.count) return nil;
    return self.pairs[r];
}

static NSString *FormatSongCard(Song *s) {
    if (!s) return @"";
    double mb = (double)s.size / (1024.0 * 1024.0);
    NSString *br = s.bitrate > 0 ? [NSString stringWithFormat:@"%ld kbps", (long)s.bitrate] : @"Unknown";
    return [NSString stringWithFormat:@"File: %@\nFolder: %@\nFormat: %@ · Bitrate: %@\nDuration: %@ · Size: %.2f MB\nArtist: %@ · Title: %@",
            s.url.lastPathComponent ?: @"",
            s.folderPath ?: @"",
            s.format ?: @"",
            br,
            FormatTime(s.duration),
            mb,
            s.artist.length ? s.artist : @"(none)",
            s.title.length ? s.title : @"(none)"];
}

- (void)updateComparison {
    DuplicatePair *p = [self selectedPair];
    BOOL has = (p != nil);
    self.listenABtn.enabled = has;
    self.listenBBtn.enabled = has;
    self.keepABtn.enabled = has;
    self.keepBBtn.enabled = has;
    self.keepBothBtn.enabled = has;
    if (!p) {
        self.infoA.stringValue = @"No duplicate pair selected.";
        self.infoB.stringValue = @"";
        return;
    }
    self.infoA.stringValue = FormatSongCard(p.songA);
    self.infoB.stringValue = FormatSongCard(p.songB);
}

- (void)previewURL:(NSURL *)url {
    if (!url) return;
    if (self.previewEngine.playing && [self.previewingURL.path isEqualToString:url.path]) {
        [self.previewEngine pause];
        return;
    }
    if (self.player.playing) [self.player togglePlay];
    NSError *err = nil;
    if ([self.previewEngine load:url error:&err]) {
        self.previewingURL = url;
        [self.previewEngine play];
    }
}

- (void)listenA:(id)sender { [self previewURL:[self selectedPair].songA.url]; }
- (void)listenB:(id)sender { [self previewURL:[self selectedPair].songB.url]; }

- (void)rejectSong:(Song *)toReject keeping:(Song *)toKeep {
    if (!toReject.url) return;
    [self.previewEngine unload];
    NSURL *rejFolder = [self.destinations resolvedFolderFor:[self.destinations destinationForSlot:0] sourceFolder:toReject.url.URLByDeletingLastPathComponent];
    NSURL *destURL = nil;
    BOOL renamed = NO;
    NSError *err = nil;
    if ([self.organizer reject:toReject.url toFolder:rejFolder
                       details:@{@"duplicateFinder": @YES, @"keptPath": toKeep.url.path ?: @""}
                  resultingURL:&destURL renamed:&renamed error:&err]) {
        if (destURL) [self.library noteMoved:toReject.url to:destURL];
        NSInteger r = self.table.selectedRow;
        if (r >= 0 && r < (NSInteger)self.pairs.count) [self.pairs removeObjectAtIndex:r];
        [self.table reloadData];
        [self updateComparison];
        self.statusLabel.stringValue = [NSString stringWithFormat:@"Moved %@ to Rejected folder.", toReject.url.lastPathComponent];
        if (self.onDidChangeLibrary) self.onDidChangeLibrary();
    } else {
        NSAlert *a = [NSAlert new];
        a.messageText = @"Could not move duplicate";
        a.informativeText = err.localizedDescription ?: @"File move failed.";
        [a runModal];
    }
}

- (void)keepA:(id)sender {
    DuplicatePair *p = [self selectedPair];
    if (p) [self rejectSong:p.songB keeping:p.songA];
}

- (void)keepB:(id)sender {
    DuplicatePair *p = [self selectedPair];
    if (p) [self rejectSong:p.songA keeping:p.songB];
}

- (void)keepBoth:(id)sender {
    NSInteger r = self.table.selectedRow;
    if (r >= 0 && r < (NSInteger)self.pairs.count) {
        [self.pairs removeObjectAtIndex:r];
        [self.table reloadData];
        [self updateComparison];
    }
}

// ---------------------------------------------------------------- Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.pairs.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tc row:(NSInteger)row {
    DuplicatePair *p = self.pairs[row];
    NSTextField *tf = [tv makeViewWithIdentifier:tc.identifier owner:self];
    if (!tf) {
        tf = MakeLabel(NSMakeRect(0, 0, tc.width, 20), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
        tf.identifier = tc.identifier;
        tf.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    if ([tc.identifier isEqualToString:@"a"]) tf.stringValue = p.songA.url.lastPathComponent ?: @"";
    else if ([tc.identifier isEqualToString:@"b"]) tf.stringValue = p.songB.url.lastPathComponent ?: @"";
    else tf.stringValue = p.reasonText;
    return tf;
}

- (void)tableViewSelectionDidChange:(NSNotification *)n { [self updateComparison]; }

@end
