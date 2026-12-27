#import "PlayerController.h"
#import <MediaPlayer/MediaPlayer.h>

static NSString *const kFolderKey = @"folderPath";
static NSString *const kTrackKey  = @"trackPath";
static NSString *const kVolumeKey = @"volume";
static NSString *const kListKey   = @"listID";   // missing = a folder was playing
static NSString *const kPositionKey = @"position";
static NSString *const kShuffleKey = @"shuffle";
static NSString *const kRepeatKey = @"repeat";

NSNumber *AllSongsID(void) { return @0; } // playlists start at 1

@interface PlayerController () <AudioEngineDelegate>
@property (strong) LibraryManager *library;
@property (strong) HistoryManager *history;
@property (strong) FileOrganizer *organizer;
@property (strong) DestinationManager *destinations;
@property (strong) SortSessionManager *sessions;
@property (strong) PlaylistManager *playlists;
@property (strong) SoundManager *sound;
@property BOOL songHasCustomEffects;
@property (strong) AudioEngine *engine;
@property (nonatomic) NSInteger quickPreviewStage;
@property (nonatomic) NSTimeInterval quickPreviewStageEnd;
@property (nonatomic) BOOL crossfadeTriggered;
@property (nonatomic) BOOL crossfadeFadingIn;
@property (nonatomic) double crossfadeFadeInStart;
@property (nonatomic) double sleepTimerEndAt;
@property (nonatomic) BOOL sleepAfterCurrent;
@property (copy) NSString *lastABTrackPath;

@property (strong, readwrite) NSURL *folder;
@property (strong, readwrite) NSNumber *listID;
@property (copy) NSString *listName;
@property (strong) NSMutableArray<NSURL *> *source; // the list in its own order
@property (strong) NSMutableArray<NSURL *> *tracks; // the same URL objects in playing order
@property (strong) NSMutableSet<NSString *> *movedOutPaths; // songs moved while playing (removed when leaving them)
@property NSInteger index;
@property (copy) NSString *title, *info;
@property BOOL playLogged; // this start of the song is already in the history

// Cached values so state() stays O(1) on every 0.25s tick.
@property (copy) NSString *cachedUndoText;
@property BOOL cachedFavourite;
@end

@implementation PlayerController

- (instancetype)initWithLibrary:(LibraryManager *)library
                        history:(HistoryManager *)history
                      organizer:(FileOrganizer *)organizer
                   destinations:(DestinationManager *)destinations
                       sessions:(SortSessionManager *)sessions
                      playlists:(PlaylistManager *)playlists
                          sound:(SoundManager *)sound {
    self = [super init];
    if (!self) return nil;
    self.library = library;
    self.history = history;
    self.organizer = organizer;
    self.destinations = destinations;
    self.sessions = sessions;
    self.playlists = playlists;
    self.sound = sound;
    self.tracks = [NSMutableArray array];
    self.source = [NSMutableArray array];
    self.movedOutPaths = [NSMutableSet set];
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{kVolumeKey: @0.8}];
    self.engine = [AudioEngine new];
    self.engine.delegate = self;
    _quickPreviewStart = 30.0;
    _quickPreviewLength = 15.0;
    _quickPreviewPauseOnInteract = YES;
    _gaplessEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:@"gaplessPlaybackEnabled"];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(outputDeviceChanged:)
                                                 name:AudioEngineOutputDeviceDidChangeNotification
                                               object:nil];
    [self setupRemoteMediaKeys];
    self.engine.volume = [[NSUserDefaults standardUserDefaults] floatForKey:kVolumeKey];
    if (sound) self.engine.effects = sound.globalSettings;
    _shuffle = [[NSUserDefaults standardUserDefaults] boolForKey:kShuffleKey];
    _repeatMode = MAX(RepeatOff, MIN([[NSUserDefaults standardUserDefaults] integerForKey:kRepeatKey], RepeatOne));

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshCachedStatus)
                                                 name:HistoryDidChangeNotification object:nil];
    [self refreshCachedStatus];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)changed { [self.delegate playerDidChange]; }
- (BOOL)hasSongs { return self.tracks.count > 0; }
- (BOOL)atLastSong { return self.index >= (NSInteger)self.tracks.count - 1; }

- (NSURL *)currentSong { return self.hasSongs ? self.tracks[self.index] : nil; }
- (BOOL)playing { return self.engine.playing; }
- (BOOL)currentIsFavourite { return self.cachedFavourite; }
- (NSString *)place { return self.listID ? @"list" : @"folder"; }

- (void)refreshCachedStatus {
    HistoryEntry *latest = [self.history latestUndoableEntry];
    if (latest) {
        NSString *name = latest.songName.stringByDeletingPathExtension;
        self.cachedUndoText = [NSString stringWithFormat:@"↩  Undo %@ “%@”",
                               latest.actionDisplayName.lowercaseString, name];
    } else {
        self.cachedUndoText = nil;
    }
    NSURL *cur = self.currentSong;
    self.cachedFavourite = cur ? [self.library isFavourite:cur] : NO;
    [self changed];
}

- (PlayerState *)state {
    PlayerState *s = [PlayerState new];
    s.hasSongs = self.hasSongs;
    s.loaded = self.engine.loaded;
    s.playing = self.engine.playing;
    s.canGoBack = self.hasSongs && self.index > 0;
    s.canGoForward = self.hasSongs && (!self.atLastSong || self.repeatMode == RepeatAll);
    s.shuffle = self.shuffle;
    s.repeatMode = self.repeatMode;
    s.title = self.title ?: @"";
    s.info = self.info ?: @"";
    s.folderText = self.listID ? [NSString stringWithFormat:@"Playlist: %@", self.listName] : self.folder ? [NSString stringWithFormat:@"Folder: %@", self.folder.path] : @"";
    s.currentTime = self.engine.currentTime;
    s.duration = self.engine.duration;
    s.volume = self.engine.volume;
    s.undoText = self.cachedUndoText;
    s.currentIsFavourite = self.cachedFavourite;
    s.sortProgressText = (!self.listID && self.sessions.currentSession) ? self.sessions.currentSession.summaryText : @"";
    s.effectsSummary = [self.engine.effects shortSummary];
    return s;
}

// ---------------------------------------------------------------- folder

- (NSNumber *)lastListID { return [[NSUserDefaults standardUserDefaults] objectForKey:kListKey]; }

