#import "LibraryWindowController.h"
#import "AudioAnalyzer.h"
#import "Controls.h"

typedef NS_ENUM(NSInteger, SidebarKind) {
    SidebarKindHeader = 0,
    SidebarKindAll,
    SidebarKindFavourites,
    SidebarKindRecentAdded,
    SidebarKindNeverPlayed,
    SidebarKindRecentPlayed,
    SidebarKindNeedsEditing,
    SidebarKindFolder,
    SidebarKindSmartPlaylist,
    SidebarKindPlaylist,
};

@interface SidebarItem : NSObject
@property SidebarKind kind;
@property (copy) NSString *title;
@property (copy) NSString *folderPath;
@property (strong) Playlist *playlist;
@property (strong) SmartPlaylist *smartPlaylist;
+ (instancetype)itemWithKind:(SidebarKind)kind title:(NSString *)title;
@end

@implementation SidebarItem
+ (instancetype)itemWithKind:(SidebarKind)kind title:(NSString *)title {
    SidebarItem *i = [SidebarItem new];
    i.kind = kind;
    i.title = title;
    return i;
}
@end


static NSPasteboardType const kRowType = @"local.easyplayer.row";
static const CGFloat kSidebar = 200, kTop = 48, kBottom = 48;

// ---------------------------------------------------------------- small views

// Space, Return and Delete do something useful.
@interface SongTable : NSTableView
@property (copy) void (^onKey)(unichar key); // ' ', '\r' or 127
@end
@implementation SongTable
- (void)keyDown:(NSEvent *)e {
    BOOL plain = !(e.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption));
    if (plain && self.onKey) {
        switch (e.keyCode) {
            case 49: self.onKey(' '); return;
            case 36: case 76: self.onKey('\r'); return;
            case 51: case 117: self.onKey(127); return;
        }
    }
    [super keyDown:e];
}
@end

// ---------------------------------------------------------------- window

@interface LibraryWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSSearchFieldDelegate>
@property (strong) LibraryManager *library;
@property (strong) PlaylistManager *playlists;
@property (strong) SmartPlaylistManager *smartPlaylists;
@property (copy) NSArray<SidebarItem *> *sidebarItems;
@property (strong) SidebarItem *activeSidebarItem;
@property (strong) PlayerController *player;
@property (strong) SongExporter *exporter;

@property (strong, readwrite) DockContent *panel;
@property (strong) NSTableView *sidebar;
@property (strong) SongTable *table;
@property (strong) NSSearchField *search;
@property (strong) NSTextField *status;
@property (strong) NSButton *removeList, *upButton, *downButton, *addButton, *removeButton, *numberedCopyButton, *renameButton;

@property (copy) NSArray<Playlist *> *lists;
@property (strong) NSNumber *listID;         // the playlist on show, nil = all songs
@property (copy) NSArray<Song *> *songs;     // the whole list in its order
@property (copy) NSArray<Song *> *shown;     // after the search
@property NSUInteger generation;             // results of older loads are ignored
@property BOOL loading;                      // the contents are changing: no edits until they are here
@property BOOL settingSort;
@property (copy) NSString *progress;         // text while copying, otherwise nil
@property (copy) NSString *markedPath;       // the song marked as playing
@property BOOL markedPlaying;
@end

@implementation LibraryWindowController

- (instancetype)initWithLibrary:(LibraryManager *)library
                      playlists:(PlaylistManager *)playlists
                 smartPlaylists:(SmartPlaylistManager *)smartPlaylists
                         player:(PlayerController *)player
                       exporter:(SongExporter *)exporter {
    self = [super init];
    if (!self) return nil;
    self.library = library;
    self.playlists = playlists;
    self.smartPlaylists = smartPlaylists;
    self.player = player;
    self.exporter = exporter;
    self.lists = @[];
    self.songs = self.shown = @[];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:LibraryDidChangeNotification object:nil];
    return self;
}

- (void)show {
    if (!self.panel) {
        [self buildPanel];
        [self reloadLists];
        [self showList:self.player.listID.integerValue > 0 ? self.player.listID : nil];
    }
    if (self.onShow) self.onShow(self.panel);
}

- (BOOL)mayClose {
    if (!self.progress) return YES;
    NSAlert *a = [NSAlert new];
    a.messageText = @"Songs are still being copied.";
    a.informativeText = @"If you quit now, the new folder will not be complete.";
    [a addButtonWithTitle:@"Keep copying"];
    [a addButtonWithTitle:@"Quit anyway"];
    return [a runModal] == NSAlertSecondButtonReturn;
}

- (void)tell:(NSString *)message info:(NSString *)info {
    NSAlert *a = [NSAlert new];
    a.messageText = message;
    a.informativeText = info ?: @"";
    [a runModal];
}

// ---------------------------------------------------------------- building

- (NSButton *)button:(NSString *)title action:(SEL)action tip:(NSString *)tip in:(NSView *)parent {
    NSButton *b = [[NSButton alloc] initWithFrame:NSZeroRect];
    b.bezelStyle = NSBezelStyleRounded;
    b.title = title;
    b.font = [NSFont systemFontOfSize:13];
    b.toolTip = tip;
    b.target = self;
    b.action = action;
    b.refusesFirstResponder = YES;
    [parent addSubview:b];
    return b;
}

- (NSScrollView *)scrollFor:(NSTableView *)t in:(NSView *)parent {
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    s.hasVerticalScroller = YES;
    s.autohidesScrollers = YES;
    s.borderType = NSNoBorder;
    s.documentView = t;
    [parent addSubview:s];
    if (@available(macOS 11.0, *)) t.style = NSTableViewStylePlain;
    t.dataSource = self;
    t.delegate = self;
    return s;
}

