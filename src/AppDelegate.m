#import "AppDelegate.h"
#import "AudioAnalyzer.h"
#import "AudioEditorWindowController.h"
#import "BookmarkManager.h"
#import "Controls.h"
#import "Database.h"
#import "DestinationManager.h"
#import "DuplicateFinderWindowController.h"
#import "EffectsWindowController.h"
#import "HistoryView.h"
#import "LibraryWindowController.h"
#import "MainWindowController.h"
#import "MetadataEditorWindowController.h"
#import "MetadataManager.h"
#import "OrganiserWindowController.h"
#import "PlayerController.h"
#import "QualityInspectorWindowController.h"
#import "ShortcutManager.h"
#import "SmartPlaylistManager.h"
#import "SortSessionManager.h"
#import "SoundManager.h"
#import "ToolsWindows.h"

@interface AppDelegate () <PlayerControllerDelegate, NSMenuItemValidation>
@property (strong) Database *database;
@property (strong) DestinationManager *destinations;
@property (strong) SortSessionManager *sessions;
@property (strong) HistoryManager *history;
@property (strong) PlayerController *player;
@property (strong) MainWindowController *main;
@property (strong) LibraryWindowController *libraryWindow;
@property (strong) HistoryWindowController *historyWindow;
@property (strong) OrganiserWindowController *organiserWindow;
@property (strong) SoundManager *sound;
@property (strong) LibraryManager *library;
@property (strong) FileOrganizer *organizer;
@property (strong) MetadataManager *metadataManager;
@property (strong) SmartPlaylistManager *smartPlaylists;
@property (strong) BookmarkManager *bookmarkManager;
@property (strong) ShortcutManager *shortcutManager;
@property (strong) AudioEditorWindowController *editorWindow;
@property (strong) DuplicateFinderWindowController *duplicateWindow;
@property (strong) MetadataEditorWindowController *metadataWindow;
@property (strong) QualityInspectorWindowController *qualityWindow;
@property (strong) BookmarksWindowController *bookmarksWindow;
@property (strong) MiniPlayerWindowController *miniWindow;
@property (strong) StatsWindowController *statsWindow;
@property (strong) ShortcutsWindowController *shortcutsWindow;
@property BOOL alwaysOnTop;
@property NSInteger appearanceMode; // 0 = Light Classic, 1 = Dark, 2 = System
@property (strong) NSMutableDictionary<NSString *, NSMenuItem *> *shortcutMenuItems;
@property (strong) EffectsWindowController *effectsWindow;
@property (copy) NSString *lastEffectsSongPath;
@property (strong) NSNumber *lastEffectsLoudness;
@property (strong) NSTimer *timer;
@property NSInteger ticks;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.database = [[Database alloc] initWithURL:[Database defaultURL]];
    LibraryManager *library = [[LibraryManager alloc] initWithDatabase:self.database];
    self.library = library;
    self.history = [[HistoryManager alloc] initWithDatabase:self.database library:library];
    FileOrganizer *organizer = [[FileOrganizer alloc] initWithHistory:self.history];
    self.organizer = organizer;
    self.metadataManager = [[MetadataManager alloc] initWithLibrary:library history:self.history];
    self.smartPlaylists = [[SmartPlaylistManager alloc] initWithDatabase:self.database];
    self.bookmarkManager = [[BookmarkManager alloc] initWithDatabase:self.database library:library];
    self.shortcutManager = [[ShortcutManager alloc] initWithDatabase:self.database];
    self.shortcutMenuItems = [NSMutableDictionary dictionary];
    PlaylistManager *playlists = [[PlaylistManager alloc] initWithDatabase:self.database];
    self.destinations = [[DestinationManager alloc] initWithDatabase:self.database];
    self.sessions = [[SortSessionManager alloc] initWithDatabase:self.database];
    self.sound = [[SoundManager alloc] initWithDatabase:self.database library:library];

    self.player = [[PlayerController alloc] initWithLibrary:library
                                                    history:self.history
                                                  organizer:organizer
                                               destinations:self.destinations
                                                   sessions:self.sessions
                                                  playlists:playlists
                                                      sound:self.sound];
    self.player.delegate = self;

    self.appearanceMode = [NSUserDefaults.standardUserDefaults integerForKey:@"appearanceMode"];
    [self applyAppearance];
    [self buildMenu];
    self.main = [[MainWindowController alloc] initWithStore:[[ScreenStore alloc] initWithDatabase:self.database] target:self];
    [self.main show];
    [self installKeys];

    self.libraryWindow = [[LibraryWindowController alloc] initWithLibrary:library playlists:playlists
                                                           smartPlaylists:self.smartPlaylists player:self.player
                                                                 exporter:[[SongExporter alloc] initWithLibrary:library history:self.history]];
    self.historyWindow = [[HistoryWindowController alloc] initWithHistory:self.history player:self.player];
    __weak AppDelegate *ws = self;
    self.historyWindow.onDidUndo = ^{ [ws.libraryWindow refresh]; };

    self.organiserWindow = [[OrganiserWindowController alloc] initWithDestinations:self.destinations
                                                                          sessions:self.sessions
                                                                         playlists:playlists
                                                                            player:self.player];
    self.organiserWindow.onSortSlot = ^(NSInteger slot) { [ws triggerSortSlot:slot]; };

    self.effectsWindow = [[EffectsWindowController alloc] initWithSound:self.sound player:self.player];
    self.editorWindow = [[AudioEditorWindowController alloc] initWithPlayer:self.player history:self.history];
    self.editorWindow.workspace = self.main.workspace;
    self.editorWindow.onUpdateLock = ^(NSURL *song) {
        ws.effectsWindow.panel.lockedForUpdate = [song.path isEqual:ws.player.currentSong.path];
    };
    self.effectsWindow.onWriteSong = ^(NSURL *url, BOOL update) {
        [ws.editorWindow writeSong:url update:update];
    };
    self.duplicateWindow = [[DuplicateFinderWindowController alloc] initWithLibrary:library organizer:organizer destinations:self.destinations player:self.player];
    self.duplicateWindow.onDidChangeLibrary = ^{ [ws.libraryWindow refresh]; };
    self.metadataWindow = [[MetadataEditorWindowController alloc] initWithMetadataManager:self.metadataManager];
    self.metadataWindow.onDidUpdateSongs = ^(NSDictionary<NSString *, NSURL *> *renamed) {
        if (renamed.count) [ws.player filesMoved:renamed];
        [ws.libraryWindow refresh];
    };
    self.qualityWindow = [[QualityInspectorWindowController alloc] initWithLibrary:library organizer:organizer destinations:self.destinations player:self.player];
    self.qualityWindow.onOpenInEditor = ^(NSURL *u) { [ws.editorWindow show]; [ws.editorWindow loadSongURL:u]; };
    self.qualityWindow.onDidChangeLibrary = ^{ [ws.libraryWindow refresh]; };
    self.bookmarksWindow = [[BookmarksWindowController alloc] initWithBookmarks:self.bookmarkManager player:self.player];
    self.miniWindow = [[MiniPlayerWindowController alloc] initWithPlayer:self.player];
    self.main.onShow = ^{ [ws.miniWindow.window orderOut:nil]; };
    self.miniWindow.onExpandToMain = ^{ [ws.main show]; };
    self.libraryWindow.onShow = ^(DockContent *panel) {
        [ws.main show];
        [ws.main.workspace showPanel:PanelLibrary content:panel];
    };
    self.editorWindow.onShow = ^(DockContent *panel) {
        [ws.main show];
        [ws.main.workspace showPanel:PanelEditor content:panel];
    };
    self.effectsWindow.onShow = ^(DockContent *panel) {
        [ws.main show];
        [ws.main.workspace showPanel:PanelEffects content:panel];
        [ws.editorWindow playerChanged];
    };
    self.statsWindow = [[StatsWindowController alloc] initWithLibrary:library];
    self.shortcutsWindow = [[ShortcutsWindowController alloc] initWithShortcuts:self.shortcutManager];
    self.shortcutsWindow.onDidChangeShortcuts = ^{ [ws applyConfiguredShortcuts]; };

    self.libraryWindow.onEditMetadata = ^(NSArray<Song *> *songs) { [ws.metadataWindow showForSongs:songs]; };
    self.libraryWindow.onOpenInEditor = ^(NSURL *u) { [ws.editorWindow show]; [ws.editorWindow loadSongURL:u]; };
    self.main.onDropFiles = ^(NSArray<NSURL *> *urls) { [ws handleDroppedFiles:urls]; };

    // USB drive mount/unmount handling
    NSNotificationCenter *wsNC = [NSWorkspace sharedWorkspace].notificationCenter;
    [wsNC addObserver:self selector:@selector(volumeDidChange:) name:NSWorkspaceDidMountNotification object:nil];
    [wsNC addObserver:self selector:@selector(volumeDidChange:) name:NSWorkspaceDidUnmountNotification object:nil];
    [self applyConfiguredShortcuts];

    [self restoreLastSession:library playlists:playlists];
    [library readNewTags];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [NSApp activateIgnoringOtherApps:YES];

    if (self.database.problem) {
        [self tell:self.database.available ? @"Your library was started again." : @"History and your own screen are not available."
              info:self.database.problem];
    }
}