- (NSURL *)savedFolder {
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kFolderKey];
    BOOL isDir = NO;
    BOOL there = saved && [[NSFileManager defaultManager] fileExistsAtPath:saved isDirectory:&isDir] && isDir;
    return there ? [NSURL fileURLWithPath:saved isDirectory:YES] : nil;
}

- (NSArray<NSURL *> *)scanCurrentFolder {
    NSArray<NSURL *> *excluded = [self.destinations excludedFoldersForSource:self.folder];
    return [self.library scanFolder:self.folder excludingFolders:excluded];
}

- (void)restoreLastFolder {
    NSURL *saved = [self savedFolder];
    if (!saved) { [self showEmpty:@"Press “Choose Folder” and pick the USB drive"]; return; }
    [self useFolder:saved];
    NSArray<NSURL *> *urls = [self scanCurrentFolder];
    [self.sessions openSessionForFolder:self.folder remainingUnsorted:urls.count];
    [self continueWith:urls];
}

- (void)restoreList:(NSNumber *)listID name:(NSString *)name songs:(NSArray<NSURL *> *)urls {
    self.folder = [self savedFolder]; // where "Choose Folder" starts
    [self useList:listID name:name];
    [self.sessions clearCurrentSession];
    [self continueWith:urls];
}

- (void)openFolder:(NSURL *)url {
    [self useFolder:url];
    NSArray<NSURL *> *urls = [self scanCurrentFolder];
    [self.sessions openSessionForFolder:self.folder remainingUnsorted:urls.count];
    [self.history recordFolderOpened:self.folder songCount:urls.count];
    if (urls.count == 0) {
        [self setSongs:urls startAt:0];
        [self showEmpty:@"No unsorted songs found in this folder"];
        return;
    }
    [self setSongs:urls startAt:self.shuffle ? arc4random_uniform((uint32_t)urls.count) : 0];
    [self loadCurrent];
    [self playSkippingBad];
}

- (void)playList:(NSNumber *)listID name:(NSString *)name songs:(NSArray<NSURL *> *)urls startAt:(NSUInteger)start {
    if (start >= urls.count) return;
    [self useList:listID name:name];
    [self.sessions clearCurrentSession];
    [self setSongs:urls startAt:start];
    [self loadCurrent];
    [self playSkippingBad];
}

- (void)useFolder:(NSURL *)url {
    [self.engine unload];
    [self.movedOutPaths removeAllObjects];
    self.folder = url.URLByStandardizingPath;
    self.listID = nil;
    self.listName = nil;
    [[NSUserDefaults standardUserDefaults] setObject:self.folder.path forKey:kFolderKey];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kListKey];
}

- (void)useList:(NSNumber *)listID name:(NSString *)name {
    [self.engine unload];
    [self.movedOutPaths removeAllObjects];
    self.listID = listID;
    self.listName = name;
    [[NSUserDefaults standardUserDefaults] setObject:listID forKey:kListKey];
}

// Shows the song from the last time at its last position, paused.
- (void)continueWith:(NSArray<NSURL *> *)urls {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *lastPath = [d stringForKey:kTrackKey];
    NSTimeInterval position = [d doubleForKey:kPositionKey];
    NSUInteger start = 0;
    BOOL found = NO;
    for (NSUInteger i = 0; i < urls.count && !found; i++) {
        if ([urls[i].path isEqualToString:lastPath]) { start = i; found = YES; }
    }
    [self setSongs:urls startAt:start];
    if (!self.hasSongs) {
        [self showEmpty:[NSString stringWithFormat:@"No songs found in this %@", self.place]];
        return;
    }
    if ([self loadCurrent]) {
        if (found && position > 0 && position < self.engine.duration) self.engine.currentTime = position;
        [self savePosition];
        self.info = [[self positionText] stringByAppendingString:@"   ·   press Play to continue"];
    }
    [self changed];
}

- (void)savePosition {
    if (self.engine.loaded) [[NSUserDefaults standardUserDefaults] setDouble:self.engine.currentTime forKey:kPositionKey];
}

// ---------------------------------------------------------------- list and shuffle

- (void)setSongs:(NSArray<NSURL *> *)urls startAt:(NSUInteger)start {
    self.source = [urls mutableCopy];
    self.tracks = [urls mutableCopy];
    [self.movedOutPaths removeAllObjects];
    self.index = start;
    if (self.shuffle) [self mixTracks];
}

// Random order, with the current song first.
- (void)mixTracks {
    if (!self.hasSongs) return;
    [self.tracks exchangeObjectAtIndex:0 withObjectAtIndex:self.index];
    for (NSUInteger i = self.tracks.count - 1; i > 1; i--) {
        [self.tracks exchangeObjectAtIndex:i withObjectAtIndex:1 + arc4random_uniform((uint32_t)i)];
    }
    self.index = 0;
}

- (void)setShuffle:(BOOL)shuffle {
    if (shuffle == _shuffle) return;
    _shuffle = shuffle;
    [[NSUserDefaults standardUserDefaults] setBool:shuffle forKey:kShuffleKey];
    if (self.hasSongs) {
        NSURL *current = self.currentSong;
        if (shuffle) {
            [self mixTracks];
        } else {
            self.tracks = [self.source mutableCopy];
            NSUInteger at = [self.source indexOfObjectIdenticalTo:current];
            self.index = at == NSNotFound ? 0 : at;
        }
        if (self.engine.loaded) self.info = [self positionText];
    }
    [self changed];
}

- (void)setRepeatMode:(RepeatMode)mode {
    _repeatMode = mode;
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:kRepeatKey];
    [self changed];
}

- (void)list:(NSNumber *)listID changedTo:(NSArray<NSURL *> *)urls {
    if (!self.listID || ![self.listID isEqual:listID]) return;
    if ([[urls valueForKey:@"path"] isEqual:[self.source valueForKey:@"path"]]) return;
    NSURL *current = self.currentSong;
    if (!current) { // the list was empty
        [self setSongs:urls startAt:0];
        [self loadCurrent];
        [self changed];
        return;
    }
    NSMutableArray<NSURL *> *list = [urls mutableCopy];
    NSInteger old = [self.source indexOfObjectIdenticalTo:current], at = -1;
    for (NSInteger i = 0; i < (NSInteger)list.count; i++) {
        if ([list[i].path isEqualToString:current.path] && (at < 0 || labs(i - old) < labs(at - old))) at = i;
    }
    if (at < 0) {
        at = MIN(MAX(old, 0), (NSInteger)list.count);
        [list insertObject:current atIndex:at];
    }
    [self setSongs:list startAt:at];
    if (self.engine.loaded) self.info = [self positionText];
    [self changed];
}