- (void)buildPanel {
    NSRect frame = NSMakeRect(0, 0, 1060, 640);
    DockContent *root = [[DockContent alloc] initWithFrame:frame];
    self.panel = root;
    root.minimumWidth = 350;

    self.sidebar = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *name = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    name.width = kSidebar - 24;
    [self.sidebar addTableColumn:name];
    self.sidebar.headerView = nil;
    self.sidebar.rowHeight = 28;
    self.sidebar.allowsEmptySelection = NO;
    self.sidebar.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    [self.sidebar registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    NSScrollView *sideScroll = [self scrollFor:self.sidebar in:root];
    NSButton *addList = [self button:@"New playlist" action:@selector(newPlaylist) tip:@"Make a new playlist (⌘N)" in:root];
    self.removeList = [self button:@"Delete" action:@selector(deletePlaylist:) tip:@"Delete this playlist. The song files stay." in:root];

    self.search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    self.search.placeholderString = @"Search songs";
    self.search.delegate = self;
    [root addSubview:self.search];

    self.table = [[SongTable alloc] initWithFrame:NSZeroRect];
    self.table.allowsMultipleSelection = YES;
    self.table.usesAlternatingRowBackgroundColors = YES;
    self.table.rowHeight = 24;
    self.table.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;
    NSArray *columns = @[@[@"number", @"#", @42], @[@"artwork", @"Art", @32], @[@"title", @"Song", @210], @[@"artist", @"Author", @140], @[@"album", @"Album", @120],
                         @[@"duration", @"Length", @58], @[@"format", @"Format", @52], @[@"bitrate", @"Bitrate", @66],
                         @[@"bpm", @"BPM", @50], @[@"musicalKey", @"Key", @68], @[@"rating", @"Rating", @78],
                         @[@"plays", @"Plays", @46], @[@"date", @"Date", @122], @[@"size", @"Size", @68], @[@"folder", @"Folder", @130]];
    for (NSArray *c in columns) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        col.minWidth = 36;
        if (![c[0] isEqual:@"number"] && ![c[0] isEqual:@"artwork"]) {
            // Newest and most played first is more useful than the other way round.
            BOOL up = ![@[@"date", @"plays", @"size", @"bitrate", @"rating", @"bpm"] containsObject:c[0]];
            col.sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:c[0] ascending:up];
        }
        [self.table addTableColumn:col];
    }
    self.table.target = self;
    self.table.doubleAction = @selector(playClicked:);
    [self.table registerForDraggedTypes:@[kRowType, NSPasteboardTypeFileURL]];
    [self.table setDraggingSourceOperationMask:NSDragOperationMove | NSDragOperationCopy forLocal:YES];
    [self.table setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
    self.table.menu = [NSMenu new];
    self.table.menu.delegate = self;
    __weak LibraryWindowController *ws = self;
    self.table.onKey = ^(unichar key) {
        if (key == ' ') [ws.player togglePlay];
        else if (key == '\r') [ws playRow:ws.table.selectedRow];
        else [ws removeSongs:nil];
    };
    NSScrollView *songScroll = [self scrollFor:self.table in:root];
    songScroll.hasHorizontalScroller = YES;

    self.upButton = [self button:@"▲" action:@selector(moveUp:) tip:@"Move up (⌘↑)" in:root];
    self.downButton = [self button:@"▼" action:@selector(moveDown:) tip:@"Move down (⌘↓)" in:root];
    self.upButton.keyEquivalent = [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
    self.downButton.keyEquivalent = [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey];
    self.upButton.keyEquivalentModifierMask = self.downButton.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    self.addButton = [self button:@"Add songs…" action:@selector(addSongs:) tip:@"Add files or whole folders to this playlist" in:root];
    self.removeButton = [self button:@"Remove" action:@selector(removeSongs:) tip:@"Take the selected songs out of this playlist. The files stay." in:root];
    self.numberedCopyButton = [self button:@"Copy as 001, 002…" action:@selector(exportCopy:) tip:@"Copy the songs in this order into a new folder" in:root];
    self.renameButton = [self button:@"Rename to 001, 002…" action:@selector(exportRename:) tip:@"Put the numbers into the names of the files where they are" in:root];
    self.status = MakeLabel(NSZeroRect, 12, NO, NSColor.secondaryLabelColor, NSTextAlignmentRight);
    self.status.lineBreakMode = NSLineBreakByTruncatingTail;
    [root addSubview:self.status];

    // Keep playlist actions reachable at sidebar widths without clipping the song list.
    NSPopUpButton *more = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [more addItemWithTitle:@"Actions"];
    more.menu.autoenablesItems = NO;
    NSArray<NSButton *> *actions = @[addList,self.removeList,self.addButton,self.removeButton,self.numberedCopyButton,self.renameButton];
    for (NSButton *button in actions) {
        NSMenuItem *item = [more.menu addItemWithTitle:button.title action:button.action keyEquivalent:@""];
        item.target = self;
        [item bind:NSEnabledBinding toObject:button withKeyPath:@"enabled" options:nil];
    }
    [root addSubview:more];
    root.arrange = ^CGFloat(NSSize s) {
        CGFloat h = MAX(185,s.height), y = h - kBottom + 9;
        BOOL compact = s.width < 850;
        CGFloat sidebar = compact ? MIN(170, floor(s.width * .33)) : kSidebar;
        CGFloat start = compact ? 0 : sidebar;
        CGFloat searchWidth = MIN(280,s.width-start-145);
        ws.search.frame = NSMakeRect(start+10,10,searchWidth,28);
        ws.status.frame = NSMakeRect(start+searchWidth+20,16,s.width-start-searchWidth-30,18);
        sideScroll.frame = NSMakeRect(0,compact ? kTop : 0,sidebar,h-kBottom-(compact ? kTop : 0));
        songScroll.frame = NSMakeRect(sidebar,kTop,s.width-sidebar,h-kTop-kBottom);
        for (NSButton *b in actions) b.hidden = compact;
        more.hidden = !compact;
        if (compact) {
            addList.hidden = NO;
            addList.frame = NSMakeRect(6,y,108,30);
            ws.upButton.frame = NSMakeRect(120,y,42,30);
            ws.downButton.frame = NSMakeRect(164,y,42,30);
            more.frame = NSMakeRect(s.width-130,y,124,30);
        } else {
            addList.frame = NSMakeRect(6,y,108,30);
            ws.removeList.frame = NSMakeRect(114,y,80,30);
            CGFloat x = sidebar + 8;
            NSArray *row = @[@[ws.upButton,@44], @[ws.downButton,@44], @[ws.addButton,@110], @[ws.removeButton,@90],
                             @[ws.numberedCopyButton,@160], @[ws.renameButton,@176]];
            for (NSArray *b in row) {
                [b[0] setFrame:NSMakeRect(x,y,[b[1] doubleValue],30)];
                x += [b[1] doubleValue]+2;
            }
        }
        return h;
    };
}

// ---------------------------------------------------------------- loading

- (void)reloadLists {
    self.lists = [self.playlists all];
    NSArray<SmartPlaylist *> *smarts = self.smartPlaylists ? [self.smartPlaylists all] : @[];
    NSArray<Song *> *allSongs = [self.library allExistingSongsSync];
    NSMutableSet<NSString *> *folderPaths = [NSMutableSet set];
    for (Song *sg in allSongs) if (sg.folderPath.length) [folderPaths addObject:sg.folderPath];
    NSArray<NSString *> *sortedFolders = [[folderPaths allObjects] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];

    NSMutableArray<SidebarItem *> *items = [NSMutableArray array];
    [items addObject:[SidebarItem itemWithKind:SidebarKindAll title:@"All songs"]];
    [items addObject:[SidebarItem itemWithKind:SidebarKindFavourites title:@"♥ Favourites"]];
    [items addObject:[SidebarItem itemWithKind:SidebarKindRecentAdded title:@"Recently added"]];
    [items addObject:[SidebarItem itemWithKind:SidebarKindNeverPlayed title:@"Never played"]];
    [items addObject:[SidebarItem itemWithKind:SidebarKindRecentPlayed title:@"Recently played"]];
    [items addObject:[SidebarItem itemWithKind:SidebarKindNeedsEditing title:@"Needs editing"]];

    if (sortedFolders.count > 0) {
        [items addObject:[SidebarItem itemWithKind:SidebarKindHeader title:@"FOLDERS"]];
        for (NSString *fp in sortedFolders) {
            SidebarItem *fi = [SidebarItem itemWithKind:SidebarKindFolder title:fp.lastPathComponent ?: fp];
            fi.folderPath = fp;
            [items addObject:fi];
        }
    }

    [items addObject:[SidebarItem itemWithKind:SidebarKindHeader title:@"SMART PLAYLISTS"]];
    for (SmartPlaylist *sp in smarts) {
        SidebarItem *si = [SidebarItem itemWithKind:SidebarKindSmartPlaylist title:[NSString stringWithFormat:@"⚙ %@", sp.name]];
        si.smartPlaylist = sp;
        [items addObject:si];
    }

    [items addObject:[SidebarItem itemWithKind:SidebarKindHeader title:@"PLAYLISTS"]];
    for (Playlist *pl in self.lists) {
        SidebarItem *pi = [SidebarItem itemWithKind:SidebarKindPlaylist title:pl.name];
        pi.playlist = pl;
        [items addObject:pi];
    }
    self.sidebarItems = items;
    if (!self.activeSidebarItem && items.count > 0) self.activeSidebarItem = items[0];
    [self.sidebar reloadData];
}

- (Playlist *)currentList {
    for (Playlist *p in self.lists) if ([p.playlistID isEqual:self.listID]) return p;
    return nil;
}

- (void)showList:(NSNumber *)listID {
    NSUInteger row = 0;
    if (listID) {
        for (NSUInteger i = 0; i < self.sidebarItems.count; i++) {
            SidebarItem *it = self.sidebarItems[i];
            if (it.kind == SidebarKindPlaylist && [it.playlist.playlistID isEqual:listID]) { row = i; break; }
        }
    }
    self.activeSidebarItem = (row < self.sidebarItems.count) ? self.sidebarItems[row] : nil;
    self.listID = (self.activeSidebarItem.kind == SidebarKindPlaylist) ? listID : nil;
    [self.sidebar selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self clearSort];
    self.songs = self.shown = @[];
    [self.table reloadData];
    [self loadContents];
}

// Loads the list again after its contents changed.
- (void)loadContents {
    self.loading = YES;
    [self load];
}

- (void)load {
    NSUInteger mine = ++self.generation;
    NSNumber *listID = self.listID;
    [self updateButtons];
    SidebarItem *active = self.activeSidebarItem;
    [self.library loadSongs:listID done:^(NSArray<Song *> *songs) {
        if (mine != self.generation) return;
        self.loading = NO;
        NSArray<Song *> *filtered = songs;
        if (!listID && active) {
            if (active.kind == SidebarKindFavourites) {
                filtered = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return sg.favourite; }]];
            } else if (active.kind == SidebarKindRecentAdded) {
                double cutoff = [NSDate date].timeIntervalSince1970 - 30.0 * 86400.0;
                NSMutableArray *r = [[songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return sg.addedAt >= cutoff; }]] mutableCopy];
                [r sortUsingComparator:^NSComparisonResult(Song *a, Song *b) { return a.addedAt > b.addedAt ? NSOrderedAscending : NSOrderedDescending; }];
                filtered = r;
            } else if (active.kind == SidebarKindNeverPlayed) {
                filtered = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return sg.plays == 0; }]];
            } else if (active.kind == SidebarKindRecentPlayed) {
                NSMutableArray *r = [[songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return sg.lastPlayedAt > 0; }]] mutableCopy];
                [r sortUsingComparator:^NSComparisonResult(Song *a, Song *b) { return a.lastPlayedAt > b.lastPlayedAt ? NSOrderedAscending : NSOrderedDescending; }];
                filtered = r;
            } else if (active.kind == SidebarKindNeedsEditing) {
                filtered = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return sg.needsEditing; }]];
            } else if (active.kind == SidebarKindFolder && active.folderPath.length) {
                filtered = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(Song *sg, NSDictionary *b) { return [sg.folderPath isEqualToString:active.folderPath]; }]];
            } else if (active.kind == SidebarKindSmartPlaylist && active.smartPlaylist) {
                filtered = [active.smartPlaylist filterSongs:songs];
            }
        }
        self.songs = listID ? filtered : [self sorted:filtered];
        [self filterKeeping:[self selectedSongs]];
        if (listID) [self.player list:listID changedTo:[LibraryWindowController playable:songs]];
    }];
}