- (void)restoreLastSession:(LibraryManager *)library playlists:(PlaylistManager *)playlists {
    NSNumber *last = self.player.lastListID;
    NSString *name = [last isEqual:AllSongsID()] ? @"All songs" : nil;
    for (Playlist *p in last ? [playlists all] : @[]) if ([p.playlistID isEqual:last]) name = p.name;
    if (!name) { [self.player restoreLastFolder]; return; }
    [library loadSongs:[last isEqual:AllSongsID()] ? nil : last done:^(NSArray<Song *> *songs) {
        if (self.player.hasSongs) return; // the user was faster
        NSArray<NSURL *> *urls = [LibraryWindowController playable:songs];
        if (urls.count) [self.player restoreList:last name:name songs:urls];
        else [self.player restoreLastFolder];
    }];
}

- (void)tick {
    [self.player tickPlaybackAssist];
    [self playerDidChange];
    if (++self.ticks % 20 == 0 && self.player.playing) [self.player savePosition]; // every 5 seconds
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a {
    if (self.editorWindow.writing) {
        [self.main show];
        return NSTerminateCancel;
    }
    if (![self.libraryWindow mayClose]) {
        [self.main show]; // it may have been closed already
        return NSTerminateCancel;
    }
    return [self.main mayClose] ? NSTerminateNow : NSTerminateCancel;
}

- (void)applicationWillTerminate:(NSNotification *)n {
    [self.timer invalidate];
    [self.player savePosition];
    [self.database close];
}

- (void)playerDidChange {
    PlayerState *st = [self.player state];
    [self.main refresh:st];
    [self.miniWindow refresh:st];
    [self.libraryWindow playerChanged];
    [self.editorWindow playerChanged];
    NSString *curPath = self.player.currentSong.path ?: @"";
    NSNumber *curLoud = self.player.currentSongLoudnessDB;
    BOOL songChanged = ![curPath isEqualToString:self.lastEffectsSongPath ?: @""];
    BOOL loudChanged = (curLoud != self.lastEffectsLoudness && ![curLoud isEqual:self.lastEffectsLoudness]);
    if (songChanged || loudChanged) {
        self.lastEffectsSongPath = curPath;
        self.lastEffectsLoudness = curLoud;
        [self.effectsWindow refresh];
        [self.bookmarksWindow refresh];
    }
}

- (void)tell:(NSString *)message info:(NSString *)info {
    NSAlert *a = [NSAlert new];
    a.messageText = message;
    a.informativeText = info ?: @"";
    [a runModal];
}

// ---------------------------------------------------------------- menu and keys

- (void)buildMenu {
    NSMenu *bar = [NSMenu new];

    NSMenu *app = [self addMenu:@"Pilnigs Mp3 Player" to:bar];
    [app addItemWithTitle:@"Choose Folder…" action:@selector(chooseFolder:) keyEquivalent:@"o"].target = self;
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:@"Quit Pilnigs Mp3 Player" action:@selector(terminate:) keyEquivalent:@"q"];

    // No target: these go to whatever is selected (a text field, the screen editor, library, or AppDelegate undo).
    NSMenu *edit = [self addMenu:@"Edit" to:bar];
    [edit addItemWithTitle:@"Undo" action:NSSelectorFromString(@"undo:") keyEquivalent:@"z"];
    NSMenuItem *redo = [edit addItemWithTitle:@"Redo" action:NSSelectorFromString(@"redo:") keyEquivalent:@"z"];
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [edit addItem:[NSMenuItem separatorItem]];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];

    NSMenu *lib = [self addMenu:@"Library" to:bar];
    [lib addItemWithTitle:@"Show Library" action:@selector(showLibrary:) keyEquivalent:@"l"].target = self;
    [lib addItemWithTitle:@"New Playlist" action:@selector(newPlaylist:) keyEquivalent:@"n"].target = self;
    [lib addItemWithTitle:@"New Smart Playlist…" action:@selector(newSmartPlaylist:) keyEquivalent:@""].target = self;
    [lib addItem:[NSMenuItem separatorItem]];
    [lib addItemWithTitle:@"Import M3U / M3U8 Playlist…" action:@selector(importM3U:) keyEquivalent:@""].target = self;
    [lib addItemWithTitle:@"Export Current List as M3U8…" action:@selector(exportM3U:) keyEquivalent:@""].target = self;
    [lib addItemWithTitle:@"Refresh Library" action:@selector(refreshLibrary:) keyEquivalent:@"r"].target = self;
    [lib addItem:[NSMenuItem separatorItem]];
    NSEventModifierFlags optCmd = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    NSMenuItem *shuffle = [lib addItemWithTitle:@"Shuffle" action:@selector(toggleShuffle:) keyEquivalent:@"s"];
    NSMenuItem *repeat = [lib addItemWithTitle:@"Repeat" action:@selector(toggleRepeat:) keyEquivalent:@"r"];
    for (NSMenuItem *i in @[shuffle, repeat]) { i.target = self; i.keyEquivalentModifierMask = optCmd; }

    NSMenu *audioEditorMenu = [self addMenu:@"Audio Editor" to:bar];
    NSMenuItem *openEd = [audioEditorMenu addItemWithTitle:@"Open Audio Editor…" action:@selector(showEditor:) keyEquivalent:@"a"];
    openEd.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    openEd.target = self;
    self.shortcutMenuItems[@"showEditor"] = openEd;
    [audioEditorMenu addItemWithTitle:@"Trim Selection" action:@selector(editorTrim:) keyEquivalent:@"t"].target = self;
    NSMenuItem *expEd = [audioEditorMenu addItemWithTitle:@"Export Edited Audio…" action:@selector(editorExport:) keyEquivalent:@"e"];
    expEd.target = self;
    self.shortcutMenuItems[@"exportEditor"] = expEd;

    NSMenu *effectsMenu = [self addMenu:@"Audio Effects" to:bar];
    NSMenuItem *fxItem = [effectsMenu addItemWithTitle:@"Open Audio Effects…" action:@selector(showEffects:) keyEquivalent:@"e"];
    fxItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    fxItem.target = self;
    self.shortcutMenuItems[@"showEffects"] = fxItem;
    NSMenuItem *songHist = [effectsMenu addItemWithTitle:@"Song Effects History…" action:@selector(showSongEffectsHistory:) keyEquivalent:@"h"];
    songHist.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    songHist.target = self;
    [effectsMenu addItem:[NSMenuItem separatorItem]];
    [effectsMenu addItemWithTitle:@"Enable Equaliser" action:@selector(toggleEQ:) keyEquivalent:@""].target = self;
    [effectsMenu addItemWithTitle:@"Automatic Loudness Normalisation" action:@selector(toggleNormalisation:) keyEquivalent:@""].target = self;
    [effectsMenu addItemWithTitle:@"Reset Sound to Flat" action:@selector(resetSoundToFlat:) keyEquivalent:@""].target = self;

    NSMenu *toolsMenu = [self addMenu:@"Tools" to:bar];
    NSMenuItem *organiseRoot = [toolsMenu addItemWithTitle:@"Organise Music" action:NULL keyEquivalent:@""];
    organiseRoot.submenu = [NSMenu new];
    [organiseRoot.submenu addItemWithTitle:@"Quick Sort & Destinations…" action:@selector(showOrganiser:) keyEquivalent:@"k"].target = self;
    [organiseRoot.submenu addItemWithTitle:@"Show History…" action:@selector(showHistory:) keyEquivalent:@"y"].target = self;
    [organiseRoot.submenu addItem:[NSMenuItem separatorItem]];
    [organiseRoot.submenu addItemWithTitle:@"Mark as Favourite" action:@selector(toggleFavourite:) keyEquivalent:@""].target = self;
    [organiseRoot.submenu addItemWithTitle:@"Move to Rejected" action:@selector(deleteCurrent:) keyEquivalent:@""].target = self;
    [organiseRoot.submenu addItemWithTitle:@"Undo Last Sort Action" action:@selector(undoDelete:) keyEquivalent:@""].target = self;
    [organiseRoot.submenu addItem:[NSMenuItem separatorItem]];
    [organiseRoot.submenu addItemWithTitle:@"Automatically Play Next After Sorting" action:@selector(toggleAutoPlayNext:) keyEquivalent:@""].target = self;
    [organiseRoot.submenu addItemWithTitle:@"Reset Sorting Session" action:@selector(resetSortSession:) keyEquivalent:@""].target = self;

    NSMenuItem *qpItem = [toolsMenu addItemWithTitle:@"Quick Preview Mode" action:@selector(toggleQuickPreview:) keyEquivalent:@"p"];
    qpItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    qpItem.target = self;
    self.shortcutMenuItems[@"quickPreview"] = qpItem;
    [toolsMenu addItemWithTitle:@"Three-Part Quick Preview (Intro / Mid / End)" action:@selector(toggleThreePartPreview:) keyEquivalent:@""].target = self;
    [toolsMenu addItem:[NSMenuItem separatorItem]];
    [toolsMenu addItemWithTitle:@"Set A–B Repeat Start (Point A)" action:@selector(setABPointA:) keyEquivalent:@"["].target = self;
    [toolsMenu addItemWithTitle:@"Set A–B Repeat End (Point B)" action:@selector(setABPointB:) keyEquivalent:@"]"].target = self;
    [toolsMenu addItemWithTitle:@"Clear A–B Repeat" action:@selector(clearABRepeat:) keyEquivalent:@"\\"].target = self;
    [toolsMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *bmItem = [toolsMenu addItemWithTitle:@"Bookmarks & Notes…" action:@selector(showBookmarks:) keyEquivalent:@"b"];
    bmItem.target = self;
    self.shortcutMenuItems[@"showBookmarks"] = bmItem;
    [toolsMenu addItemWithTitle:@"Gapless Playback" action:@selector(toggleGapless:) keyEquivalent:@""].target = self;
    NSMenuItem *sleepRoot = [toolsMenu addItemWithTitle:@"Sleep Timer" action:NULL keyEquivalent:@""];
    sleepRoot.submenu = [NSMenu new];
    [sleepRoot.submenu addItemWithTitle:@"Off" action:@selector(sleepTimerOff:) keyEquivalent:@""].target = self;
    [sleepRoot.submenu addItemWithTitle:@"Stop After Current Song" action:@selector(sleepTimerAfterSong:) keyEquivalent:@""].target = self;
    for (NSNumber *mins in @[@15, @30, @45, @60]) {
        NSMenuItem *si = [sleepRoot.submenu addItemWithTitle:[NSString stringWithFormat:@"%ld Minutes", (long)mins.integerValue]
                                                      action:@selector(sleepTimerMinutes:) keyEquivalent:@""];
        si.target = self;
        si.tag = mins.integerValue;
    }

    NSMenuItem *dupItem = [toolsMenu addItemWithTitle:@"Duplicate Finder…" action:@selector(showDuplicates:) keyEquivalent:@"d"];
    dupItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    dupItem.target = self;
    self.shortcutMenuItems[@"findDuplicates"] = dupItem;
    NSMenuItem *metaItem = [toolsMenu addItemWithTitle:@"Metadata & Filename Editor…" action:@selector(showMetadataEditor:) keyEquivalent:@"i"];
    metaItem.target = self;
    self.shortcutMenuItems[@"editMetadata"] = metaItem;
    NSMenuItem *qualItem = [toolsMenu addItemWithTitle:@"Music Quality Inspector…" action:@selector(showQualityInspector:) keyEquivalent:@"q"];
    qualItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    qualItem.target = self;
    self.shortcutMenuItems[@"inspectQuality"] = qualItem;
    [toolsMenu addItem:[NSMenuItem separatorItem]];
    [toolsMenu addItemWithTitle:@"Analyze Library BPM & Musical Key" action:@selector(analyzeLibrary:) keyEquivalent:@""].target = self;
    [toolsMenu addItemWithTitle:@"Playback Statistics…" action:@selector(showStats:) keyEquivalent:@""].target = self;
    [toolsMenu addItemWithTitle:@"Keyboard Shortcuts…" action:@selector(showShortcuts:) keyEquivalent:@""].target = self;

    NSMenu *viewMenu = [self addMenu:@"View" to:bar];
    NSMenuItem *screenRoot = [viewMenu addItemWithTitle:@"Screen Layout" action:NULL keyEquivalent:@""];
    screenRoot.submenu = [NSMenu new];
    NSMenuItem *change = [screenRoot.submenu addItemWithTitle:@"Edit Screen…" action:@selector(editScreen:) keyEquivalent:@"e"];
    change.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    change.target = self;
    [viewMenu addItemWithTitle:@"Simple Mode" action:@selector(modeSimple:) keyEquivalent:@"1"].target = self;
    [viewMenu addItemWithTitle:@"Library Mode" action:@selector(modeLibrary:) keyEquivalent:@"2"].target = self;
    [viewMenu addItemWithTitle:@"Editor Mode" action:@selector(modeEditor:) keyEquivalent:@"3"].target = self;
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *miniItem = [viewMenu addItemWithTitle:@"Mini Player" action:@selector(showMiniPlayer:) keyEquivalent:@"m"];
    miniItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    miniItem.target = self;
    self.shortcutMenuItems[@"miniPlayer"] = miniItem;
    NSMenuItem *topItem = [viewMenu addItemWithTitle:@"Always on Top" action:@selector(toggleAlwaysOnTop:) keyEquivalent:@"t"];
    topItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    topItem.target = self;
    self.shortcutMenuItems[@"alwaysOnTop"] = topItem;
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *appRoot = [viewMenu addItemWithTitle:@"Appearance" action:NULL keyEquivalent:@""];
    appRoot.submenu = [NSMenu new];
    NSArray *modes = @[@"Light (Classic)", @"Dark", @"Follow System"];
    for (NSInteger i = 0; i < (NSInteger)modes.count; i++) {
        NSMenuItem *mi = [appRoot.submenu addItemWithTitle:modes[i] action:@selector(setAppearanceModeMenu:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = i;
    }

    NSApp.mainMenu = bar;
}

- (NSMenu *)addMenu:(NSString *)title to:(NSMenu *)bar {
    NSMenuItem *item = [bar addItemWithTitle:title action:NULL keyEquivalent:@""];
    item.submenu = [[NSMenu alloc] initWithTitle:title];
    return item.submenu;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(toggleShuffle:)) {
        item.state = self.player.shuffle ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (item.action == @selector(toggleRepeat:)) {
        item.title = self.player.repeatMode == RepeatOne ? @"Repeat: one song" : self.player.repeatMode == RepeatAll ? @"Repeat: all" : @"Repeat: off";
    }
    if (item.action == @selector(toggleAutoPlayNext:)) {
        item.state = self.destinations.autoPlayNext ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (item.action == @selector(toggleFavourite:)) {
        item.title = self.player.currentIsFavourite ? @"Remove from Favourites" : @"Mark as Favourite";
        return self.player.hasSongs;
    }
    if (item.action == @selector(deleteCurrent:)) {
        return self.player.hasSongs;
    }
    if (item.action == @selector(undoDelete:) || item.action == @selector(undo:)) {
        return [self.history latestUndoableEntry] != nil;
    }
    if (item.action == @selector(toggleEQ:)) {
        item.state = self.player.activeEffects.eqEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (item.action == @selector(toggleNormalisation:)) {
        item.state = self.player.activeEffects.normalizeEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (item.action == @selector(resetSortSession:)) {
        return !self.player.listID && self.player.folder != nil;
    }
    if (item.action == @selector(toggleQuickPreview:)) item.state = self.player.quickPreviewEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(toggleThreePartPreview:)) item.state = self.player.quickPreviewThreePart ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(toggleGapless:)) item.state = self.player.gaplessEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(toggleAlwaysOnTop:)) item.state = self.alwaysOnTop ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.action == @selector(setAppearanceModeMenu:)) item.state = (item.tag == self.appearanceMode) ? NSControlStateValueOn : NSControlStateValueOff;
    return YES;
}

- (void)installKeys {
    __weak AppDelegate *ws = self;
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *e) {
        if (!NSApp.modalWindow && e.window == ws.main.window) {
            NSView *hit = [e.window.contentView hitTest:e.locationInWindow];
            if ([hit isKindOfClass:BigButton.class] || [hit isKindOfClass:SeekBar.class] ||
                [ws.main.workspace containsResponder:hit inPanel:PanelEditor]) {
                [e.window makeFirstResponder:nil];
            }
        }
        return e;
    }];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        NSWindow *win = e.window;
        if (!win || win.attachedSheet || [win.firstResponder isKindOfClass:NSTextView.class]) return e;
        BOOL isMain = win == ws.main.window;
        BOOL isOrg = win == ws.organiserWindow.window;
        BOOL isMini = win == ws.miniWindow.window;
        if (!isMain && !isOrg && !isMini) return e;
        NSString *chars = e.charactersIgnoringModifiers.lowercaseString;
        PlayerWorkspace *workspace = ws.main.workspace;
        NSEventModifierFlags mods = e.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption);
        if (isMain && (mods == NSEventModifierFlagCommand || mods == NSEventModifierFlagControl)) {
            if ([@[@"+",@"=",@"-",@"0"] containsObject:chars]) {
                [workspace adjustZoom:[chars isEqual:@"0"] ? 0 : [chars isEqual:@"-"] ? -1 : 1];
                return nil;
            }
        }
        if ((isMain || isMini) && mods == NSEventModifierFlagCommand) {
            if (e.keyCode == 123) { [ws prev:nil]; return nil; }
            if (e.keyCode == 124) { [ws next:nil]; return nil; }
        }
        BOOL editing = isMain && [workspace isOpen:PanelEditor];
        if (editing && mods == NSEventModifierFlagCommand && [chars isEqual:@"z"] &&
            !(e.modifierFlags & NSEventModifierFlagShift) &&
            ![workspace containsResponder:win.firstResponder inPanel:PanelLibrary]) {
            [ws.editorWindow undoEdit:nil]; return nil;
        }
        if (mods) return e;
        if (isMain && [win.firstResponder isKindOfClass:NSTableView.class] &&
            !(editing && (e.keyCode == 123 || e.keyCode == 124))) return e;
        if (editing) {
            switch (e.keyCode) {
                case 49: [ws.editorWindow togglePreview:nil]; return nil;
                case 123: [ws.editorWindow seekBy:-3]; return nil;
                case 124: [ws.editorWindow seekBy:3]; return nil;
                case 126: [ws volumeUp:nil]; return nil;
                case 125: [ws volumeDown:nil]; return nil;
            }
            if ([chars isEqual:@"0"] || [chars isEqual:@"i"]) [ws.editorWindow setStartPoint:nil];
            else if ([chars isEqual:@"1"] || [chars isEqual:@"o"]) [ws.editorWindow setEndPoint:nil];
            else if ([chars isEqual:@"l"]) [ws.editorWindow toggleLoopSelection:nil];
            else if ([chars isEqual:@"+"] || [chars isEqual:@"="]) [ws.editorWindow zoomIn:nil];
            else if ([chars isEqual:@"-"]) [ws.editorWindow zoomOut:nil];
            else return e;
            return nil;
        }
        if (isMini && (e.keyCode == 126 || e.keyCode == 125)) {
            [ws.player changeVolumeBy:e.keyCode == 126 ? .1f : -.1f];
            return nil;
        }
        switch (e.keyCode) {
            case 49:  [ws togglePlay:nil]; return nil; // space
            case 123: [ws prev:nil];       return nil; // left
            case 124: [ws next:nil];       return nil; // right
            case 126: if (isMain) { [ws volumeUp:nil];   return nil; } break; // up
            case 125: if (isMain) { [ws volumeDown:nil]; return nil; } break; // down
        }

        if (isMini) return e;
        if (chars.length == 1) {
            unichar ch = [chars characterAtIndex:0];
            if (ch >= '0' && ch <= '9') {
                [ws triggerSortSlot:(NSInteger)(ch - '0')];
                return nil;
            }
            if (ch == 'f') {
                [ws toggleFavourite:nil];
                return nil;
            }
        }
        return e;
    }];
}

