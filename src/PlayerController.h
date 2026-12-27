// The list of songs, the current one, and everything that can be done with it.
#import <Foundation/Foundation.h>
#import "AudioEngine.h"
#import "DestinationManager.h"
#import "FileOrganizer.h"
#import "HistoryManager.h"
#import "LibraryManager.h"
#import "PlayerState.h"
#import "PlaylistManager.h"
#import "SortSessionManager.h"
#import "SoundManager.h"

@protocol PlayerControllerDelegate <NSObject>
- (void)playerDidChange;
@end

extern NSNumber *AllSongsID(void); // the list of all songs in the library

@interface PlayerController : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library
                        history:(HistoryManager *)history
                      organizer:(FileOrganizer *)organizer
                   destinations:(DestinationManager *)destinations
                       sessions:(SortSessionManager *)sessions
                      playlists:(PlaylistManager *)playlists
                          sound:(SoundManager *)sound;

@property (weak) id<PlayerControllerDelegate> delegate;
@property (strong, readonly) NSURL *folder;
@property (readonly) BOOL hasSongs;
- (PlayerState *)state;

// What was playing when the app was closed: a playlist, AllSongsID, or nil for a folder.
@property (readonly) NSNumber *lastListID;
- (void)restoreLastFolder;           // last song at its last position, paused
- (void)restoreList:(NSNumber *)listID name:(NSString *)name songs:(NSArray<NSURL *> *)urls;
- (void)savePosition;                // so that the next start continues from here

- (void)openFolder:(NSURL *)url;     // starts playing
- (void)playList:(NSNumber *)listID name:(NSString *)name songs:(NSArray<NSURL *> *)urls startAt:(NSUInteger)start;
// The list was edited. The current song goes on playing. Does nothing if another list is playing.
- (void)list:(NSNumber *)listID changedTo:(NSArray<NSURL *> *)urls;
// Files got new names: old path -> new URL.
- (void)filesMoved:(NSDictionary<NSString *, NSURL *> *)moved;

@property (nonatomic) BOOL shuffle;
@property (nonatomic) RepeatMode repeatMode;
@property (strong, readonly) NSNumber *listID; // what is playing now, nil = a folder
@property (readonly) NSURL *currentSong;
@property (readonly) BOOL playing;
@property (readonly) NSTimeInterval playbackTime, playbackDuration;
@property (readonly) BOOL currentIsFavourite;

- (void)togglePlay;
- (void)stop;
- (void)next;
- (void)previous;
- (void)seekToFraction:(double)fraction; // 0..1
- (void)changeVolumeBy:(float)delta;

// 1.2 Organiser actions (never interrupt playback when autoPlayNext is NO).
- (BOOL)sortCurrentToSlot:(NSInteger)slot needsConfiguration:(BOOL *)needsConfig error:(NSError **)error;
- (BOOL)rejectCurrentAndAdvance:(BOOL)advance error:(NSError **)error;
- (BOOL)toggleFavouriteCurrent;
- (void)resetCurrentSortSession;

// Persistent multi-step undo (works across restarts and for any undoable history entry).
- (BOOL)undoLastAction:(NSError **)error;
- (BOOL)undoHistoryEntry:(HistoryEntry *)entry error:(NSError **)error;
- (void)refreshCachedStatus;

// 1.3 Sound effects, loudness normalisation, and per-song checkbox history.
@property (readonly) AudioEffectSettings *activeEffects;
@property (readonly) BOOL currentSongHasCustomEffects;
@property (readonly) NSNumber *currentSongLoudnessDB;
@property (readonly) float currentNormalizationGainDB;

- (void)applyLiveEffects:(AudioEffectSettings *)settings;
- (void)commitEffects:(AudioEffectSettings *)settings
     recordChangeKind:(NSString *)kind
               params:(NSDictionary *)params
                label:(NSString *)label;
- (void)reloadEffectsForCurrentSong:(BOOL)activateDefault;
- (BOOL)reloadRenderedSong:(NSURL *)url effects:(AudioEffectSettings *)effects duration:(double)duration;
- (BOOL)exportCurrentSongWithEffectsToURL:(NSURL *)destURL error:(NSError **)error;

// Section 6: Quick Preview, A-B Repeat, Gapless, Sleep Timer, Media Keys, Crossfade
@property (nonatomic) BOOL quickPreviewEnabled;
@property (nonatomic) BOOL quickPreviewThreePart;        // 5s intro + 10s middle + 5s near end
@property (nonatomic) NSTimeInterval quickPreviewStart;  // default 30s (single-segment mode)
@property (nonatomic) NSTimeInterval quickPreviewLength; // default 15s (single-segment mode)
@property (nonatomic) BOOL quickPreviewPauseOnInteract;
@property (nonatomic) BOOL gaplessEnabled;

@property (readonly) BOOL abRepeatActive;
@property (readonly) NSString *abRepeatStatusText;
- (void)setABPointA;
- (void)setABPointB;
- (void)clearABRepeat;

@property (readonly) BOOL sleepTimerActive;
@property (readonly) NSString *sleepTimerStatusText;
- (void)startSleepTimerMinutes:(NSInteger)minutes;
- (void)startSleepTimerAfterCurrentSong;
- (void)cancelSleepTimer;

// Called at ~4Hz by AppDelegate to drive A-B repeat, Quick Preview, Crossfade, and Sleep Timer.
- (void)tickPlaybackAssist;
@end