// New tags or files. The contents of the list are the same, so edits may go on meanwhile.
- (void)refresh {
    if (self.panel) [self load];
}

+ (NSArray<NSURL *> *)playable:(NSArray<Song *> *)songs {
    NSMutableArray *urls = [NSMutableArray array];
    for (Song *s in songs) if (s.exists) [urls addObject:s.url];
    return urls;
}

// ---------------------------------------------------------------- search, selection, status

- (BOOL)searching { return self.search.stringValue.length > 0; }

- (NSArray<Song *> *)selectedSongs {
    // The table may still have a selection from a longer list.
    NSIndexSet *rows = [self.table.selectedRowIndexes indexesPassingTest:^BOOL(NSUInteger i, BOOL *stop) { return i < self.shown.count; }];
    return [self.shown objectsAtIndexes:rows];
}

// Shows self.songs again. The songs in keep stay selected.
- (void)filterKeeping:(NSArray<Song *> *)keep {
    NSMutableArray<NSString *> *words = [[self.search.stringValue componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet] mutableCopy];
    [words removeObject:@""];
    if (words.count == 0) {
        self.shown = self.songs;
    } else {
        NSMutableArray *found = [NSMutableArray array];
        for (Song *s in self.songs) {
            NSString *text = [@[s.title, s.artist, s.album, s.url.lastPathComponent, s.folder] componentsJoinedByString:@"\n"];
            BOOL all = YES;
            for (NSString *w in words) if (![text localizedStandardContainsString:w]) { all = NO; break; }
            if (all) [found addObject:s];
        }
        self.shown = found;
    }
    [self.table reloadData];

    // The same objects if they are still there (a song can be in a playlist twice), otherwise the same songs.
    NSSet *ids = [NSSet setWithArray:[keep valueForKey:@"trackID"]];
    NSHashTable *objects = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (Song *s in keep) [objects addObject:s];
    NSIndexSet *rows = [self.shown indexesOfObjectsPassingTest:^BOOL(Song *s, NSUInteger i, BOOL *stop) { return [objects containsObject:s]; }];
    if (rows.count == 0 && keep.count) {
        rows = [self.shown indexesOfObjectsPassingTest:^BOOL(Song *s, NSUInteger i, BOOL *stop) { return [ids containsObject:s.trackID]; }];
    }
    [self.table selectRowIndexes:rows byExtendingSelection:NO];
    [self updateButtons];
}

- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object == self.search) [self filterKeeping:[self selectedSongs]];
}

- (void)updateButtons {
    BOOL list = self.listID != nil, ready = list && !self.loading;
    BOOL some = self.table.selectedRowIndexes.count > 0;
    self.removeList.enabled = list && !self.progress;
    self.upButton.enabled = self.downButton.enabled = ready && some && !self.searching;
    self.addButton.enabled = ready;
    self.removeButton.enabled = ready && some;
    self.numberedCopyButton.enabled = self.renameButton.enabled = ready && self.songs.count > 0 && !self.progress;

    if (self.progress) { self.status.stringValue = self.progress; return; }
    NSTimeInterval total = 0;
    for (Song *s in self.shown) total += s.duration;
    self.status.stringValue = self.loading ? @"Loading…"
        : [NSString stringWithFormat:@"%lu %@, %@", (unsigned long)self.shown.count, self.shown.count == 1 ? @"song" : @"songs", FormatTime(total)];
}

- (void)playerChanged {
    if (!self.panel.window.visible || self.panel.isHiddenOrHasHiddenAncestor) return;
    NSString *path = self.player.currentSong.path;
    BOOL playing = self.player.playing;
    if (playing == self.markedPlaying && (path == self.markedPath || [path isEqualToString:self.markedPath])) return;
    self.markedPath = path;
    self.markedPlaying = playing;
    if (self.shown.count) {
        [self.table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, self.shown.count)]
                              columnIndexes:[NSIndexSet indexSetWithIndex:[self.table columnWithIdentifier:@"number"]]];
    }
}

// ---------------------------------------------------------------- tables

- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    return t == self.sidebar ? self.sidebarItems.count : self.shown.count;
}

- (NSTableCellView *)cellIn:(NSTableView *)t identifier:(NSString *)identifier size:(CGFloat)size {
    NSTableCellView *cell = [t makeViewWithIdentifier:identifier owner:self];
    if (cell) return cell;
    CGFloat h = t.rowHeight, line = size + 6;
    cell = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 100, h)];
    cell.identifier = identifier;
    NSTextField *text = MakeLabel(NSMakeRect(2, floor((h - line) / 2), 96, line), size, NO, NSColor.controlTextColor, NSTextAlignmentLeft);
    text.lineBreakMode = NSLineBreakByTruncatingTail;
    text.autoresizingMask = NSViewWidthSizable;
    [cell addSubview:text];
    cell.textField = text;
    return cell;
}

- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    if (t == self.sidebar) {
        SidebarItem *it = self.sidebarItems[row];
        BOOL isHeader = (it.kind == SidebarKindHeader);
        NSTableCellView *cell = [self cellIn:t identifier:isHeader ? @"hdr" : (it.kind == SidebarKindPlaylist ? @"list" : @"smart") size:isHeader ? 11 : 13];
        cell.textField.stringValue = it.title;
        cell.textField.font = isHeader ? [NSFont boldSystemFontOfSize:11] : [NSFont systemFontOfSize:13];
        cell.textField.textColor = isHeader ? NSColor.secondaryLabelColor : NSColor.controlTextColor;
        cell.textField.editable = (it.kind == SidebarKindPlaylist);
        if (it.kind == SidebarKindPlaylist) {
            cell.textField.target = self;
            cell.textField.action = @selector(nameEdited:);
            cell.textField.cell.sendsActionOnEndEditing = YES;
            cell.toolTip = @"Drop songs here. Click the name again to change it.";
        } else {
            cell.toolTip = it.folderPath ?: (it.smartPlaylist ? [it.smartPlaylist rulesSummary] : nil);
        }
        return cell;
    }
    if ([column.identifier isEqualToString:@"artwork"]) {
        Song *sg = self.shown[row];
        NSImageView *iv = [t makeViewWithIdentifier:@"art" owner:self];
        if (!iv) {
            iv = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 22, 22)];
            iv.identifier = @"art";
            iv.imageScaling = NSImageScaleProportionallyUpOrDown;
        }
        iv.image = sg.hasArtwork ? [LibraryManager artworkForURL:sg.url] : nil;
        return iv;
    }
    NSString *key = column.identifier;
    Song *s = self.shown[row];
    NSTableCellView *cell = [self cellIn:t identifier:key size:13];
    NSTextField *text = cell.textField;
    BOOL current = [s.url.path isEqualToString:self.markedPath];
    text.stringValue = [self text:key of:s row:row current:current];
    text.textColor = s.exists ? NSColor.controlTextColor : NSColor.disabledControlTextColor;
    text.alignment = [@[@"number", @"duration", @"size", @"plays"] containsObject:key] ? NSTextAlignmentRight : NSTextAlignmentLeft;
    cell.toolTip = s.exists ? s.url.path : [@"This file is not there now: " stringByAppendingString:s.url.path];
    return cell;
}