// ---------------------------------------------------------------- actions of the buttons (see ControlCatalog.m)

- (void)togglePlay:(id)sender { [self.player togglePlay]; }
- (void)stopPlayback:(id)sender {
    [self.editorWindow pausePreview];
    [self.player stop];
}
- (void)next:(id)sender { [self.player next]; }
- (void)prev:(id)sender { [self.player previous]; }
- (void)volumeUp:(id)sender { [self.player changeVolumeBy:0.1f]; }
- (void)volumeDown:(id)sender { [self.player changeVolumeBy:-0.1f]; }
- (void)seek:(SeekBar *)sender { [self.player seekToFraction:sender.position]; }
- (void)toggleShuffle:(id)sender { self.player.shuffle = !self.player.shuffle; }
- (void)toggleRepeat:(id)sender { self.player.repeatMode = (self.player.repeatMode + 1) % 3; } // off, all, one
- (void)showLibrary:(id)sender { [self.libraryWindow show]; }
- (void)newPlaylist:(id)sender { [self.libraryWindow newPlaylist]; }
- (void)showHistory:(id)sender { [self.historyWindow show]; }
- (void)showOrganiser:(id)sender { [self.organiserWindow show]; }
- (void)showEffects:(id)sender { [self.effectsWindow show]; }
- (void)showSongEffectsHistory:(id)sender { [self.effectsWindow showHistorySection]; }
- (void)toggleEQ:(id)sender {
    AudioEffectSettings *s = [self.player.activeEffects copy] ?: [AudioEffectSettings flatSettings];
    s.eqEnabled = !s.eqEnabled;
    [self.player commitEffects:s
              recordChangeKind:@"eq"
                        params:@{@"eqEnabled": @(s.eqEnabled), @"bands": s.eqBands, @"presetName": s.presetName ?: @"Custom"}
                         label:s.eqEnabled ? @"Equaliser: On" : @"Equaliser: Off"];
    [self.effectsWindow refresh];
}
- (void)toggleNormalisation:(id)sender {
    AudioEffectSettings *s = [self.player.activeEffects copy] ?: [AudioEffectSettings flatSettings];
    s.normalizeEnabled = !s.normalizeEnabled;
    [self.player commitEffects:s
              recordChangeKind:@"normalize"
                        params:@{@"normalizeEnabled": @(s.normalizeEnabled)}
                         label:s.normalizeEnabled ? @"Loudness normalisation: On" : @"Loudness normalisation: Off"];
    [self.effectsWindow refresh];
}
- (void)resetSoundToFlat:(id)sender {
    AudioEffectSettings *flat = [AudioEffectSettings flatSettings];
    [self.player commitEffects:flat
              recordChangeKind:@"snapshot"
                        params:[flat toDictionary]
                         label:@"Reset to Flat"];
    [self.effectsWindow refresh];
}
- (void)toggleFavourite:(id)sender { [self.player toggleFavouriteCurrent]; [self.libraryWindow refresh]; }
- (void)toggleAutoPlayNext:(id)sender { self.destinations.autoPlayNext = !self.destinations.autoPlayNext; }
- (void)resetSortSession:(id)sender { [self.player resetCurrentSortSession]; }
- (void)editScreen:(id)sender { [self.main show]; [self.main editScreen]; }

