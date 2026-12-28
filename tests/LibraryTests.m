#import "Support.h"
#import <AVFAudio/AVFAudio.h>
#import "BookmarkManager.h"
#import "ShortcutManager.h"
#import "DuplicateFinder.h"
#import "MetadataManager.h"
#import "QualityInspector.h"
#import "ScreenStore.h"

int checks = 0;

// Scanning returns before the background file-stat transaction commits.
static void WaitForTracks(LibraryManager *library, NSUInteger count) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (library.allExistingSongsSync.count < count && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
    }
    Check(library.allExistingSongsSync.count >= count);
}

// Deterministic noise bursts with silent ends. No music library or hardware required.
static void MakeRecording(NSURL *url, uint32_t seed) {
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:1];
    AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:format.settings error:nil];
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:44100 * 12];
    buffer.frameLength = buffer.frameCapacity;
    for (int i = 0; i < buffer.frameLength; i++) {
        double t = i / 44100.0;
        seed = 1664525 * seed + 1013904223;
        double level = t < 0.6 || t > 11.4 ? 0 :
            (.12 + .72 * fabs(sin(1.7*t) * cos(4.3*t))) * (.6 + .4 * fabs(cos(27*t)));
        buffer.floatChannelData[0][i] = level * (seed / 2147483648.0 - 1);
    }
    Check([file writeFromBuffer:buffer error:nil]);
}

static void TestStorage(Database *db, LibraryManager *library, NSURL *url, NSNumber *trackID) {
    Check([library setFavourite:YES forURL:url]);
    Check([library isFavourite:url]);
    Check([library setRating:5 forTrackID:trackID]);
    Check([library setNeedsEditing:YES forURL:url]);
    SmartPlaylistRule *rule = [SmartPlaylistRule new];
    rule.field = @"rating";
    rule.op = @">=";
    rule.value = @"4";
    SmartPlaylist *smart = [SmartPlaylist new];
    smart.name = @"Top rated";
    smart.rules = @[rule];
    smart.matchAll = YES;
    SmartPlaylistManager *manager = [[SmartPlaylistManager alloc] initWithDatabase:db];
    Check([manager saveSmartPlaylist:smart error:nil]);
    SmartPlaylist *stored = [manager.all filteredArrayUsingPredicate:
        [NSPredicate predicateWithFormat:@"name == %@", smart.name]].firstObject;
    Check([stored filterSongs:library.allExistingSongsSync].count == 1);
    Check([manager removeSmartPlaylist:stored.smartID]);

    BookmarkManager *marks = [[BookmarkManager alloc] initWithDatabase:db library:library];
    SongBookmark *mark = [marks addBookmarkAt:2.5 note:@"Start" forURL:url];
    Check([marks bookmarksForURL:url].firstObject.timestamp == 2.5);
    Check([marks deleteBookmarkID:mark.bookmarkID]);
    Check(![marks bookmarksForURL:url].count);
    ShortcutManager *keys = [[ShortcutManager alloc] initWithDatabase:db];
    ShortcutBinding *binding = keys.allBindings.firstObject;
    Check(binding.actionID.length);
    [keys setKey:@"j" modifiers:NSEventModifierFlagOption forAction:binding.actionID];
    Check([[keys bindingForAction:binding.actionID].keyEquiv isEqual:@"j"]);
    [keys resetToDefaults];
    Check([[keys bindingForAction:binding.actionID].keyEquiv isEqual:binding.keyEquiv]);
}