- (NSString *)text:(NSString *)key of:(Song *)s row:(NSInteger)row current:(BOOL)current {
    static NSDateFormatter *dates;
    if (!dates) {
        dates = [NSDateFormatter new];
        dates.dateStyle = NSDateFormatterShortStyle;
        dates.timeStyle = NSDateFormatterShortStyle;
    }
    if ([key isEqual:@"number"]) return current ? (self.markedPlaying ? @"▶︎" : @"❚❚") : [NSString stringWithFormat:@"%ld", (long)row + 1];
    if ([key isEqual:@"title"]) return s.title;
    if ([key isEqual:@"artist"]) return s.artist;
    if ([key isEqual:@"album"]) return s.album;
    if ([key isEqual:@"duration"]) return s.duration > 0 ? FormatTime(s.duration) : @"";
    if ([key isEqual:@"date"]) return s.fileDate > 0 ? [dates stringFromDate:[NSDate dateWithTimeIntervalSince1970:s.fileDate]] : @"";
    if ([key isEqual:@"format"]) return s.format;
    if ([key isEqual:@"size"]) return s.size > 0 ? [NSByteCountFormatter stringFromByteCount:s.size countStyle:NSByteCountFormatterCountStyleFile] : @"";
    if ([key isEqual:@"bitrate"]) return s.bitrate > 0 ? [NSString stringWithFormat:@"%ldk", (long)s.bitrate] : @"";
    if ([key isEqual:@"bpm"]) return s.bpm > 0 ? [NSString stringWithFormat:@"%.0f", s.bpm] : @"";
    if ([key isEqual:@"musicalKey"]) return s.musicalKey ?: @"";
    if ([key isEqual:@"rating"]) {
        if (s.rating <= 0) return @"";
        NSMutableString *st = [NSMutableString string];
        for (NSInteger i = 0; i < 5; i++) [st appendString:(i < s.rating ? @"★" : @"☆")];
        return st;
    }
    if ([key isEqual:@"plays"]) return s.plays > 0 ? @(s.plays).stringValue : @"";
    return s.folder;
}

- (BOOL)tableView:(NSTableView *)t shouldSelectRow:(NSInteger)row {
    if (t == self.sidebar && row >= 0 && row < (NSInteger)self.sidebarItems.count) {
        return self.sidebarItems[row].kind != SidebarKindHeader;
    }
    return YES;
}

- (void)tableViewSelectionDidChange:(NSNotification *)n {
    if (n.object == self.table) { [self updateButtons]; return; }
    NSInteger row = self.sidebar.selectedRow;
    if (row < 0 || row >= (NSInteger)self.sidebarItems.count) return;
    SidebarItem *it = self.sidebarItems[row];
    if (it.kind == SidebarKindHeader) return;
    self.activeSidebarItem = it;
    self.listID = (it.kind == SidebarKindPlaylist) ? it.playlist.playlistID : nil;
    self.search.stringValue = @"";
    [self clearSort];
    self.songs = self.shown = @[];
    [self.table reloadData];
    [self loadContents];
}

// ---------------------------------------------------------------- sorting

- (NSArray<Song *> *)sorted:(NSArray<Song *> *)songs {
    NSSortDescriptor *d = self.table.sortDescriptors.firstObject;
    if (!d) return songs;
    NSString *key = [d.key isEqual:@"date"] ? @"fileDate" : d.key;
    NSInteger sign = d.ascending ? 1 : -1;
    // Stable, so sorting by song and then by author keeps the songs of an author in order.
    return [songs sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(Song *a, Song *b) {
        id x = [a valueForKey:key], y = [b valueForKey:key];
        if (![x isKindOfClass:NSString.class]) return sign * [x compare:y];
        if ([x length] == 0 || [y length] == 0) return ([x length] == 0) - ([y length] == 0); // unknown always last
        return sign * [x localizedStandardCompare:y];
    }];
}

- (void)clearSort {
    self.settingSort = YES;
    self.table.sortDescriptors = @[];
    self.settingSort = NO;
}

- (void)tableView:(NSTableView *)t sortDescriptorsDidChange:(NSArray *)old {
    if (t != self.table || self.settingSort) return;
    NSArray<Song *> *keep = [self selectedSongs], *sorted = [self sorted:self.songs];
    if (self.listID) { // in a playlist this is its new order
        if (self.loading) [self clearSort];
        else [self edit:sorted name:@"Sort" select:keep];
        return;
    }
    self.songs = sorted;
    [self filterKeeping:keep];
}

// ---------------------------------------------------------------- editing a playlist

// Saves the new contents. Every edit goes through here, so every edit can be undone.
- (BOOL)save:(NSArray<NSNumber *> *)trackIDs in:(NSNumber *)listID name:(NSString *)undoName {
    NSArray<NSNumber *> *old = [self.playlists contentsOf:listID];
    if ([old isEqual:trackIDs]) return YES;
    if (!old || ![self.playlists setContents:trackIDs of:listID]) {
        [self tell:@"The playlist was not changed." info:@"It could not be saved."];
        return NO;
    }
    NSUndoManager *um = self.panel.window.undoManager;
    [um registerUndoWithTarget:self selector:@selector(restore:) object:@{@"list": listID, @"songs": old}];
    if (!um.undoing && !um.redoing) [um setActionName:undoName];
    return YES;
}

- (void)restore:(NSDictionary *)old {
    if (![self save:old[@"songs"] in:old[@"list"] name:@""]) return;
    [self showList:old[@"list"]];
}

// New order or fewer songs: the list on show already has all it needs.
- (void)edit:(NSArray<Song *> *)songs name:(NSString *)undoName select:(NSArray<Song *> *)keep {
    if (!self.listID || self.loading) return;
    if (![self save:[songs valueForKey:@"trackID"] in:self.listID name:undoName]) return;
    self.generation++; // a load that is on its way has the old order
    self.songs = songs;
    [self filterKeeping:keep];
    [self.player list:self.listID changedTo:[LibraryWindowController playable:songs]];
}

// row: place in the list, or NSNotFound for the end.
- (void)addFiles:(NSArray<NSURL *> *)urls to:(NSNumber *)listID at:(NSUInteger)row {
    NSArray<NSNumber *> *new = [self.library trackIDsForFiles:urls];
    if (new.count == 0) {
        [self tell:@"Nothing was added." info:@"There are no songs that Pilnigs Mp3 Player can play in what you chose."];
        return;
    }
    NSMutableArray<NSNumber *> *all = [[self.playlists contentsOf:listID] mutableCopy] ?: [NSMutableArray array];
    row = MIN(row, all.count);
    [all insertObjects:new atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(row, new.count)]];
    if (![self save:all in:listID name:@"Add Songs"]) return;
    if ([listID isEqual:self.listID]) {
        [self clearSort];
        [self loadContents];
    } else if ([listID isEqual:self.player.listID]) {
        [self.library loadSongs:listID done:^(NSArray<Song *> *songs) {
            [self.player list:listID changedTo:[LibraryWindowController playable:songs]];
        }];
    }
}

- (void)addSongs:(id)sender {
    NSNumber *listID = self.listID;
    if (!listID) return;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = p.canChooseDirectories = p.allowsMultipleSelection = YES;
    p.prompt = @"Add";
    p.message = @"Choose songs or whole folders";
    if ([p runModal] == NSModalResponseOK) [self addFiles:p.URLs to:listID at:NSNotFound];
}