- (void)chooseFolder:(id)sender {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseDirectories = YES;
    p.canChooseFiles = NO;
    p.allowsMultipleSelection = NO;
    p.prompt = @"Play this folder";
    p.message = @"Choose the USB drive (or a folder) with the songs";
    p.directoryURL = self.player.folder ?: [NSURL fileURLWithPath:@"/Volumes" isDirectory:YES];
    [p beginWithCompletionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && p.URL) [self.player openFolder:p.URL];
    }];
}

- (void)triggerSortSlot:(NSInteger)slot {
    if (!self.player.hasSongs) return;
    BOOL needsConfig = NO;
    NSError *err = nil;
    if ([self.player sortCurrentToSlot:slot needsConfiguration:&needsConfig error:&err]) {
        [self.libraryWindow refresh];
        return;
    }
    if (needsConfig) {
        SortDestination *d = [self.destinations destinationForSlot:slot];
        if (d.action == DestinationActionPlaylist) {
            [self.organiserWindow show];
            [self tell:[NSString stringWithFormat:@"Choose a playlist for key %@ (%@).", d.keyLabel, d.name]
                  info:@"Pick a playlist in the Quick Sort & Destinations window, then press the key again."];
            return;
        }
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.canChooseDirectories = YES;
        p.canChooseFiles = NO;
        p.canCreateDirectories = YES;
        p.allowsMultipleSelection = NO;
        p.prompt = @"Set destination";
        p.message = [NSString stringWithFormat:@"Choose destination folder for key %@ (%@)", d.keyLabel, d.name];
        if (self.player.folder) p.directoryURL = self.player.folder;
        NSURL *song = self.player.currentSong;
        [p beginWithCompletionHandler:^(NSModalResponse result) {
            if (result != NSModalResponseOK || !p.URL) return;
            d.folderPath = p.URL.URLByStandardizingPath.path;
            [self.destinations saveDestination:d];
            // Never move the new track when playback advanced during folder selection.
            if (![self.player.currentSong.path isEqual:song.path]) return;
            NSError *err2 = nil;
            if (![self.player sortCurrentToSlot:slot needsConfiguration:nil error:&err2] && err2) {
                [self tell:@"Could not sort this song." info:err2.localizedDescription];
            }
            [self.libraryWindow refresh];
        }];
        return;
    }
    if (err) [self tell:@"Could not sort this song." info:err.localizedDescription];
}