- (void)filesMoved:(NSDictionary<NSString *, NSURL *> *)moved {
    if (moved.count == 0) return;
    for (NSUInteger i = 0; i < self.source.count; i++) {
        NSURL *old = self.source[i], *new = moved[old.path];
        if (!new) continue;
        NSURL *own = [NSURL fileURLWithPath:new.path isDirectory:NO];
        NSUInteger at = [self.tracks indexOfObjectIdenticalTo:old];
        if (at != NSNotFound) self.tracks[at] = own;
        self.source[i] = own;
    }
    NSURL *current = self.currentSong;
    if (current) {
        self.title = current.lastPathComponent.stringByDeletingPathExtension;
        [[NSUserDefaults standardUserDefaults] setObject:current.path forKey:kTrackKey];
    }
    [self changed];
}

- (void)showEmpty:(NSString *)message {
    [self.engine unload];
    self.title = message;
    self.info = @"";
    self.cachedFavourite = NO;
    [self changed];
}

// ---------------------------------------------------------------- playback

- (NSString *)positionText {
    NSString *s = [NSString stringWithFormat:@"Song %ld of %ld", (long)self.index + 1, (long)self.tracks.count];
    NSString *dir = [self.tracks[self.index].path stringByDeletingLastPathComponent];
    if (self.listID || ![dir isEqualToString:self.folder.path]) s = [s stringByAppendingFormat:@"   ·   in “%@”", dir.lastPathComponent];
    if (self.cachedFavourite) s = [s stringByAppendingString:@"   ·   ♥"];
    return s;
}

// If the current song was moved out of the unsorted folder while playing, remove it now that we are leaving it.
- (BOOL)pruneCurrentIfMovedOut {
    if (!self.hasSongs || self.listID) return NO;
    NSURL *cur = self.tracks[self.index];
    if (![self.movedOutPaths containsObject:cur.path]) return NO;
    [self.movedOutPaths removeObject:cur.path];
    NSInteger before = 0;
    for (NSInteger i = 0; i < self.index; i++) if ([self.tracks[i] isEqual:cur]) before++;
    [self.tracks removeObject:cur];
    [self.source removeObject:cur];
    self.index -= before;
    return YES;
}

// Loads the song at self.index without playing. Returns NO if it cannot be played.
- (BOOL)loadCurrent {
    [self.engine unload];
    self.playLogged = NO;
    if (!self.hasSongs) { [self showEmpty:[NSString stringWithFormat:@"No songs left in this %@", self.place]]; return NO; }
    self.index = MAX(0, MIN(self.index, (NSInteger)self.tracks.count - 1));
    NSURL *u = self.tracks[self.index];
    self.title = u.lastPathComponent.stringByDeletingPathExtension;
    self.cachedFavourite = [self.library isFavourite:u];
    [[NSUserDefaults standardUserDefaults] setObject:u.path forKey:kTrackKey];
    [[NSUserDefaults standardUserDefaults] setDouble:0 forKey:kPositionKey];

    NSError *err = nil;
    if (![self.engine load:u error:&err]) {
        if (!err) err = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        [self.history record:HistoryPlay song:u destination:nil error:err];
        self.info = [[self positionText] stringByAppendingString:@"   ·   ⚠️ this file cannot be played"];
        return NO;
    }
    [self reloadEffectsForCurrentSong:YES];
    [self ensureLoudnessForURL:u];
    self.info = [self positionText];
    return YES;
}

- (void)startPlaying {
    [self.engine play];
    self.info = [self positionText];
    if (self.playLogged) return;
    self.playLogged = YES;
    NSURL *u = self.tracks[self.index];
    [self.library notePlayed:u];
    [self.history record:HistoryPlay song:u destination:nil error:nil];
}

// Plays the current song. If it is broken, moves forward to the next one that works.
- (void)playSkippingBad {
    while (!self.engine.loaded && !self.atLastSong) {
        self.index++;
        [self loadCurrent];
    }
    if (self.engine.loaded) [self startPlaying];
    [self changed];
}

- (void)togglePlay {
    if (!self.engine.loaded) {
        if (self.hasSongs) { [self loadCurrent]; [self playSkippingBad]; }
        return;
    }
    if (self.engine.playing) [self.engine pause];
    else [self startPlaying];
    [self changed];
}

- (void)stop {
    [self.engine rewind];
    [self savePosition];
    [self changed];
}

- (void)next {
    if (!self.hasSongs) return;
    BOOL pruned = [self pruneCurrentIfMovedOut];
    if (!self.hasSongs) { [self showEmpty:[NSString stringWithFormat:@"All songs in this %@ are sorted", self.place]]; return; }
    if (!pruned) {
        if (self.atLastSong && self.repeatMode != RepeatAll) return;
        self.index = self.atLastSong ? 0 : self.index + 1;
    } else if (self.index >= (NSInteger)self.tracks.count) {
        if (self.repeatMode == RepeatAll) self.index = 0;
        else { self.index = (NSInteger)self.tracks.count - 1; }
    }
    [self loadCurrent];
    [self playSkippingBad];
}

- (void)previous {
    if (!self.hasSongs) return;
    BOOL pruned = [self pruneCurrentIfMovedOut];
    if (!self.hasSongs) { [self showEmpty:[NSString stringWithFormat:@"No songs left in this %@", self.place]]; return; }
    if (self.index <= 0) {
        if (!pruned) return;
        self.index = 0;
    } else {
        self.index--;
    }
    [self loadCurrent];
    [self playSkippingBad];
}

