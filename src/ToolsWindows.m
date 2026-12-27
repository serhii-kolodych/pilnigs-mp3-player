#import "ToolsWindows.h"
#import "Controls.h"

// ================================================================ BookmarksWindowController

@interface BookmarksWindowController () <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) BookmarkManager *bookmarks;
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;
@property (copy) NSArray<SongBookmark *> *items;

@property (strong) NSTextField *songLabel;
@property (strong) NSTextField *noteField;
@property (strong) NSTableView *table;
@end

@implementation BookmarksWindowController

- (instancetype)initWithBookmarks:(BookmarkManager *)bookmarks player:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    _bookmarks = bookmarks;
    _player = player;
    _items = @[];
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self refresh];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    CGFloat W = 520, H = 380;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Bookmarks & Personal Notes";
    w.releasedWhenClosed = NO;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    self.songLabel = MakeLabel(NSMakeRect(16, 12, W - 32, 20), 13, YES, NSColor.labelColor, NSTextAlignmentLeft);
    self.songLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [root addSubview:self.songLabel];

    self.noteField = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 40, 344, 24)];
    self.noteField.placeholderString = @"Note (e.g. Remove intro, Favourite part, Fade out here)…";
    [root addSubview:self.noteField];

    NSButton *addBtn = [NSButton buttonWithTitle:@"Add at Current Time" target:self action:@selector(addBookmark:)];
    addBtn.frame = NSMakeRect(368, 38, 136, 28);
    [root addSubview:addBtn];

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 74, W - 32, 250)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:sv.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 22;
    tv.target = self;
    tv.doubleAction = @selector(jumpToSelected:);
    self.table = tv;

    NSTableColumn *cT = [[NSTableColumn alloc] initWithIdentifier:@"time"];
    cT.title = @"Time"; cT.width = 74; cT.editable = NO;
    NSTableColumn *cN = [[NSTableColumn alloc] initWithIdentifier:@"note"];
    cN.title = @"Note"; cN.width = 400; cN.editable = NO;
    [tv addTableColumn:cT];
    [tv addTableColumn:cN];
    sv.documentView = tv;
    [root addSubview:sv];

    NSButton *jumpBtn = [NSButton buttonWithTitle:@"Jump to Bookmark" target:self action:@selector(jumpToSelected:)];
    jumpBtn.frame = NSMakeRect(16, 336, 140, 28);
    [root addSubview:jumpBtn];

    NSButton *delBtn = [NSButton buttonWithTitle:@"Delete Selected" target:self action:@selector(deleteSelected:)];
    delBtn.frame = NSMakeRect(W - 146, 336, 130, 28);
    [root addSubview:delBtn];
}

- (void)refresh {
    if (!self.window) return;
    NSURL *cur = self.player.currentSong;
    self.songLabel.stringValue = cur ? cur.lastPathComponent : @"No song playing";
    self.items = cur ? [self.bookmarks bookmarksForURL:cur] : @[];
    [self.table reloadData];
}

- (void)addBookmark:(id)sender {
    NSURL *cur = self.player.currentSong;
    if (!cur) return;
    PlayerState *st = [self.player state];
    [self.bookmarks addBookmarkAt:st.currentTime note:self.noteField.stringValue forURL:cur];
    self.noteField.stringValue = @"";
    [self refresh];
}

- (void)jumpToSelected:(id)sender {
    NSInteger r = self.table.selectedRow;
    if (r < 0 || r >= (NSInteger)self.items.count) return;
    PlayerState *st = [self.player state];
    if (st.duration > 0) {
        [self.player seekToFraction:MIN(1.0, MAX(0.0, self.items[r].timestamp / st.duration))];
    }
}