// Moves the song to the configurable Rejected folder (no permanent-deletion fallback).
- (void)deleteCurrent:(id)sender {
    NSError *err = nil;
    if (![self.player rejectCurrentAndAdvance:YES error:&err]) {
        [self tell:@"Could not move this song to the Rejected folder."
              info:err.localizedDescription ?: @"The song was kept where it is."];
    }
    [self.libraryWindow refresh];
}

- (void)undo:(id)sender {
    [self undoDelete:sender];
}

- (void)undoDelete:(id)sender {
    NSError *err = nil;
    if (![self.player undoLastAction:&err]) {
        [self tell:@"Could not undo the last action."
              info:err.localizedDescription ?: @"The file may no longer be at its destination."];
    }
    [self.libraryWindow refresh];
}


// ---------------------------------------------------------------- 1.4 / 1.5 / 2.0 / Section 6 & 7 Actions

- (void)applyConfiguredShortcuts {
    for (ShortcutBinding *b in [self.shortcutManager allBindings]) {
        NSMenuItem *mi = self.shortcutMenuItems[b.actionID];
        if (mi) {
            mi.keyEquivalent = b.keyEquiv ?: @"";
            mi.keyEquivalentModifierMask = b.modifiers;
        }
    }
}

- (void)handleDroppedFiles:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) return;
    BOOL isDir = NO;
    if (urls.count == 1 && [[NSFileManager defaultManager] fileExistsAtPath:urls[0].path isDirectory:&isDir] && isDir) {
        [self.player openFolder:urls[0]];
        return;
    }
    NSArray<NSNumber *> *tids = [self.library trackIDsForFiles:urls];
    if (tids.count > 0) {
        NSMutableArray<NSURL *> *playable = [NSMutableArray array];
        for (NSURL *u in urls) {
            BOOL d = NO;
            if ([[NSFileManager defaultManager] fileExistsAtPath:u.path isDirectory:&d]) {
                if (d) [playable addObjectsFromArray:[self.library scanFolder:u]];
                else [playable addObject:u];
            }
        }
        if (playable.count > 0) {
            [self.player playList:AllSongsID() name:@"Dropped Files" songs:playable startAt:0];
        }
    }
}