- (void)audioEngineDidFinish:(AudioEngine *)engine ok:(BOOL)ok {
    if (self.sleepAfterCurrent) {
        self.sleepAfterCurrent = NO;
        [self.engine pause];
        [self.delegate playerDidChange];
        return;
    }
    if (ok && self.repeatMode == RepeatOne) {
        [self.engine rewind];
        self.playLogged = NO;
        [self startPlaying];
        [self changed];
        return;
    }
    BOOL pruned = [self pruneCurrentIfMovedOut];
    if (!self.hasSongs) {
        [self showEmpty:[NSString stringWithFormat:@"All songs in this %@ are sorted", self.place]];
        return;
    }
    if (pruned) {
        if (self.index < (NSInteger)self.tracks.count) {
            [self loadCurrent];
            [self playSkippingBad];
            return;
        }
        if (ok && self.repeatMode == RepeatAll) {
            self.index = 0;
            [self loadCurrent];
            [self playSkippingBad];
            return;
        }
        [self loadCurrent];
        self.info = [NSString stringWithFormat:@"✓ That was the last song in the %@", self.place];
        [self changed];
        return;
    }
    if (!self.atLastSong || (ok && self.repeatMode == RepeatAll)) { [self next]; return; }
    [self.engine rewind];
    self.playLogged = NO;
    self.info = [NSString stringWithFormat:@"✓ That was the last song in the %@", self.place];
    [self changed];
}

- (NSTimeInterval)playbackTime { return self.engine.currentTime; }
- (NSTimeInterval)playbackDuration { return self.engine.duration; }

- (void)seekToFraction:(double)fraction {
    if (self.engine.duration <= 0) return;
    self.engine.currentTime = fraction * self.engine.duration;
    [self changed];
}

- (void)changeVolumeBy:(float)delta {
    float v = roundf((self.engine.volume + delta) * 10) / 10.0f;
    self.engine.volume = MIN(1.0f, MAX(0.0f, v));
    [[NSUserDefaults standardUserDefaults] setFloat:self.engine.volume forKey:kVolumeKey];
    [self changed];
}

// ---------------------------------------------------------------- 1.2 Organiser & Quick Sort

- (BOOL)rejectCurrentAndAdvance:(BOOL)advance error:(NSError **)error {
    return [self sortCurrentToSlot:0 forceAdvance:advance needsConfiguration:nil error:error];
}

- (BOOL)sortCurrentToSlot:(NSInteger)slot needsConfiguration:(BOOL *)needsConfig error:(NSError **)error {
    return [self sortCurrentToSlot:slot forceAdvance:NO needsConfiguration:needsConfig error:error];
}

- (BOOL)sortCurrentToSlot:(NSInteger)slot forceAdvance:(BOOL)forceAdvance
       needsConfiguration:(BOOL *)needsConfig error:(NSError **)error {
    if (needsConfig) *needsConfig = NO;
    if (!self.hasSongs) return NO;

    SortDestination *dest = [self.destinations destinationForSlot:slot];
    if (!dest) return NO;

    NSURL *current = self.tracks[self.index];
    BOOL shouldAdvance = forceAdvance || self.destinations.autoPlayNext;

    NSMutableDictionary *details = [NSMutableDictionary dictionaryWithDictionary:@{
        @"destination": dest.name,
        @"slot": @(dest.slot),
        @"category": dest.categoryString,
    }];
    if (!self.listID && self.folder) details[@"session"] = self.folder.path;

    // --- Action 1: Add to playlist (never interrupts playback) ---
    if (dest.action == DestinationActionPlaylist) {
        if (!dest.playlistID) {
            if (needsConfig) *needsConfig = YES;
            return NO;
        }
        NSString *plName = dest.name;
        for (Playlist *p in [self.playlists all]) {
            if ([p.playlistID isEqual:dest.playlistID]) { plName = p.name; break; }
        }
        details[@"playlist_id"] = dest.playlistID;
        details[@"playlist_name"] = plName;

        NSArray<NSNumber *> *tids = [self.library trackIDsForFiles:@[current]];
        if (tids.count == 0) {
            NSError *e = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError
                                         userInfo:@{NSLocalizedDescriptionKey: @"Could not register this song in the library."}];
            [self.history record:HistoryPlaylistAdd song:current from:current destination:nil details:details error:e];
            if (error) *error = e;
            return NO;
        }
        NSNumber *tid = tids.firstObject;
        details[@"track_id"] = tid;
        NSMutableArray<NSNumber *> *items = [[self.playlists contentsOf:dest.playlistID] mutableCopy] ?: [NSMutableArray array];
        BOOL already = [items containsObject:tid];
        BOOL ok = YES;
        if (!already) {
            [items addObject:tid];
            ok = [self.playlists setContents:items of:dest.playlistID];
        }
        NSError *err = ok ? nil : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
                                                  userInfo:@{NSLocalizedDescriptionKey: @"Could not update the playlist."}];
        [self.history record:HistoryPlaylistAdd song:current from:current destination:nil details:details error:err];
        if (!ok) {
            if (error) *error = err;
            return NO;
        }
        if (!self.listID && self.folder) {
            [self.sessions recordSortedSong:current inFolder:self.folder category:dest.category];
        }
        self.info = [NSString stringWithFormat:@"%@   ·   ✓ %@ “%@”",
                     [self positionText], already ? @"Already in" : @"Added to", plName];
        if (shouldAdvance && (!self.atLastSong || self.repeatMode == RepeatAll)) {
            [self next];
        } else {
            [self refreshCachedStatus];
        }
        return YES;
    }

    // --- Action 2 & 3: Copy or Move/Reject to folder ---
    NSURL *targetFolder = [self.destinations resolvedFolderFor:dest sourceFolder:self.folder];
    if (!targetFolder) {
        if (needsConfig) *needsConfig = YES;
        return NO;
    }

    if (dest.action == DestinationActionCopy) {
        NSURL *destURL = nil;
        BOOL renamed = NO;
        if (![self.organizer copy:current toFolder:targetFolder details:details resultingURL:&destURL renamed:&renamed error:error]) {
            [self refreshCachedStatus];
            return NO;
        }
        if (!self.listID && self.folder) {
            [self.sessions recordSortedSong:current inFolder:self.folder category:dest.category];
        }
        self.info = [NSString stringWithFormat:@"%@   ·   ✓ Copied to “%@”%@",
                     [self positionText], dest.name, renamed ? @" (renamed)" : @""];
        if (shouldAdvance && (!self.atLastSong || self.repeatMode == RepeatAll)) {
            [self next];
        } else {
            [self refreshCachedStatus];
        }
        return YES;
    }

    // --- Move (or Reject for slot 0) ---
    BOOL isReject = (dest.slot == 0);
    NSURL *destURL = nil;
    BOOL renamed = NO;

    // If advancing immediately, release the file first so cross-volume moves never fight an open handle.
    if (shouldAdvance) [self.engine unload];

    BOOL ok = isReject
        ? [self.organizer reject:current toFolder:targetFolder details:details resultingURL:&destURL renamed:&renamed error:error]
        : [self.organizer move:current toFolder:targetFolder details:details resultingURL:&destURL renamed:&renamed error:error];

    if (!ok) {
        if (shouldAdvance) [self loadCurrent];
        [self refreshCachedStatus];
        return NO;
    }

    [self.library noteMoved:current to:destURL];
    if (!self.listID && self.folder) {
        [self.sessions recordSortedSong:current inFolder:self.folder category:dest.category];
    }

    if (shouldAdvance) {
        [self removeCurrentAfterMove:isReject destinationName:dest.name];
        [self refreshCachedStatus];
        return YES;
    }

    // Playback continues uninterrupted! Update the tracked URL to its new home and mark it to leave the queue on Next.
    NSURL *own = [NSURL fileURLWithPath:destURL.path isDirectory:NO];
    NSUInteger srcIdx = [self.source indexOfObjectIdenticalTo:current];
    self.tracks[self.index] = own;
    if (srcIdx != NSNotFound) self.source[srcIdx] = own;
    if (!self.listID) [self.movedOutPaths addObject:own.path];
    self.title = own.lastPathComponent.stringByDeletingPathExtension;
    [[NSUserDefaults standardUserDefaults] setObject:own.path forKey:kTrackKey];
    self.info = [NSString stringWithFormat:@"%@   ·   ✓ %@ “%@”%@",
                 [self positionText], isReject ? @"Rejected to" : @"Moved to", dest.name, renamed ? @" (renamed)" : @""];
    [self refreshCachedStatus];
    return YES;
}