- (void)removeSongs:(id)sender {
    if (!self.listID || self.loading) return;
    NSIndexSet *rows = self.table.selectedRowIndexes;
    if (rows.count == 0) return;
    NSHashTable *gone = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (Song *s in [self selectedSongs]) [gone addObject:s];
    NSMutableArray<Song *> *left = [NSMutableArray array];
    for (Song *s in self.songs) if (![gone containsObject:s]) [left addObject:s];
    [self edit:left name:@"Remove Songs" select:@[]];
    if (self.shown.count) { // so that Delete can be pressed again
        NSUInteger next = MIN(rows.firstIndex, self.shown.count - 1);
        [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:next] byExtendingSelection:NO];
    }
}

// Moves the rows so that they stand together before the row "to".
- (void)moveRows:(NSIndexSet *)rows to:(NSUInteger)to {
    if (self.searching || !self.listID || self.loading || rows.count == 0) return;
    NSArray<Song *> *moving = [self.songs objectsAtIndexes:rows];
    NSMutableArray<Song *> *list = [self.songs mutableCopy];
    [list removeObjectsAtIndexes:rows];
    NSUInteger at = to - [rows countOfIndexesInRange:NSMakeRange(0, to)];
    [list insertObjects:moving atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(at, moving.count)]];
    [self clearSort];
    [self edit:list name:@"Move" select:moving];
    [self.table scrollRowToVisible:at];
}

- (void)moveUp:(id)sender {
    NSIndexSet *rows = self.table.selectedRowIndexes;
    if (rows.count && rows.firstIndex > 0) [self moveRows:rows to:rows.firstIndex - 1];
}
- (void)moveDown:(id)sender {
    NSIndexSet *rows = self.table.selectedRowIndexes;
    if (rows.count && rows.lastIndex + 1 < self.songs.count) [self moveRows:rows to:rows.lastIndex + 2];
}

// ---------------------------------------------------------------- drag and drop

- (id<NSPasteboardWriting>)tableView:(NSTableView *)t pasteboardWriterForRow:(NSInteger)row {
    if (t != self.table) return nil;
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setString:@(row).stringValue forType:kRowType];
    [item setString:self.shown[row].url.absoluteString forType:NSPasteboardTypeFileURL];
    return item;
}

- (NSDragOperation)tableView:(NSTableView *)t validateDrop:(id<NSDraggingInfo>)info proposedRow:(NSInteger)row
       proposedDropOperation:(NSTableViewDropOperation)op {
    if (t == self.sidebar) {
        if (row < 0 || row >= (NSInteger)self.sidebarItems.count || self.sidebarItems[row].kind != SidebarKindPlaylist) return NSDragOperationNone;
        [t setDropRow:row dropOperation:NSTableViewDropOn];
        return NSDragOperationCopy;
    }
    if (!self.listID || self.loading || self.searching) return NSDragOperationNone;
    [t setDropRow:row dropOperation:NSTableViewDropAbove];
    return info.draggingSource == self.table ? NSDragOperationMove : NSDragOperationCopy;
}

- (BOOL)tableView:(NSTableView *)t acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op {
    NSPasteboard *pb = info.draggingPasteboard;
    if (t == self.table && info.draggingSource == self.table) {
        NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
        for (NSPasteboardItem *i in pb.pasteboardItems) {
            NSString *n = [i stringForType:kRowType];
            if (n && n.integerValue < (NSInteger)self.shown.count) [rows addIndex:n.integerValue];
        }
        [self moveRows:rows to:row];
        return YES;
    }
    NSArray<NSURL *> *urls = [pb readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    NSNumber *listID = t == self.sidebar ? self.sidebarItems[row].playlist.playlistID : self.listID;
    if (urls.count == 0 || !listID) return NO;
    NSUInteger at = t == self.sidebar ? NSNotFound : row;
    // After the drop is finished, because reading a big folder or a message would freeze the drag.
    dispatch_async(dispatch_get_main_queue(), ^{ [self addFiles:urls to:listID at:at]; });
    return YES;
}

// ---------------------------------------------------------------- playing

- (void)playClicked:(id)sender { [self playRow:self.table.clickedRow]; }

// Plays the whole list as it is sorted now, starting with this song.
- (void)playRow:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)self.shown.count) return;
    Song *first = self.shown[row];
    if (!first.exists) {
        [self tell:@"This song is not there now." info:first.url.path];
        return;
    }
    NSUInteger start = 0;
    for (Song *s in self.songs) {
        if (s == first) break;
        if (s.exists) start++;
    }
    [self.player playList:self.listID ?: AllSongsID() name:self.listID ? self.currentList.name : @"All songs"
                    songs:[LibraryWindowController playable:self.songs] startAt:start];
}

// ---------------------------------------------------------------- right-click menu

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSInteger row = self.table.clickedRow;
    if (row < 0) return;
    // A right click outside the selection is about the clicked song only.
    if (![self.table.selectedRowIndexes containsIndex:row]) {
        [self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    }
    [menu addItemWithTitle:@"Play" action:@selector(playClicked:) keyEquivalent:@""].target = self;
    NSMenuItem *add = [menu addItemWithTitle:@"Add to Playlist" action:NULL keyEquivalent:@""];
    add.submenu = [NSMenu new];
    for (Playlist *p in self.lists) {
        NSMenuItem *i = [add.submenu addItemWithTitle:p.name action:@selector(addSelectionToList:) keyEquivalent:@""];
        i.target = self;
        i.representedObject = p.playlistID;
    }
    if (self.lists.count) [add.submenu addItem:[NSMenuItem separatorItem]];
    [add.submenu addItemWithTitle:@"New playlist" action:@selector(addSelectionToList:) keyEquivalent:@""].target = self;
    if (self.listID) [menu addItemWithTitle:@"Remove from Playlist" action:@selector(removeSongs:) keyEquivalent:@""].target = self;
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Edit Metadata & Filenames…" action:@selector(editSelectedMetadata:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Open in Audio Editor" action:@selector(openSelectedInEditor:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Analyze BPM & Musical Key" action:@selector(analyzeSelectedSongs:) keyEquivalent:@""].target = self;
    NSMenuItem *rateItem = [menu addItemWithTitle:@"Set Rating" action:NULL keyEquivalent:@""];
    rateItem.submenu = [NSMenu new];
    for (NSInteger st = 0; st <= 5; st++) {
        NSString *t = st == 0 ? @"No Rating" : [@"★★★★★" substringToIndex:st];
        NSMenuItem *ri = [rateItem.submenu addItemWithTitle:t action:@selector(setSelectedRating:) keyEquivalent:@""];
        ri.target = self;
        ri.tag = st;
    }
    [menu addItemWithTitle:@"Toggle Needs Editing" action:@selector(toggleSelectedNeedsEditing:) keyEquivalent:@""].target = self;
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Show in Finder" action:@selector(showInFinder:) keyEquivalent:@""].target = self;
}

- (void)editSelectedMetadata:(id)sender {
    NSArray<Song *> *sel = [self selectedSongs];
    if (sel.count && self.onEditMetadata) self.onEditMetadata(sel);
}

- (void)openSelectedInEditor:(id)sender {
    Song *s = [self selectedSongs].firstObject;
    if (s.url && self.onOpenInEditor) self.onOpenInEditor(s.url);
}

- (void)analyzeSelectedSongs:(id)sender {
    NSArray<Song *> *sel = [self selectedSongs];
    if (sel.count == 0) return;
    self.status.stringValue = [NSString stringWithFormat:@"Analyzing %lu song(s)…", (unsigned long)sel.count];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        for (Song *sg in sel) {
            if (!sg.exists) continue;
            AudioAnalysisResult *ar = [AudioAnalyzer analyzeURL:sg.url error:nil];
            if (ar) [self.library saveAnalysis:ar forURL:sg.url];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
    });
}