- (void)deleteSelected:(id)sender {
    NSInteger r = self.table.selectedRow;
    if (r < 0 || r >= (NSInteger)self.items.count) return;
    [self.bookmarks deleteBookmarkID:self.items[r].bookmarkID];
    [self refresh];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.items.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tc row:(NSInteger)row {
    SongBookmark *b = self.items[row];
    NSTextField *tf = [tv makeViewWithIdentifier:tc.identifier owner:self];
    if (!tf) {
        tf = MakeLabel(NSMakeRect(0, 0, tc.width, 20), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
        tf.identifier = tc.identifier;
    }
    tf.stringValue = [tc.identifier isEqualToString:@"time"] ? FormatTime(b.timestamp) : b.note;
    return tf;
}

@end

// ================================================================ MiniPlayerWindowController

@interface MiniPlayerWindowController () <NSWindowDelegate>
@property (strong) PlayerController *player;
@property (strong, readwrite) NSWindow *window;
@property (strong) NSTextField *titleLabel;
@property (strong) NSTextField *timeLabel;
@property (strong) SeekBar *seekBar;
@property (strong) NSButton *playBtn;
@property (strong) NSButton *favBtn;
@end

@implementation MiniPlayerWindowController

- (instancetype)initWithPlayer:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    _player = player;
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self refresh:[self.player state]];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)setAlwaysOnTop:(BOOL)onTop {
    self.window.level = onTop ? NSFloatingWindowLevel : NSNormalWindowLevel;
}

- (void)buildWindow {
    CGFloat W = 440, H = 92;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Pilnigs Mp3 Player Mini";
    w.delegate = self;
    w.releasedWhenClosed = NO;
    w.level = NSFloatingWindowLevel;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    self.titleLabel = MakeLabel(NSMakeRect(12, 8, 330, 18), 13, YES, NSColor.labelColor, NSTextAlignmentLeft);
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [root addSubview:self.titleLabel];

    self.timeLabel = MakeLabel(NSMakeRect(344, 9, 84, 16), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentRight);
    self.timeLabel.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    [root addSubview:self.timeLabel];

    self.seekBar = [[SeekBar alloc] initWithFrame:NSMakeRect(12, 30, W - 24, 20)];
    self.seekBar.target = self;
    self.seekBar.action = @selector(seekChanged:);
    [root addSubview:self.seekBar];

    NSButton *prev = [NSButton buttonWithTitle:@"⏮" target:self action:@selector(prev:)];
    prev.frame = NSMakeRect(12, 56, 48, 26);
    [root addSubview:prev];

    self.playBtn = [NSButton buttonWithTitle:@"▶" target:self action:@selector(togglePlay:)];
    self.playBtn.frame = NSMakeRect(66, 56, 56, 26);
    [root addSubview:self.playBtn];

    NSButton *next = [NSButton buttonWithTitle:@"⏭" target:self action:@selector(next:)];
    next.frame = NSMakeRect(128, 56, 48, 26);
    [root addSubview:next];

    self.favBtn = [NSButton buttonWithTitle:@"♡" target:self action:@selector(toggleFav:)];
    self.favBtn.frame = NSMakeRect(184, 56, 44, 26);
    [root addSubview:self.favBtn];

    NSButton *exp = [NSButton buttonWithTitle:@"Full Player" target:self action:@selector(expand:)];
    exp.frame = NSMakeRect(W - 102, 56, 90, 26);
    [root addSubview:exp];
}

- (void)refresh:(PlayerState *)state {
    if (!self.window || !state) return;
    self.titleLabel.stringValue = state.title.length ? state.title : @"No song";
    self.timeLabel.stringValue = [NSString stringWithFormat:@"%@ / %@", FormatTime(state.currentTime), FormatTime(state.duration)];
    self.seekBar.active = state.loaded && state.duration > 0;
    self.seekBar.position = (state.duration > 0) ? (state.currentTime / state.duration) : 0;
    self.playBtn.title = state.playing ? @"⏸" : @"▶";
    self.favBtn.title = state.currentIsFavourite ? @"♥" : @"♡";
}

- (void)prev:(id)s { [self.player previous]; }
- (void)togglePlay:(id)s { [self.player togglePlay]; }
- (void)next:(id)s { [self.player next]; }
- (void)toggleFav:(id)s { [self.player toggleFavouriteCurrent]; }
- (void)seekChanged:(SeekBar *)s { [self.player seekToFraction:s.position]; }
- (void)expand:(id)s { if (self.onExpandToMain) self.onExpandToMain(); }
- (void)windowWillClose:(NSNotification *)note { [self expand:nil]; }

@end

// ================================================================ StatsWindowController