static void TestFiles(HistoryManager *history, FileOrganizer *files, NSURL *song, NSURL *root) {
    NSURL *dest = [root URLByAppendingPathComponent:@"Copies"];
    Check([NSFileManager.defaultManager createDirectoryAtURL:dest withIntermediateDirectories:YES attributes:nil error:nil]);
    NSURL *first = nil, *second = nil;
    BOOL renamed = NO;
    Check([files copy:song toFolder:dest details:nil resultingURL:&first renamed:&renamed error:nil]);
    Check(!renamed && [first checkResourceIsReachableAndReturnError:nil]);
    Check([files copy:song toFolder:dest details:nil resultingURL:&second renamed:&renamed error:nil]);
    Check(renamed && ![first isEqual:second]);
    Check([files removeCopy:second original:song details:nil error:nil]);
    Check(![second checkResourceIsReachableAndReturnError:nil]);
    Check([song checkResourceIsReachableAndReturnError:nil]);
    NSArray *entries = [history entriesMatching:@"" filter:HistoryFilterAll limit:20];
    Check(entries.count >= 2);
    NSURL *csv = [root URLByAppendingPathComponent:@"history.csv"];
    Check([history exportEntries:entries toCSVURL:csv error:nil]);
    Check([[NSString stringWithContentsOfURL:csv encoding:NSUTF8StringEncoding error:nil] containsString:song.lastPathComponent]);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSURL *root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *captures = argc > 2 ? [NSURL fileURLWithPath:@(argv[2]) isDirectory:YES] : nil;
        NSURL *folder = [root URLByAppendingPathComponent:@"Recordings"];
        NSURL *nested = [folder URLByAppendingPathComponent:@"Field notes"];
        Check([NSFileManager.defaultManager createDirectoryAtURL:nested withIntermediateDirectories:YES attributes:nil error:nil]);
        MakeRecording([folder URLByAppendingPathComponent:@"Morning Walk.wav"], 1);
        MakeRecording([nested URLByAppendingPathComponent:@"By the River.wav"], 2);
        MakeRecording([nested URLByAppendingPathComponent:@"Evening Rain.wav"], 3);
        NSURL *databaseURL = [root URLByAppendingPathComponent:@"test.sqlite"];
        Database *db = [[Database alloc] initWithURL:databaseURL];
        Check(db.available);
        LibraryManager *library = [[LibraryManager alloc] initWithDatabase:db];
        NSArray<NSURL *> *urls = [library scanFolder:folder];
        Check(urls.count == 3);
        Check([library scanFolder:folder excludingFolders:@[nested]].count == 1);
        NSArray *ids = [library trackIDsForFiles:urls];
        Check(ids.count == 3 && [NSSet setWithArray:ids].count == 3);
        Check([[library trackIDsForFiles:urls] isEqual:ids]);
        WaitForTracks(library, 3);
        AudioAnalysisResult *analysis = [AudioAnalyzer analyzeURL:urls.firstObject error:nil];
        Check(analysis.duration > 11.9 && analysis.peakDB > analysis.rmsDB);
        Check([library saveAnalysis:analysis forURL:urls.firstObject]);
        NSArray *songs = library.allExistingSongsSync;
        Check([QualityInspector inspectSong:songs.firstObject].count > 0);
        Check([MetadataManager previewFilenamesForSongs:songs template:@"Track" smartCleanup:YES].count == 3);
        ScreenStore *store = [[ScreenStore alloc] initWithDatabase:db];
        ScreenLayout *layout = store.load;
        layout.items.firstObject.textSize = 21;
        Check(![store save:layout]);
        Check([store.load isEqualToLayout:layout]);
        PlaylistManager *lists = [[PlaylistManager alloc] initWithDatabase:db];
        Playlist *list = [lists create];
        Check([lists rename:list.playlistID to:@"Field recordings"]);
        Check([lists setContents:ids.reverseObjectEnumerator.allObjects of:list.playlistID]);
        Check([[lists contentsOf:list.playlistID] isEqual:ids.reverseObjectEnumerator.allObjects]);
        Check([lists setContents:ids of:list.playlistID]);
        Check([[SongExporter numberedNamesFor:library.allExistingSongsSync].firstObject hasPrefix:@"001"]);
        TestStorage(db, library, urls.firstObject, ids.firstObject);
        HistoryManager *history = [[HistoryManager alloc] initWithDatabase:db library:library];
        FileOrganizer *files = [[FileOrganizer alloc] initWithHistory:history];
        TestEditing(urls.firstObject, root);
        SoundManager *sound = [[SoundManager alloc] initWithDatabase:db library:library];
        AudioEffectSettings *settings = AudioEffectSettings.flatSettings;
        Check(settings.isFlat);
        settings.playbackRate = 1.25;
        settings.pitchCents = 200;
        settings.bassBoost = 4;
        [sound saveProfile:settings forDeviceUID:@"fixture" name:@"Test"];
        Check([[sound profileForDeviceUID:@"fixture"].toDictionary isEqual:settings.toDictionary]);
        Check([sound saveCustomPresetNamed:@"Test EQ" bands:settings.eqBands bassBoost:4 error:nil]);
        EQPreset *preset = [sound presetNamed:@"Test EQ"];
        Check(preset.bassBoost == 4 && preset.bands.count == 10);
        Check([sound deleteCustomPreset:preset]);

        SortSessionManager *sessions = [[SortSessionManager alloc] initWithDatabase:db];
        [sessions openSessionForFolder:folder remainingUnsorted:3];
        [sessions recordSortedSong:urls.firstObject inFolder:folder category:DestinationCategoryKept];
        Check(sessions.currentSession.keptCount == 1);
        [sessions undoSortedSong:urls.firstObject inFolder:folder category:DestinationCategoryKept];
        Check(sessions.currentSession.reviewedCount == 0);
        DestinationManager *destinations = [[DestinationManager alloc] initWithDatabase:db];
        PlayerController *player = [[PlayerController alloc] initWithLibrary:library history:history
            organizer:files destinations:destinations sessions:sessions playlists:lists sound:sound];
        [player restoreList:list.playlistID name:@"Field recordings" songs:urls];
        Check(player.state.hasSongs && player.state.loaded && !player.state.playing);
        [player changeVolumeBy:2];
        Check(player.state.volume == 1);
        [player changeVolumeBy:-2];
        Check(player.state.volume == 0);
        [player changeVolumeBy:.7];
        [player seekToFraction:.25];
        Check(fabs(player.state.currentTime - 3) < .1);
        [player setABPointA];
        [player seekToFraction:.75];
        [player setABPointB];
        Check(player.abRepeatActive && fabs(player.state.currentTime - 3) < .1);
        [player clearABRepeat];
        Check(!player.abRepeatActive);
        [player startSleepTimerMinutes:5];
        Check(player.sleepTimerActive);
        [player cancelSleepTimer];
        Check(!player.sleepTimerActive);
        [player startSleepTimerAfterCurrentSong];
        Check(player.sleepTimerActive);
        [player cancelSleepTimer];
        player.repeatMode = RepeatAll;
        Check(player.state.repeatMode == RepeatAll);
        LibraryWindowController *panel = [[LibraryWindowController alloc] initWithLibrary:library
            playlists:lists smartPlaylists:[[SmartPlaylistManager alloc] initWithDatabase:db]
            player:player exporter:[[SongExporter alloc] initWithLibrary:library history:history]];
        TestWorkspace(player, panel, history, captures);
        TestFiles(history, files, urls.firstObject, root);
        NSURL *duplicate = [root URLByAppendingPathComponent:@"duplicate.wav"];
        Check([NSFileManager.defaultManager copyItemAtURL:urls.firstObject toURL:duplicate error:nil]);
        Check([library trackIDsForFiles:@[duplicate]].count == 1);
        WaitForTracks(library, 4);
        Check([DuplicateFinder findDuplicatesInSongs:library.allExistingSongsSync
            library:library progress:nil].count >= 1);
        [player stop];
        Check(!player.state.playing);
        [db close];
        Database *reopened = [[Database alloc] initWithURL:databaseURL];
        PlaylistManager *saved = [[PlaylistManager alloc] initWithDatabase:reopened];
        Check([[saved contentsOf:list.playlistID] isEqual:ids]);
        Check([saved remove:list.playlistID] && saved.all.count == 0);
        [reopened close];
        printf("Passed %d checks.\n", checks);
    }
    return 0;
}