- (void)removeCurrentAfterMove:(BOOL)isReject destinationName:(NSString *)destName {
    NSURL *gone = self.tracks[self.index];
    [self.movedOutPaths removeObject:gone.path];
    NSInteger before = 0;
    for (NSInteger i = 0; i < self.index; i++) if ([self.tracks[i] isEqual:gone]) before++;
    [self.tracks removeObject:gone];
    [self.source removeObject:gone];
    self.index -= before;

    if (!self.hasSongs) {
        [self showEmpty:[NSString stringWithFormat:@"All songs in this %@ are sorted", self.place]];
        return;
    }
    if (self.index >= (NSInteger)self.tracks.count) {
        [self loadCurrent];
        self.info = [NSString stringWithFormat:@"✓ %@ “%@”. That was the last song in the %@",
                     isReject ? @"Rejected to" : @"Moved to", destName, self.place];
        [self changed];
        return;
    }
    [self loadCurrent];
    [self playSkippingBad];
}

- (BOOL)toggleFavouriteCurrent {
    if (!self.hasSongs) return NO;
    NSURL *current = self.tracks[self.index];
    BOOL nextFav = !self.cachedFavourite;
    BOOL ok = [self.library setFavourite:nextFav forURL:current];
    NSError *err = ok ? nil : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
                                              userInfo:@{NSLocalizedDescriptionKey: @"Database unavailable."}];
    [self.history record:nextFav ? HistoryFavourite : HistoryUnfavourite
                    song:current from:current destination:nil
                 details:@{@"destination": @"Favourites"} error:err];
    if (!ok) return NO;
    self.cachedFavourite = nextFav;
    self.info = [NSString stringWithFormat:@"%@   ·   %@",
                 [self positionText], nextFav ? @"♥ Marked as favourite" : @"Removed from favourites"];
    [self refreshCachedStatus];
    return YES;
}

- (void)resetCurrentSortSession {
    if (self.listID || !self.folder) return;
    [self.sessions resetSessionForFolder:self.folder remainingUnsorted:self.tracks.count];
    [self changed];
}

// ---------------------------------------------------------------- Multi-step persistent undo

- (BOOL)undoLastAction:(NSError **)error {
    HistoryEntry *latest = [self.history latestUndoableEntry];
    if (!latest) return NO;
    return [self undoHistoryEntry:latest error:error];
}