- (void)volumeDidChange:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.library refreshLibrary];
        [self.libraryWindow refresh];
    });
}

- (void)newSmartPlaylist:(id)sender { [self.libraryWindow newSmartPlaylist]; }
- (void)importM3U:(id)sender { [self.libraryWindow importM3UPlaylist]; }
- (void)exportM3U:(id)sender { [self.libraryWindow exportCurrentAsM3U8]; }
- (void)refreshLibrary:(id)sender { [self.library refreshLibrary]; [self.libraryWindow refresh]; }

- (void)toggleQuickPreview:(id)sender { self.player.quickPreviewEnabled = !self.player.quickPreviewEnabled; }
- (void)toggleThreePartPreview:(id)sender { self.player.quickPreviewThreePart = !self.player.quickPreviewThreePart; }
- (void)setABPointA:(id)sender { [self.player setABPointA]; }
- (void)setABPointB:(id)sender { [self.player setABPointB]; }
- (void)clearABRepeat:(id)sender { [self.player clearABRepeat]; }
- (void)toggleGapless:(id)sender { self.player.gaplessEnabled = !self.player.gaplessEnabled; }
- (void)sleepTimerOff:(id)sender { [self.player cancelSleepTimer]; }
- (void)sleepTimerAfterSong:(id)sender { [self.player startSleepTimerAfterCurrentSong]; }
- (void)sleepTimerMinutes:(NSMenuItem *)sender { [self.player startSleepTimerMinutes:sender.tag]; }