- (void)setSelectedRating:(NSMenuItem *)item {
    for (Song *sg in [self selectedSongs]) {
        [self.library setRating:item.tag forTrackID:sg.trackID];
    }
    [self refresh];
}

- (void)toggleSelectedNeedsEditing:(id)sender {
    for (Song *sg in [self selectedSongs]) {
        [self.library setNeedsEditing:!sg.needsEditing forURL:sg.url];
    }
    [self refresh];
}

- (void)newSmartPlaylist {
    if (!self.smartPlaylists) return;
    [self show];
    NSAlert *a = [NSAlert new];
    a.messageText = @"New Smart Playlist";
    a.informativeText = @"Set a name and rule (e.g. BPM between 150 and 180, Rating >= 4, Duration < 360):";
    FlippedView *v = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 380, 108)];
    NSTextField *nameF = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 380, 24)];
    nameF.placeholderString = @"Playlist name (e.g. Running)";
    [v addSubview:nameF];

    NSPopUpButton *fieldP = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 34, 118, 26) pullsDown:NO];
    [fieldP addItemsWithTitles:@[@"bpm", @"rating", @"duration", @"plays", @"bitrate", @"year", @"genre", @"artist", @"key", @"format", @"favourite"]];
    [v addSubview:fieldP];

    NSPopUpButton *opP = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(124, 34, 92, 26) pullsDown:NO];
    [opP addItemsWithTitles:@[@"between", @">=", @">", @"<=", @"<", @"is", @"contains"]];
    [v addSubview:opP];

    NSTextField *val1 = [[NSTextField alloc] initWithFrame:NSMakeRect(222, 36, 74, 22)];
    val1.placeholderString = @"150";
    [v addSubview:val1];

    NSTextField *val2 = [[NSTextField alloc] initWithFrame:NSMakeRect(302, 36, 78, 22)];
    val2.placeholderString = @"180";
    [v addSubview:val2];

    NSTextField *hint = MakeLabel(NSMakeRect(0, 70, 380, 32), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    hint.stringValue = @"Duration is in seconds (e.g. 360 = 6 minutes). Second box is used for 'between'.";
    [v addSubview:hint];

    a.accessoryView = v;
    [a addButtonWithTitle:@"Create"];
    [a addButtonWithTitle:@"Cancel"];
    if ([a runModal] == NSAlertFirstButtonReturn) {
        NSString *nm = [nameF.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!nm.length) nm = @"Smart Playlist";
        SmartPlaylist *sp = [SmartPlaylist new];
        sp.name = nm;
        sp.matchAll = YES;
        SmartPlaylistRule *r = [SmartPlaylistRule new];
        r.field = fieldP.titleOfSelectedItem;
        r.op = opP.titleOfSelectedItem;
        r.value = val1.stringValue;
        r.value2 = val2.stringValue;
        sp.rules = @[r];
        [self.smartPlaylists saveSmartPlaylist:sp error:nil];
        [self reloadLists];
    }
}

- (void)importM3UPlaylist {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.allowedFileTypes = @[@"m3u", @"m3u8"];
    if ([p runModal] != NSModalResponseOK || !p.URL) return;
    NSString *text = [NSString stringWithContentsOfURL:p.URL encoding:NSUTF8StringEncoding error:nil];
    if (!text.length) return;
    NSURL *baseDir = p.URL.URLByDeletingLastPathComponent;
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (line.length == 0 || [line hasPrefix:@"#"]) continue;
        NSURL *u = [line hasPrefix:@"/"] ? [NSURL fileURLWithPath:line] : [baseDir URLByAppendingPathComponent:line];
        if ([[NSFileManager defaultManager] fileExistsAtPath:u.path]) [urls addObject:u.URLByStandardizingPath];
    }
    if (urls.count == 0) {
        [self tell:@"No playable songs found in playlist." info:p.URL.lastPathComponent];
        return;
    }
    Playlist *pl = [self.playlists create];
    if (!pl) return;
    NSString *name = p.URL.URLByDeletingPathExtension.lastPathComponent;
    if (name.length) [self.playlists rename:pl.playlistID to:name];
    NSArray<NSNumber *> *tids = [self.library trackIDsForFiles:urls];
    [self.playlists setContents:tids of:pl.playlistID];
    [self show];
    [self reloadLists];
    [self showList:pl.playlistID];
}

