#import "MetadataEditorWindowController.h"
#import "Controls.h"

@interface MetadataEditorWindowController () <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) MetadataManager *metadata;
@property (strong, readwrite) NSWindow *window;
@property (copy) NSArray<Song *> *songs;
@property (copy) NSArray<FilenamePreviewItem *> *previews;
@property (strong) NSData *pickedArtworkJPEG;

@property (strong) NSTextField *headerLabel;
@property (strong) NSTextField *titleField;
@property (strong) NSTextField *artistField;
@property (strong) NSTextField *albumField;
@property (strong) NSTextField *genreField;
@property (strong) NSTextField *yearField;
@property (strong) NSTextField *trackField;
@property (strong) NSTextField *bpmField;
@property (strong) NSPopUpButton *ratingPopup;
@property (strong) NSTextField *commentsField;
@property (strong) NSImageView *artworkView;

@property (strong) NSTextField *patternField;
@property (strong) NSButton *smartCleanCheck;
@property (strong) NSTableView *previewTable;
@property (strong) NSTextField *statusLabel;
@end

@implementation MetadataEditorWindowController

- (instancetype)initWithMetadataManager:(MetadataManager *)metadata {
    self = [super init];
    if (!self) return nil;
    _metadata = metadata;
    return self;
}

- (void)showForSongs:(NSArray<Song *> *)songs {
    if (!self.window) [self buildWindow];
    self.songs = songs ?: @[];
    self.pickedArtworkJPEG = nil;
    [self populateFields];
    [self refreshFilenamePreview:nil];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    CGFloat W = 780, H = 600;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Metadata & Filename Editor";
    w.releasedWhenClosed = NO;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    self.headerLabel = MakeLabel(NSMakeRect(16, 12, W - 32, 20), 14, YES, NSColor.labelColor, NSTextAlignmentLeft);
    [root addSubview:self.headerLabel];

    // Metadata Box
    NSBox *mb = [[NSBox alloc] initWithFrame:NSMakeRect(16, 40, W - 32, 252)];
    mb.title = @"Song Metadata (leave a field blank in batch mode to keep existing values)";
    FlippedView *mc = [[FlippedView alloc] initWithFrame:mb.contentView.bounds];
    mb.contentView = mc;
    [root addSubview:mb];

    NSTextField *(^addField)(NSString *, CGFloat, CGFloat, CGFloat) = ^NSTextField *(NSString *lbl, CGFloat x, CGFloat y, CGFloat fw) {
        NSTextField *l = MakeLabel(NSMakeRect(x, y + 3, 72, 18), 12, YES, NSColor.labelColor, NSTextAlignmentRight);
        l.stringValue = lbl;
        [mc addSubview:l];
        NSTextField *tf = [[NSTextField alloc] initWithFrame:NSMakeRect(x + 78, y, fw, 22)];
        [mc addSubview:tf];
        return tf;
    };

    self.titleField    = addField(@"Title:",    8,  10, 440);
    self.artistField   = addField(@"Artist:",   8,  40, 440);
    self.albumField    = addField(@"Album:",    8,  70, 440);
    self.genreField    = addField(@"Genre:",    8, 100, 190);
    self.yearField     = addField(@"Year:",   276, 100,  70);
    self.trackField    = addField(@"Track #:", 8,  130,  70);
    self.bpmField      = addField(@"BPM:",   164, 130,  70);

    NSTextField *ratLbl = MakeLabel(NSMakeRect(322, 133, 56, 18), 12, YES, NSColor.labelColor, NSTextAlignmentRight);
    ratLbl.stringValue = @"Rating:";
    [mc addSubview:ratLbl];

    self.ratingPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(382, 128, 144, 26) pullsDown:NO];
    [self.ratingPopup addItemsWithTitles:@[@"(Unchanged)", @"No Rating", @"★", @"★★", @"★★★", @"★★★★", @"★★★★★"]];
    [mc addSubview:self.ratingPopup];

    self.commentsField = addField(@"Comments:", 8, 162, 440);

    // Artwork box on right
    self.artworkView = [[NSImageView alloc] initWithFrame:NSMakeRect(560, 12, 140, 140)];
    self.artworkView.imageFrameStyle = NSImageFrameGrayBezel;
    self.artworkView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [mc addSubview:self.artworkView];

    NSButton *pickArt = [NSButton buttonWithTitle:@"Choose Artwork…" target:self action:@selector(chooseArtwork:)];
    pickArt.frame = NSMakeRect(560, 158, 140, 26);
    [mc addSubview:pickArt];

    NSButton *saveMeta = [NSButton buttonWithTitle:@"Apply Metadata Changes" target:self action:@selector(applyMetadata:)];
    saveMeta.frame = NSMakeRect(540, 194, 184, 28);
    [mc addSubview:saveMeta];

    // Filename Formatter Box
    NSBox *fb = [[NSBox alloc] initWithFrame:NSMakeRect(16, 300, W - 32, 260)];
    fb.title = @"Automatic Filename Formatting (Preview Before Renaming)";
    FlippedView *fc = [[FlippedView alloc] initWithFrame:fb.contentView.bounds];
    fb.contentView = fc;
    [root addSubview:fb];

    NSTextField *patLbl = MakeLabel(NSMakeRect(10, 12, 66, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    patLbl.stringValue = @"Pattern:";
    [fc addSubview:patLbl];

    self.patternField = [[NSTextField alloc] initWithFrame:NSMakeRect(78, 9, 250, 22)];
    self.patternField.stringValue = @"{artist} - {title}";
    [fc addSubview:self.patternField];

    self.smartCleanCheck = [NSButton checkboxWithTitle:@"Smart cleanup (underscores, bitrate, FINAL)" target:self action:@selector(refreshFilenamePreview:)];
    self.smartCleanCheck.frame = NSMakeRect(334, 10, 300, 22);
    self.smartCleanCheck.state = NSControlStateValueOn;
    [fc addSubview:self.smartCleanCheck];

    NSButton *prevBtn = [NSButton buttonWithTitle:@"Preview" target:self action:@selector(refreshFilenamePreview:)];
    prevBtn.frame = NSMakeRect(636, 7, 94, 26);
    [fc addSubview:prevBtn];

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, 40, 720, 152)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:sv.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 20;
    self.previewTable = tv;

    NSTableColumn *cOld = [[NSTableColumn alloc] initWithIdentifier:@"old"];
    cOld.title = @"Before"; cOld.width = 350; cOld.editable = NO;
    NSTableColumn *cNew = [[NSTableColumn alloc] initWithIdentifier:@"new"];
    cNew.title = @"After"; cNew.width = 350; cNew.editable = NO;
    [tv addTableColumn:cOld];
    [tv addTableColumn:cNew];
    sv.documentView = tv;
    [fc addSubview:sv];

    NSButton *applyRename = [NSButton buttonWithTitle:@"Apply Filename Renames" target:self action:@selector(applyRenames:)];
    applyRename.frame = NSMakeRect(546, 200, 184, 28);
    [fc addSubview:applyRename];

    NSTextField *tokens = MakeLabel(NSMakeRect(10, 205, 520, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    tokens.stringValue = @"Tokens: {artist}  {title}  {album}  {track}  {year}  {bpm}";
    [fc addSubview:tokens];

    self.statusLabel = MakeLabel(NSMakeRect(16, 568, W - 32, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [root addSubview:self.statusLabel];
}

- (void)populateFields {
    if (self.songs.count == 0) {
        self.headerLabel.stringValue = @"No songs selected";
        return;
    }
    if (self.songs.count == 1) {
        Song *s = self.songs[0];
        self.headerLabel.stringValue = [NSString stringWithFormat:@"Editing: %@", s.url.lastPathComponent];
        self.titleField.stringValue = s.title ?: @"";
        self.artistField.stringValue = s.artist ?: @"";
        self.albumField.stringValue = s.album ?: @"";
        self.genreField.stringValue = s.genre ?: @"";
        self.yearField.stringValue = s.year > 0 ? [NSString stringWithFormat:@"%ld", (long)s.year] : @"";
        self.trackField.stringValue = s.trackNumber > 0 ? [NSString stringWithFormat:@"%ld", (long)s.trackNumber] : @"";
        self.bpmField.stringValue = s.bpm > 0 ? [NSString stringWithFormat:@"%.0f", s.bpm] : @"";
        self.commentsField.stringValue = s.comments ?: @"";
        [self.ratingPopup selectItemAtIndex:MIN(6, MAX(1, s.rating + 1))];
        self.artworkView.image = [LibraryManager artworkForURL:s.url];
    } else {
        self.headerLabel.stringValue = [NSString stringWithFormat:@"Batch editing %lu songs", (unsigned long)self.songs.count];
        self.titleField.stringValue = @"";
        self.artistField.stringValue = @"";
        self.albumField.stringValue = @"";
        self.genreField.stringValue = @"";
        self.yearField.stringValue = @"";
        self.trackField.stringValue = @"";
        self.bpmField.stringValue = @"";
        self.commentsField.stringValue = @"";
        [self.ratingPopup selectItemAtIndex:0];
        self.artworkView.image = nil;
    }
}

- (void)chooseArtwork:(id)sender {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.allowedFileTypes = @[@"jpg", @"jpeg", @"png", @"heic"];
    if ([p runModal] == NSModalResponseOK && p.URL) {
        NSImage *img = [[NSImage alloc] initWithContentsOfURL:p.URL];
        if (!img) return;
        self.artworkView.image = img;
        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:img.TIFFRepresentation];
        self.pickedArtworkJPEG = [rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{NSImageCompressionFactor: @0.85}];
    }
}

- (void)applyMetadata:(id)sender {
    if (self.songs.count == 0) return;
    SongMetadataEdit *edit = [SongMetadataEdit new];
    BOOL single = (self.songs.count == 1);
    if (single || self.titleField.stringValue.length)    edit.title = self.titleField.stringValue;
    if (single || self.artistField.stringValue.length)   edit.artist = self.artistField.stringValue;
    if (single || self.albumField.stringValue.length)    edit.album = self.albumField.stringValue;
    if (single || self.genreField.stringValue.length)    edit.genre = self.genreField.stringValue;
    if (self.yearField.stringValue.integerValue > 0)     edit.year = @(self.yearField.stringValue.integerValue);
    if (self.trackField.stringValue.integerValue > 0)    edit.trackNumber = @(self.trackField.stringValue.integerValue);
    if (self.bpmField.stringValue.floatValue > 0)        edit.bpm = @(self.bpmField.stringValue.floatValue);
    if (single || self.commentsField.stringValue.length) edit.comments = self.commentsField.stringValue;
    if (self.ratingPopup.indexOfSelectedItem >= 1)       edit.rating = @(self.ratingPopup.indexOfSelectedItem - 1);
    if (self.pickedArtworkJPEG.length > 0)               edit.artworkJPEG = self.pickedArtworkJPEG;

    NSArray<NSString *> *errs = nil;
    NSUInteger n = [self.metadata applyEdit:edit toSongs:self.songs errors:&errs];
    self.statusLabel.stringValue = errs.count > 0
        ? [NSString stringWithFormat:@"Updated %lu song(s) with %lu warning(s): %@", (unsigned long)n, (unsigned long)errs.count, errs.firstObject]
        : [NSString stringWithFormat:@"Updated metadata for %lu song(s).", (unsigned long)n];
    // Refresh in-memory song fields so filename preview uses new tags
    for (Song *s in self.songs) {
        if (edit.title) s.title = edit.title;
        if (edit.artist) s.artist = edit.artist;
        if (edit.album) s.album = edit.album;
        if (edit.year) s.year = edit.year.integerValue;
        if (edit.trackNumber) s.trackNumber = edit.trackNumber.integerValue;
        if (edit.bpm) s.bpm = edit.bpm.floatValue;
    }
    [self refreshFilenamePreview:nil];
    if (self.onDidUpdateSongs) self.onDidUpdateSongs(nil);
}

- (void)refreshFilenamePreview:(id)sender {
    self.previews = [MetadataManager previewFilenamesForSongs:self.songs
                                                     template:self.patternField.stringValue
                                                 smartCleanup:(self.smartCleanCheck.state == NSControlStateValueOn)];
    [self.previewTable reloadData];
}

- (void)applyRenames:(id)sender {
    if (self.previews.count == 0) return;
    NSArray<NSString *> *errs = nil;
    NSDictionary<NSString *, NSURL *> *moved = [self.metadata applyFilenamePreviews:self.previews errors:&errs];
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Renamed %lu file(s)%@.",
                                    (unsigned long)moved.count,
                                    errs.count ? [NSString stringWithFormat:@" (%lu error(s))", (unsigned long)errs.count] : @""];
    for (Song *s in self.songs) {
        if (moved[s.url.path]) s.url = moved[s.url.path];
    }
    [self refreshFilenamePreview:nil];
    if (self.onDidUpdateSongs) self.onDidUpdateSongs(moved);
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.previews.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tc row:(NSInteger)row {
    FilenamePreviewItem *it = self.previews[row];
    NSTextField *tf = [tv makeViewWithIdentifier:tc.identifier owner:self];
    if (!tf) {
        tf = MakeLabel(NSMakeRect(0, 0, tc.width, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
        tf.identifier = tc.identifier;
        tf.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    tf.stringValue = [tc.identifier isEqualToString:@"old"] ? it.oldName : it.formattedName;
    tf.textColor = ([tc.identifier isEqualToString:@"new"] && it.changed) ? RGB(20, 110, 50) : NSColor.labelColor;
    return tf;
}

@end