- (void)showBookmarks:(id)sender { [self.bookmarksWindow show]; }
- (void)showEditor:(id)sender { [self.editorWindow show]; }
- (void)editorTrim:(id)sender { [self.editorWindow show]; [self.editorWindow trimSelection:sender]; }
- (void)editorExport:(id)sender { [self.editorWindow show]; [self.editorWindow exportEditedAudio:sender]; }

- (void)showDuplicates:(id)sender { [self.duplicateWindow show]; }
- (void)showQualityInspector:(id)sender { [self.qualityWindow show]; }
- (void)showStats:(id)sender { [self.statsWindow show]; }
- (void)showShortcuts:(id)sender { [self.shortcutsWindow show]; }

- (void)showMetadataEditor:(id)sender {
    NSArray<Song *> *sel = [self.libraryWindow selectedSongs];
    if (sel.count == 0 && self.player.currentSong) {
        NSArray<Song *> *all = [self.library allExistingSongsSync];
        for (Song *sg in all) {
            if ([sg.url.path isEqualToString:self.player.currentSong.path]) { sel = @[sg]; break; }
        }
    }
    [self.metadataWindow showForSongs:sel];
}

- (void)analyzeLibrary:(id)sender {
    NSArray<Song *> *songs = [self.library allExistingSongsSync];
    if (songs.count == 0) {
        [self tell:@"No songs in library." info:@"Open a folder or add songs first."];
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSUInteger count = 0;
        for (Song *sg in songs) {
            @autoreleasepool {
                if (sg.bpm > 0 && sg.musicalKey.length > 0 && sg.fingerprint.length >= 16) continue;
                AudioAnalysisResult *ar = [AudioAnalyzer analyzeURL:sg.url error:nil];
                if (ar) {
                    [self.library saveAnalysis:ar forURL:sg.url];
                    count++;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.libraryWindow refresh];
            [self tell:@"Library analysis complete."
                  info:[NSString stringWithFormat:@"Analysed BPM, musical key, and acoustic fingerprint for %lu song(s).", (unsigned long)count]];
        });
    });
}