- (void)exportCurrentAsM3U8 {
    NSArray<Song *> *songs = self.shown.count ? self.shown : self.songs;
    if (songs.count == 0) return;
    NSSavePanel *sp = [NSSavePanel savePanel];
    sp.nameFieldStringValue = [NSString stringWithFormat:@"%@.m3u8", self.currentList ? self.currentList.name : @"Pilnigs Mp3 Player"];
    if ([sp runModal] != NSModalResponseOK || !sp.URL) return;
    NSMutableString *m3u = [NSMutableString stringWithString:@"#EXTM3U\n"];
    for (Song *sg in songs) {
        if (!sg.exists) continue;
        [m3u appendFormat:@"#EXTINF:%ld,%@ - %@\n%@\n",
         (long)llround(sg.duration), sg.artist.length ? sg.artist : @"Unknown", sg.title ?: @"", sg.url.path];
    }
    [m3u writeToURL:sp.URL atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)addSelectionToList:(NSMenuItem *)item {
    NSArray<Song *> *songs = [self selectedSongs];
    NSNumber *listID = item.representedObject;
    if (!listID) {
        listID = [self.playlists create].playlistID;
        if (!listID) { [self tellNoPlaylist]; return; }
        [self reloadLists];
        [self selectCurrentInSidebar];
    }
    [self addFiles:[LibraryWindowController playable:songs] to:listID at:NSNotFound];
}

- (void)showInFinder:(id)sender {
    NSArray<NSURL *> *urls = [LibraryWindowController playable:[self selectedSongs]];
    if (urls.count) [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:urls];
}

// ---------------------------------------------------------------- playlists

- (void)selectCurrentInSidebar {
    NSUInteger row = 0;
    for (NSUInteger i = 0; i < self.sidebarItems.count; i++) {
        if (self.sidebarItems[i].kind == SidebarKindPlaylist && [self.sidebarItems[i].playlist.playlistID isEqual:self.listID]) { row = i; break; }
    }
    [self.sidebar selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
}

- (void)tellNoPlaylist {
    [self tell:@"The playlist was not made." info:@"The library file could not be changed."];
}

- (void)newPlaylist {
    [self show];
    Playlist *p = [self.playlists create];
    if (!p) { [self tellNoPlaylist]; return; }
    self.search.stringValue = @"";
    [self reloadLists];
    [self showList:p.playlistID];
    NSInteger row = MAX(0, (NSInteger)self.sidebarItems.count - 1);
    [self.sidebar scrollRowToVisible:row];
    [self.sidebar editColumn:0 row:row withEvent:nil select:YES]; // type the name right away
}

- (void)nameEdited:(NSTextField *)field {
    NSInteger row = [self.sidebar rowForView:field];
    if (row < 0 || row >= (NSInteger)self.sidebarItems.count || self.sidebarItems[row].kind != SidebarKindPlaylist) return;
    Playlist *p = self.sidebarItems[row].playlist;
    NSString *name = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (name.length == 0 || [name isEqualToString:p.name]) { field.stringValue = p.name; return; }
    if ([self.playlists rename:p.playlistID to:name]) {
        p.name = name;
        field.stringValue = name;
        return;
    }
    field.stringValue = p.name;
    [self tell:@"The name was not changed." info:@"There may already be a playlist with this name."];
}

- (void)deletePlaylist:(id)sender {
    Playlist *p = self.currentList;
    if (!p) return;
    NSAlert *a = [NSAlert new];
    a.messageText = [NSString stringWithFormat:@"Delete the playlist “%@”?", p.name];
    a.informativeText = @"The song files stay where they are. The playlist cannot be brought back.";
    [a addButtonWithTitle:@"Delete playlist"];
    [a addButtonWithTitle:@"Keep it"];
    if ([a runModal] != NSAlertFirstButtonReturn) return;
    if (![self.playlists remove:p.playlistID]) {
        [self tell:@"The playlist was not deleted." info:@"The library file could not be changed."];
        return;
    }
    [self.panel.window.undoManager removeAllActionsWithTarget:self]; // they may be about this playlist
    [self reloadLists];
    [self showList:nil];
}

// ---------------------------------------------------------------- 001, 002, 003

- (NSArray<Song *> *)songsToExport {
    NSMutableArray<Song *> *there = [NSMutableArray array];
    for (Song *s in self.songs) if (s.exists) [there addObject:s];
    if (there.count == 0) [self tell:@"None of these songs is there now." info:@"Is the drive connected?"];
    return there;
}

- (NSString *)missingText:(NSArray<Song *> *)there {
    NSUInteger n = self.songs.count - there.count;
    return n ? [NSString stringWithFormat:@"\n\n%lu missing songs are left out.", (unsigned long)n] : @"";
}

- (NSString *)problemText:(NSArray<NSString *> *)problems {
    NSArray *first = problems.count > 8 ? [problems subarrayWithRange:NSMakeRange(0, 8)] : problems;
    NSString *text = [first componentsJoinedByString:@"\n"];
    return problems.count > 8 ? [text stringByAppendingFormat:@"\nand %lu more", (unsigned long)problems.count - 8] : text;
}

- (void)exportCopy:(id)sender {
    if (!self.listID || self.loading || self.progress) return;
    NSArray<Song *> *songs = [self songsToExport];
    if (songs.count == 0) return;
    NSString *name = self.currentList.name;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = NO;
    p.canChooseDirectories = p.canCreateDirectories = YES;
    p.prompt = @"Copy here";
    p.message = [NSString stringWithFormat:@"A new folder “%@” with %lu numbered songs will be made in the folder you choose.%@",
                 name, (unsigned long)songs.count, [self missingText:songs]];
    if ([p runModal] != NSModalResponseOK || !p.URL) return;

    self.progress = [NSString stringWithFormat:@"Copying 0 of %lu…", (unsigned long)songs.count];
    [self updateButtons];
    [self.exporter copy:songs intoNewFolder:name in:p.URL progress:^(NSUInteger done) {
        self.progress = [NSString stringWithFormat:@"Copying %lu of %lu…", (unsigned long)done, (unsigned long)songs.count];
        self.status.stringValue = self.progress;
    } done:^(NSURL *folder, NSUInteger copied, NSArray<NSString *> *problems) {
        self.progress = nil;
        [self updateButtons];
        if (problems.count) {
            [self tell:[NSString stringWithFormat:@"%lu of %lu songs were copied.", (unsigned long)copied, (unsigned long)songs.count]
                  info:[self problemText:problems]];
        }
        if (copied) [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[folder]];
    }];
}

- (void)exportRename:(id)sender {
    if (!self.listID || self.loading || self.progress) return;
    NSArray<Song *> *songs = [self songsToExport];
    if (songs.count == 0) return;
    NSArray<NSString *> *names = [SongExporter numberedNamesFor:songs];
    NSMutableString *preview = [NSMutableString string];
    for (NSUInteger n = 0; n < MIN(songs.count, 5); n++) {
        [preview appendFormat:@"%@\n   → %@\n", songs[n].url.lastPathComponent, names[n]];
    }
    if (songs.count > 5) [preview appendString:@"…\n"];
    NSAlert *a = [NSAlert new];
    a.messageText = [NSString stringWithFormat:@"Rename %lu files where they are?", (unsigned long)songs.count];
    a.informativeText = [NSString stringWithFormat:@"%@\nThis changes the original files, and ⌘Z does not bring the old names back.%@",
                         preview, [self missingText:songs]];
    [a addButtonWithTitle:@"Rename files"];
    [a addButtonWithTitle:@"Cancel"];
    if ([a runModal] != NSAlertFirstButtonReturn) return;

    NSArray<NSString *> *problems = nil;
    NSDictionary<NSString *, NSURL *> *moved = [self.exporter renameInPlace:songs problems:&problems];
    [self.player filesMoved:moved];
    [self loadContents];
    if (problems.count) [self tell:@"Some files were not renamed." info:[self problemText:problems]];
}

@end