- (BOOL)undoHistoryEntry:(HistoryEntry *)entry error:(NSError **)error {
    if (!entry || !entry.canUndo) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError
                                            userInfo:@{NSLocalizedDescriptionKey: @"This action cannot be undone."}];
        return NO;
    }

    NSString *sessionPath = entry.details[@"session"];
    NSURL *sessionFolder = [sessionPath isKindOfClass:NSString.class] && sessionPath.length
        ? [NSURL fileURLWithPath:sessionPath isDirectory:YES] : nil;
    DestinationCategory cat = [SortDestination categoryFromString:entry.details[@"category"]];
    NSDictionary *undoDetails = @{@"undo_of": @(entry.entryID), @"destination": entry.destinationDisplayName ?: @""};

    // 1. Undo Move / Reject / Trash -> restore file back to original location
    if ([entry.action isEqualToString:HistoryMove] ||
        [entry.action isEqualToString:HistoryReject] ||
        [entry.action isEqualToString:HistoryTrash]) {
        NSURL *currentAt = [NSURL fileURLWithPath:entry.destPath isDirectory:NO];
        NSURL *original = [NSURL fileURLWithPath:entry.sourcePath isDirectory:NO];

        // If the file we are restoring is currently playing, keep it smooth or reload cleanly.
        BOOL isPlayingThis = self.hasSongs && [self.tracks[self.index].path isEqualToString:currentAt.path];
        NSURL *restoredURL = nil;
        BOOL renamed = NO;
        if (![self.organizer restore:currentAt to:original details:undoDetails resultingURL:&restoredURL renamed:&renamed error:error]) {
            [self refreshCachedStatus];
            return NO;
        }
        [self.library noteMoved:currentAt to:restoredURL];
        [self.history markUndone:entry.entryID];
        if (sessionFolder) [self.sessions undoSortedSong:original inFolder:sessionFolder category:cat];

        if (isPlayingThis) {
            NSURL *own = [NSURL fileURLWithPath:restoredURL.path isDirectory:NO];
            [self.movedOutPaths removeObject:currentAt.path];
            NSUInteger srcIdx = [self.source indexOfObjectIdenticalTo:self.tracks[self.index]];
            self.tracks[self.index] = own;
            if (srcIdx != NSNotFound) self.source[srcIdx] = own;
            self.title = own.lastPathComponent.stringByDeletingPathExtension;
            [[NSUserDefaults standardUserDefaults] setObject:own.path forKey:kTrackKey];
            self.info = [NSString stringWithFormat:@"%@   ·   ↩ Restored%@", [self positionText], renamed ? @" (renamed)" : @""];
        } else if (!self.listID && self.folder && [restoredURL.path hasPrefix:[self.folder.path stringByAppendingString:@"/"]]) {
            // Re-insert into current folder queue if it's not already in the list.
            BOOL exists = NO;
            for (NSURL *u in self.tracks) if ([u.path isEqualToString:restoredURL.path]) { exists = YES; break; }
            if (!exists) {
                NSURL *own = [NSURL fileURLWithPath:restoredURL.path isDirectory:NO];
                NSInteger insertAt = self.hasSongs ? MIN(MAX(self.index, 0), (NSInteger)self.tracks.count) : 0;
                [self.tracks insertObject:own atIndex:insertAt];
                [self.source insertObject:own atIndex:MIN(insertAt, (NSInteger)self.source.count)];
                self.index = insertAt;
                [self loadCurrent];
                self.info = [NSString stringWithFormat:@"%@   ·   ↩ Restored", [self positionText]];
            }
        }
        [self refreshCachedStatus];
        return YES;
    }

    // 2. Undo Copy -> remove only the created copy
    if ([entry.action isEqualToString:HistoryCopy]) {
        NSURL *copied = [NSURL fileURLWithPath:entry.destPath isDirectory:NO];
        NSURL *orig = entry.sourcePath.length ? [NSURL fileURLWithPath:entry.sourcePath isDirectory:NO] : nil;
        if (![self.organizer removeCopy:copied original:orig details:undoDetails error:error]) {
            [self refreshCachedStatus];
            return NO;
        }
        [self.history markUndone:entry.entryID];
        if (sessionFolder && orig) [self.sessions undoSortedSong:orig inFolder:sessionFolder category:cat];
        if (self.hasSongs) self.info = [NSString stringWithFormat:@"%@   ·   ↩ Removed copy", [self positionText]];
        [self refreshCachedStatus];
        return YES;
    }

    // 3. Undo Add to Playlist -> remove track from playlist
    if ([entry.action isEqualToString:HistoryPlaylistAdd]) {
        NSNumber *pid = entry.details[@"playlist_id"];
        NSNumber *tid = entry.details[@"track_id"];
        NSURL *orig = [NSURL fileURLWithPath:entry.sourcePath isDirectory:NO];
        if (!tid) tid = [self.library trackIDsForFiles:@[orig]].firstObject;
        NSMutableArray<NSNumber *> *items = [[self.playlists contentsOf:pid] mutableCopy];
        NSUInteger idx = tid ? [items indexOfObjectWithOptions:NSEnumerationReverse passingTest:^BOOL(NSNumber *obj, NSUInteger i, BOOL *stop) {
            return [obj isEqual:tid];
        }] : NSNotFound;
        BOOL ok = YES;
        if (idx != NSNotFound) {
            [items removeObjectAtIndex:idx];
            ok = [self.playlists setContents:items of:pid];
        }
        NSError *err = ok ? nil : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
                                                  userInfo:@{NSLocalizedDescriptionKey: @"Could not update playlist."}];
        [self.history record:HistoryPlaylistRemove song:orig from:orig destination:nil details:entry.details error:err];
        if (!ok) {
            if (error) *error = err;
            return NO;
        }
        [self.history markUndone:entry.entryID];
        if (sessionFolder) [self.sessions undoSortedSong:orig inFolder:sessionFolder category:cat];
        if (self.hasSongs) self.info = [NSString stringWithFormat:@"%@   ·   ↩ Removed from playlist", [self positionText]];
        [self refreshCachedStatus];
        return YES;
    }

    // 4. Undo Favourite / Unfavourite
    if ([entry.action isEqualToString:HistoryFavourite] || [entry.action isEqualToString:HistoryUnfavourite]) {
        NSURL *orig = [NSURL fileURLWithPath:entry.sourcePath isDirectory:NO];
        BOOL revertTo = [entry.action isEqualToString:HistoryUnfavourite];
        BOOL ok = [self.library setFavourite:revertTo forURL:orig];
        if (!ok) {
            if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
                                                userInfo:@{NSLocalizedDescriptionKey: @"Could not update favourite status."}];
            return NO;
        }
        [self.history record:revertTo ? HistoryFavourite : HistoryUnfavourite
                        song:orig from:orig destination:nil details:undoDetails error:nil];
        [self.history markUndone:entry.entryID];
        [self refreshCachedStatus];
        return YES;
    }

    return NO;
}


// ---------------------------------------------------------------- 1.3 Sound effects

- (AudioEffectSettings *)activeEffects { return self.engine.effects; }
- (BOOL)currentSongHasCustomEffects { return self.songHasCustomEffects; }
- (NSNumber *)currentSongLoudnessDB { return self.engine.trackLoudnessDB; }
- (float)currentNormalizationGainDB { return self.engine.appliedNormalizationGainDB; }

- (void)ensureLoudnessForURL:(NSURL *)url {
    if (!url || !self.sound) return;
    NSNumber *cached = [self.sound cachedLoudnessDBForURL:url];
    if (cached) {
        self.engine.trackLoudnessDB = cached;
        return;
    }
    self.engine.trackLoudnessDB = nil;
    __weak PlayerController *ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        float rms = 0.0f, pk = 0.0f;
        if (![AudioEngine measureLoudnessForURL:url outRMSDB:&rms outPeakDB:&pk]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ws) return;
            [ws.sound saveLoudnessDB:rms forURL:url];
            if ([ws.currentSong.path isEqualToString:url.path]) {
                ws.engine.trackLoudnessDB = @(rms);
                [ws changed];
            }
        });
    });
}

- (void)applyLiveEffects:(AudioEffectSettings *)settings {
    self.engine.effects = settings ?: [AudioEffectSettings flatSettings];
    if (self.engine.effects.normalizeEnabled && self.currentSong && !self.engine.trackLoudnessDB) {
        [self ensureLoudnessForURL:self.currentSong];
    }
    [self changed];
}