@interface StatsWindowController ()
@property (strong) LibraryManager *library;
@property (strong, readwrite) NSWindow *window;
@property (strong) NSTextView *textView;
@end

@implementation StatsWindowController

- (instancetype)initWithLibrary:(LibraryManager *)library {
    self = [super init];
    if (!self) return nil;
    _library = library;
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    [self refresh];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    CGFloat W = 520, H = 420;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Playback Statistics";
    w.releasedWhenClosed = NO;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 16, W - 32, H - 32)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;
    NSTextView *tv = [[NSTextView alloc] initWithFrame:sv.bounds];
    tv.editable = NO;
    tv.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    tv.backgroundColor = PlayerBackground();
    tv.textColor = NSColor.labelColor;
    sv.documentView = tv;
    self.textView = tv;
    [root addSubview:sv];
}

- (void)refresh {
    if (!self.window) return;
    NSArray<Song *> *songs = [self.library allExistingSongsSync];
    double totalDur = 0;
    NSInteger totalPlays = 0, favCount = 0, ratedCount = 0, analyzedCount = 0;
    long long totalBytes = 0;
    NSMutableDictionary<NSString *, NSNumber *> *formats = [NSMutableDictionary dictionary];

    for (Song *s in songs) {
        totalDur += s.duration;
        totalPlays += s.plays;
        if (s.favourite) favCount++;
        if (s.rating > 0) ratedCount++;
        if (s.bpm > 0) analyzedCount++;
        totalBytes += s.size;
        NSString *f = s.format.length ? s.format : @"OTHER";
        formats[f] = @([formats[f] integerValue] + 1);
    }

    NSArray<Song *> *topPlayed = [songs sortedArrayUsingComparator:^NSComparisonResult(Song *a, Song *b) {
        if (a.plays != b.plays) return a.plays > b.plays ? NSOrderedAscending : NSOrderedDescending;
        return [a.title localizedStandardCompare:b.title];
    }];

    NSMutableString *rep = [NSMutableString string];
    [rep appendString:@"LIBRARY & PLAYBACK SUMMARY\n"];
    [rep appendString:@"------------------------------------------------\n"];
    [rep appendFormat:@"Total songs:          %lu\n", (unsigned long)songs.count];
    [rep appendFormat:@"Total duration:       %@ (%.1f hours)\n", FormatTime(totalDur), totalDur / 3600.0];
    [rep appendFormat:@"Total size:           %.2f GB\n", (double)totalBytes / (1024.0 * 1024.0 * 1024.0)];
    [rep appendFormat:@"Total plays:          %ld\n", (long)totalPlays];
    [rep appendFormat:@"Favourites:           %ld\n", (long)favCount];
    [rep appendFormat:@"Rated songs:          %ld\n", (long)ratedCount];
    [rep appendFormat:@"BPM/Key analysed:     %ld\n\n", (long)analyzedCount];

    [rep appendString:@"FORMATS\n"];
    [rep appendString:@"------------------------------------------------\n"];
    for (NSString *k in [formats.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [rep appendFormat:@"  %-8s %ld\n", k.UTF8String, (long)formats[k].integerValue];
    }

    [rep appendString:@"\nTOP PLAYED SONGS\n"];
    [rep appendString:@"------------------------------------------------\n"];
    NSUInteger shown = 0;
    for (Song *s in topPlayed) {
        if (s.plays <= 0 || shown >= 15) break;
        [rep appendFormat:@"  %3ld×  %@ — %@\n", (long)s.plays, s.artist.length ? s.artist : @"(Unknown)", s.title];
        shown++;
    }
    if (shown == 0) [rep appendString:@"  (No plays recorded yet)\n"];
    self.textView.string = rep;
}

@end

// ================================================================ ShortcutsWindowController

@interface ShortcutsWindowController () <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) ShortcutManager *shortcuts;
@property (strong, readwrite) NSWindow *window;
@property (copy) NSArray<ShortcutBinding *> *bindings;
@property (strong) NSTableView *table;
@end

@implementation ShortcutsWindowController

- (instancetype)initWithShortcuts:(ShortcutManager *)shortcuts {
    self = [super init];
    if (!self) return nil;
    _shortcuts = shortcuts;
    _bindings = @[];
    return self;
}