// Section 7 Interface Modes
- (void)modeSimple:(id)sender  { [self.main.workspace closePanels]; [self.main show]; }
- (void)modeLibrary:(id)sender { [self.libraryWindow show]; }
- (void)modeEditor:(id)sender  { [self.editorWindow show]; }

- (void)showMiniPlayer:(id)sender {
    [self.editorWindow pausePreview];
    [self.main.window orderOut:nil];
    [self.miniWindow show];
    [self.miniWindow setAlwaysOnTop:self.alwaysOnTop];
}

- (void)toggleAlwaysOnTop:(id)sender {
    self.alwaysOnTop = !self.alwaysOnTop;
    NSWindowLevel lvl = self.alwaysOnTop ? NSFloatingWindowLevel : NSNormalWindowLevel;
    self.main.window.level = self.main.designWindow.level = lvl;
    [self.miniWindow setAlwaysOnTop:self.alwaysOnTop];
}

- (void)setAppearanceModeMenu:(NSMenuItem *)sender {
    self.appearanceMode = sender.tag;
    [NSUserDefaults.standardUserDefaults setInteger:self.appearanceMode forKey:@"appearanceMode"];
    [self applyAppearance];
}

- (void)applyAppearance {
    NSAppearance *app = nil;
    if (self.appearanceMode == 0) app = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    else if (self.appearanceMode == 1) {
        if (@available(macOS 10.14, *)) app = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    }
    NSApp.appearance = app;
    for (NSWindow *w in NSApp.windows) {
        w.appearance = nil;
        [w.contentView setNeedsDisplay:YES];
    }
}

@end