- (void)commitEffects:(AudioEffectSettings *)settings
     recordChangeKind:(NSString *)kind
               params:(NSDictionary *)params
                label:(NSString *)label {
    AudioEffectSettings *s = settings ? [settings copy] : [AudioEffectSettings flatSettings];
    if (self.sound) self.sound.globalSettings = s;
    NSURL *cur = self.currentSong;
    if (cur && self.sound && kind.length > 0) {
        [self.sound addChangeForURL:cur kind:kind params:params label:label];
        self.songHasCustomEffects = YES;
    }
    self.engine.effects = s;
    if (s.normalizeEnabled && cur && !self.engine.trackLoudnessDB) {
        [self ensureLoudnessForURL:cur];
    }
    [self changed];
}

- (void)reloadEffectsForCurrentSong:(BOOL)activateDefault {
    if (!self.sound) return;
    NSURL *cur = self.currentSong;
    BOOL hasOverride = NO;
    AudioEffectSettings *eff = [self.sound effectiveSettingsForURL:cur
                                                 activateDefaultID:activateDefault
                                                   hasSongOverride:&hasOverride];
    self.songHasCustomEffects = hasOverride;
    self.engine.effects = eff;
    if (eff.normalizeEnabled && cur && !self.engine.trackLoudnessDB) {
        [self ensureLoudnessForURL:cur];
    }
    [self changed];
}

- (BOOL)reloadRenderedSong:(NSURL *)url effects:(AudioEffectSettings *)effects duration:(double)duration {
    BOOL saved = [self.sound recordRenderedURL:url effects:effects duration:duration];
    if ([self.currentSong.path isEqual:url.path]) {
        BOOL resume = self.playing;
        [self clearABRepeat];
        if (![self loadCurrent]) { [self changed]; return NO; }
        if (!saved) self.engine.effects = [AudioEffectSettings flatSettings];
        if (resume) [self startPlaying];
        [self savePosition];
        [self changed];
    }
    return saved;
}

- (BOOL)exportCurrentSongWithEffectsToURL:(NSURL *)destURL error:(NSError **)error {
    NSURL *cur = self.currentSong;
    if (!cur || !destURL) return NO;
    AudioEffectSettings *eff = [self.engine.effects copy];
    NSNumber *loudness = self.engine.trackLoudnessDB ?: [self.sound cachedLoudnessDBForURL:cur];
    NSError *err = nil;
    BOOL ok = [AudioEngine exportURL:cur toURL:destURL settings:eff loudnessDB:loudness error:&err];
    [self.history record:HistoryExportEdited
                    song:cur
                    from:cur
             destination:destURL
                 details:@{@"effects": [eff shortSummary] ?: @""}
                   error:ok ? nil : err];
    if (!ok && error) *error = err;
    return ok;
}


// ---------------------------------------------------------------- Section 6: Media Keys, Output Device, Quick Preview, A-B Repeat, Crossfade, Sleep Timer

- (void)setupRemoteMediaKeys {
    if (@available(macOS 10.12.2, *)) {
        MPRemoteCommandCenter *cc = [MPRemoteCommandCenter sharedCommandCenter];
        __weak typeof(self) weakSelf = self;
        [cc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
            if (!weakSelf.playing) [weakSelf togglePlay];
            return MPRemoteCommandHandlerStatusSuccess;
        }];
        [cc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
            if (weakSelf.playing) [weakSelf togglePlay];
            return MPRemoteCommandHandlerStatusSuccess;
        }];
        [cc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
            [weakSelf togglePlay];
            return MPRemoteCommandHandlerStatusSuccess;
        }];
        [cc.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
            [weakSelf next];
            return MPRemoteCommandHandlerStatusSuccess;
        }];
        [cc.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
            [weakSelf previous];
            return MPRemoteCommandHandlerStatusSuccess;
        }];
    }
}