- (void)show {
    if (!self.window) [self buildWindow];
    self.bindings = [self.shortcuts allBindings];
    [self.table reloadData];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildWindow {
    CGFloat W = 500, H = 420;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, W, H)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.title = @"Keyboard Shortcuts";
    w.releasedWhenClosed = NO;
    w.backgroundColor = PlayerBackground();
    [w center];
    self.window = w;

    FlippedView *root = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
    root.wantsLayer = YES;
    w.contentView = root;

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(16, 16, W - 32, 344)];
    sv.hasVerticalScroller = YES;
    sv.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:sv.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 22;
    self.table = tv;

    NSTableColumn *cA = [[NSTableColumn alloc] initWithIdentifier:@"action"];
    cA.title = @"Action"; cA.width = 300; cA.editable = NO;
    NSTableColumn *cK = [[NSTableColumn alloc] initWithIdentifier:@"key"];
    cK.title = @"Shortcut"; cK.width = 148; cK.editable = NO;
    [tv addTableColumn:cA];
    [tv addTableColumn:cK];
    sv.documentView = tv;
    [root addSubview:sv];

    NSButton *editBtn = [NSButton buttonWithTitle:@"Change Selected…" target:self action:@selector(changeSelected:)];
    editBtn.frame = NSMakeRect(16, 374, 146, 28);
    [root addSubview:editBtn];

    NSButton *rstBtn = [NSButton buttonWithTitle:@"Reset to Defaults" target:self action:@selector(resetDefaults:)];
    rstBtn.frame = NSMakeRect(W - 156, 374, 140, 28);
    [root addSubview:rstBtn];
}

- (void)changeSelected:(id)sender {
    NSInteger r = self.table.selectedRow;
    if (r < 0 || r >= (NSInteger)self.bindings.count) return;
    ShortcutBinding *b = self.bindings[r];
    NSAlert *a = [NSAlert new];
    a.messageText = [NSString stringWithFormat:@"Change shortcut for %@", b.displayName];
    a.informativeText = @"Enter a single key letter (will use ⌘ + key, or prefix with Shift+ / Opt+ like 'Shift+E'):";
    NSTextField *tf = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 220, 24)];
    tf.stringValue = b.keyEquiv.uppercaseString ?: @"";
    a.accessoryView = tf;
    [a addButtonWithTitle:@"Save"];
    [a addButtonWithTitle:@"Cancel"];
    if ([a runModal] == NSAlertFirstButtonReturn) {
        NSString *raw = [tf.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSEventModifierFlags mods = NSEventModifierFlagCommand;
        if ([raw.lowercaseString containsString:@"shift+"]) { mods |= NSEventModifierFlagShift; raw = [raw stringByReplacingOccurrencesOfString:@"shift+" withString:@"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, raw.length)]; }
        if ([raw.lowercaseString containsString:@"opt+"])   { mods |= NSEventModifierFlagOption; raw = [raw stringByReplacingOccurrencesOfString:@"opt+" withString:@"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, raw.length)]; }
        NSString *k = raw.length > 0 ? [raw substringToIndex:1].lowercaseString : @"";
        [self.shortcuts setKey:k modifiers:mods forAction:b.actionID];
        self.bindings = [self.shortcuts allBindings];
        [self.table reloadData];
        if (self.onDidChangeShortcuts) self.onDidChangeShortcuts();
    }
}

- (void)resetDefaults:(id)sender {
    [self.shortcuts resetToDefaults];
    self.bindings = [self.shortcuts allBindings];
    [self.table reloadData];
    if (self.onDidChangeShortcuts) self.onDidChangeShortcuts();
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.bindings.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tc row:(NSInteger)row {
    ShortcutBinding *b = self.bindings[row];
    NSTextField *tf = [tv makeViewWithIdentifier:tc.identifier owner:self];
    if (!tf) {
        tf = MakeLabel(NSMakeRect(0, 0, tc.width, 20), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
        tf.identifier = tc.identifier;
    }
    tf.stringValue = [tc.identifier isEqualToString:@"action"] ? b.displayName : b.formattedShortcut;
    return tf;
}

@end
