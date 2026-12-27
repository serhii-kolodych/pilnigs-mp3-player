// Manages 1.3 Sound settings, built-in and custom EQ presets, loudness cache,
// and per-song checkbox history (changes, versions, default_version_id).
#import <Foundation/Foundation.h>
#import "AudioEffects.h"
#import "Database.h"
#import "LibraryManager.h"

extern NSNotificationName const SoundSettingsDidChangeNotification;

@interface SoundManager : NSObject
- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library;

// Global playback settings (persisted in NSUserDefaults across restarts).
@property (nonatomic, copy) AudioEffectSettings *globalSettings;
@property (nonatomic) BOOL effectsPanelCollapsed;
@property (nonatomic) BOOL rememberPerOutputDevice;

// Per-output-device sound profiles (device_sound_profiles table).
- (void)saveProfile:(AudioEffectSettings *)settings forDeviceUID:(NSString *)uid name:(NSString *)name;
- (AudioEffectSettings *)profileForDeviceUID:(NSString *)uid;
- (BOOL)applyProfileForCurrentOutputDevice:(NSString **)outDeviceName;

// Presets (11 built-in + user custom presets in SQLite).
- (NSArray<EQPreset *> *)allPresets;
- (EQPreset *)presetNamed:(NSString *)name;
- (BOOL)saveCustomPresetNamed:(NSString *)name
                        bands:(NSArray<NSNumber *> *)bands
                    bassBoost:(float)bassBoost
                        error:(NSError **)error;
- (BOOL)deleteCustomPreset:(EQPreset *)preset;

// Loudness cache in tracks.loudness_db.
- (NSNumber *)cachedLoudnessDBForURL:(NSURL *)url;
- (void)saveLoudnessDB:(float)db forURL:(NSURL *)url;

// Per-song checkbox history (changes table; unticking disables without deleting).
- (NSArray<SongChange *> *)changesForURL:(NSURL *)url;
- (SongChange *)addChangeForURL:(NSURL *)url
                           kind:(NSString *)kind
                         params:(NSDictionary *)params
                          label:(NSString *)label;
- (BOOL)setAllChangesForTrackID:(long long)trackID enabled:(BOOL)enabled;
- (BOOL)setChangeID:(long long)changeID enabled:(BOOL)enabled;
- (AudioEffectSettings *)foldedSettingsFromChanges:(NSArray<SongChange *> *)changes;

// Saved named versions & "always play this song with these settings" (tracks.default_version_id).
- (NSArray<SongVersion *> *)versionsForURL:(NSURL *)url;
- (SongVersion *)saveVersionNamed:(NSString *)name
                           forURL:(NSURL *)url
                 fallbackSettings:(AudioEffectSettings *)fallback
                            error:(NSError **)error;
- (BOOL)applyVersion:(SongVersion *)version forURL:(NSURL *)url;
- (NSNumber *)defaultVersionIDForURL:(NSURL *)url;
- (BOOL)setDefaultVersionID:(NSNumber *)versionID forURL:(NSURL *)url;
- (BOOL)setAlwaysPlay:(BOOL)always forURL:(NSURL *)url currentSettings:(AudioEffectSettings *)settings;

// Refresh the rendered file and keep its effects history available but inactive.
- (BOOL)recordRenderedURL:(NSURL *)url effects:(AudioEffectSettings *)effects duration:(double)duration;

// Resolves what a song should play with when loaded or after ticking/unticking checkboxes.
// If default_version_id is set, activates that version's changes.
// If any changes are enabled for this song, folds them in position order.
// Otherwise returns globalSettings.
- (AudioEffectSettings *)effectiveSettingsForURL:(NSURL *)url
                               activateDefaultID:(BOOL)activateDefault
                                 hasSongOverride:(BOOL *)hasOverride;
@end