- (void)updateNowPlayingInfo {
    if (@available(macOS 10.12.2, *)) {
        MPNowPlayingInfoCenter *ic = [MPNowPlayingInfoCenter defaultCenter];
        NSURL *cur = self.currentSong;
        if (!cur) {
            ic.nowPlayingInfo = nil;
            return;
        }
        ic.nowPlayingInfo = @{
            MPMediaItemPropertyTitle: cur.URLByDeletingPathExtension.lastPathComponent ?: @"",
            MPMediaItemPropertyPlaybackDuration: @(self.engine.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: @(self.engine.currentTime),
            MPNowPlayingInfoPropertyPlaybackRate: @(self.engine.playing ? self.engine.effects.playbackRate : 0.0f),
        };
    }
}

- (void)outputDeviceChanged:(NSNotification *)note {
    if (!self.sound.rememberPerOutputDevice) return;
    if ([self.sound applyProfileForCurrentOutputDevice:nil]) {
        [self reloadEffectsForCurrentSong:NO];
    }
}

- (void)setGaplessEnabled:(BOOL)gaplessEnabled {
    _gaplessEnabled = gaplessEnabled;
    [[NSUserDefaults standardUserDefaults] setBool:gaplessEnabled forKey:@"gaplessPlaybackEnabled"];
}

// A-B Repeat
- (BOOL)abRepeatActive {
    return self.engine.abRepeatEnabled && self.engine.abPointB > self.engine.abPointA + 0.1;
}

- (NSString *)abRepeatStatusText {
    if (!self.engine.abRepeatEnabled) return @"";
    if (self.engine.abPointB > self.engine.abPointA + 0.1) {
        return [NSString stringWithFormat:@"A–B: %.0fs–%.0fs", self.engine.abPointA, self.engine.abPointB];
    }
    return [NSString stringWithFormat:@"A: %.0fs (set B)", self.engine.abPointA];
}

- (void)setABPointA {
    if (!self.engine.loaded) return;
    self.engine.abPointA = self.engine.currentTime;
    self.engine.abPointB = 0;
    self.engine.abRepeatEnabled = YES;
    self.lastABTrackPath = self.currentSong.path;
    [self.delegate playerDidChange];
}

- (void)setABPointB {
    if (!self.engine.loaded) return;
    double now = self.engine.currentTime;
    if (!self.engine.abRepeatEnabled) self.engine.abPointA = 0;
    if (now > self.engine.abPointA + 0.1) {
        self.engine.abPointB = now;
        self.engine.abRepeatEnabled = YES;
        self.lastABTrackPath = self.currentSong.path;
        self.engine.currentTime = self.engine.abPointA;
        [self.delegate playerDidChange];
    }
}

- (void)clearABRepeat {
    self.engine.abRepeatEnabled = NO;
    self.engine.abPointA = 0;
    self.engine.abPointB = 0;
    [self.delegate playerDidChange];
}

// Quick Preview Mode
- (void)setQuickPreviewEnabled:(BOOL)enabled {
    _quickPreviewEnabled = enabled;
    self.quickPreviewStage = 0;
    self.quickPreviewStageEnd = 0;
    if (enabled && self.engine.loaded) {
        [self beginQuickPreviewForCurrentSong];
    }
    [self.delegate playerDidChange];
}

- (void)beginQuickPreviewForCurrentSong {
    if (!self.engine.loaded) return;
    double dur = self.engine.duration;
    if (dur <= 1.0) return;
    if (self.quickPreviewThreePart) {
        self.quickPreviewStage = 1;
        double start = MIN(2.0, dur * 0.05);
        self.engine.currentTime = start;
        self.quickPreviewStageEnd = MIN(dur, start + 5.0);
    } else {
        self.quickPreviewStage = 1;
        double start = (dur > self.quickPreviewStart + 5.0) ? self.quickPreviewStart : (dur * 0.25);
        self.engine.currentTime = start;
        self.quickPreviewStageEnd = MIN(dur, start + self.quickPreviewLength);
    }
    if (!self.engine.playing) [self.engine play];
}

// Sleep Timer
- (BOOL)sleepTimerActive {
    return self.sleepAfterCurrent || (self.sleepTimerEndAt > [NSDate date].timeIntervalSince1970);
}

- (NSString *)sleepTimerStatusText {
    if (self.sleepAfterCurrent) return @"Sleep: after song";
    double rem = self.sleepTimerEndAt - [NSDate date].timeIntervalSince1970;
    if (rem <= 0) return @"";
    NSInteger mins = (NSInteger)ceil(rem / 60.0);
    return [NSString stringWithFormat:@"Sleep: %ldm", (long)mins];
}

- (void)startSleepTimerMinutes:(NSInteger)minutes {
    self.sleepAfterCurrent = NO;
    self.sleepTimerEndAt = (minutes > 0) ? ([NSDate date].timeIntervalSince1970 + minutes * 60.0) : 0;
    [self.delegate playerDidChange];
}

- (void)startSleepTimerAfterCurrentSong {
    self.sleepTimerEndAt = 0;
    self.sleepAfterCurrent = YES;
    [self.delegate playerDidChange];
}

- (void)cancelSleepTimer {
    self.sleepTimerEndAt = 0;
    self.sleepAfterCurrent = NO;
    self.engine.fadeGain = 1.0f;
    [self.delegate playerDidChange];
}

- (void)tickPlaybackAssist {
    // Clear A-B repeat if song changed
    if (self.engine.abRepeatEnabled && self.lastABTrackPath &&
        ![self.lastABTrackPath isEqualToString:self.currentSong.path ?: @""]) {
        [self clearABRepeat];
    }
    [self.engine checkABRepeat];

    // Sleep timer countdown + smooth 5s fade-out
    if (self.sleepTimerEndAt > 0) {
        double rem = self.sleepTimerEndAt - [NSDate date].timeIntervalSince1970;
        if (rem <= 0) {
            self.sleepTimerEndAt = 0;
            [self.engine pause];
            self.engine.fadeGain = 1.0f;
            [self.delegate playerDidChange];
            return;
        } else if (rem <= 5.0) {
            self.engine.fadeGain = (float)MAX(0.05, rem / 5.0);
        }
    }

    // Crossfade fade-in / fade-out
    float xf = self.engine.effects.crossfadeSeconds;
    if (xf >= 0.5f && self.engine.playing && self.engine.duration > xf * 2.5) {
        double rem = self.engine.duration - self.engine.currentTime;
        if (rem <= xf && rem > 0.1) {
            self.engine.fadeGain = (float)MAX(0.05, rem / xf);
            if (rem <= 0.35 && !self.crossfadeTriggered) {
                self.crossfadeTriggered = YES;
                self.crossfadeFadingIn = YES;
                self.crossfadeFadeInStart = [NSDate date].timeIntervalSince1970;
                [self next];
                self.engine.fadeGain = 0.08f;
                return;
            }
        } else if (self.crossfadeFadingIn) {
            double elapsed = [NSDate date].timeIntervalSince1970 - self.crossfadeFadeInStart;
            float g = (float)MIN(1.0, elapsed / MAX(0.5, xf * 0.6));
            self.engine.fadeGain = g;
            if (g >= 0.99f) {
                self.crossfadeFadingIn = NO;
                self.crossfadeTriggered = NO;
            }
        } else if (self.sleepTimerEndAt <= 0 && self.engine.fadeGain < 0.99f) {
            self.engine.fadeGain = 1.0f;
        }
    } else if (self.sleepTimerEndAt <= 0 && self.engine.fadeGain < 0.99f) {
        self.engine.fadeGain = 1.0f;
    }

    // Quick Preview advancement
    if (self.quickPreviewEnabled && self.engine.playing && self.engine.duration > 1.0) {
        double now = self.engine.currentTime;
        double dur = self.engine.duration;
        if (self.quickPreviewStage == 0) {
            [self beginQuickPreviewForCurrentSong];
        } else if (now >= self.quickPreviewStageEnd) {
            if (self.quickPreviewThreePart && self.quickPreviewStage == 1) {
                self.quickPreviewStage = 2;
                double mid = MAX(0.0, dur * 0.5 - 5.0);
                self.engine.currentTime = mid;
                self.quickPreviewStageEnd = MIN(dur, mid + 10.0);
            } else if (self.quickPreviewThreePart && self.quickPreviewStage == 2) {
                self.quickPreviewStage = 3;
                double endStart = MAX(0.0, dur - 8.0);
                self.engine.currentTime = endStart;
                self.quickPreviewStageEnd = MIN(dur, endStart + 5.0);
            } else {
                self.quickPreviewStage = 0;
                [self next];
                [self beginQuickPreviewForCurrentSong];
            }
        }
    }

    [self updateNowPlayingInfo];
}

@end
