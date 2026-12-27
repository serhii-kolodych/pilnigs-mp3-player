// Data models for Sound: effect settings, EQ presets, per-song checkbox changes, and saved versions.
#import <Foundation/Foundation.h>

extern const NSUInteger kEQBandCount;
extern const float kEQBandFrequencies[10];
extern NSArray<NSString *> *EQBandLabels(void);
extern NSArray<NSString *> *ReverbPresetNames(void);

@interface AudioEffectSettings : NSObject <NSCopying>
@property (nonatomic) BOOL eqEnabled;
@property (nonatomic, copy) NSArray<NSNumber *> *eqBands; // 10 floats in dB (-12..+12)
@property (nonatomic) float bassBoost;                    // 0..12 dB (low-shelf)
@property (nonatomic) BOOL normalizeEnabled;              // playback-only loudness normalisation
@property (nonatomic) float normalizeTargetDB;            // target RMS dBFS (default -16.0)
@property (nonatomic) float playbackRate;                 // 0.5..2.0 (pitch preserved)
@property (nonatomic) float pitchCents;                   // -1200..+1200 cents (-12..+12 semitones)
@property (nonatomic, copy) NSString *presetName;         // e.g. @"Flat", @"Rock", @"Custom"

// Section 1 Sound Extras
@property (nonatomic) float balance;                      // -1.0 (left) .. 0.0 (center) .. +1.0 (right)
@property (nonatomic) BOOL monoMode;                      // downmix stereo to mono
@property (nonatomic) float reverbMix;                    // 0..100 wetDryMix %
@property (nonatomic) NSInteger reverbPreset;             // AVAudioUnitReverbPreset index (0..12)
@property (nonatomic) float highPassFreq;                 // 0 = off, 20..2000 Hz
@property (nonatomic) float lowPassFreq;                  // 0 = off, 1000..20000 Hz
@property (nonatomic) BOOL compressorEnabled;             // dynamics processor
@property (nonatomic) float compressorThresholdDB;        // -30..0 dB (default -18)
@property (nonatomic) BOOL limiterEnabled;                // peak limiter at -1 dBFS
@property (nonatomic) float crossfadeSeconds;             // 0 = off, 1..12 s

+ (instancetype)flatSettings;
- (BOOL)isFlat;
- (NSString *)shortSummary;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface EQPreset : NSObject
@property (strong) NSNumber *presetID;
@property (copy) NSString *name;
@property BOOL builtin;
@property (copy) NSArray<NSNumber *> *bands; // 10 floats
@property float bassBoost;

+ (NSArray<EQPreset *> *)builtInPresets;
@end

@interface SongChange : NSObject
@property long long changeID;
@property long long trackID;
@property (copy) NSString *kind;          // preset, eq, bass_boost, normalize, speed, pitch, balance, mono, reverb, filters, dynamics, crossfade, snapshot
@property (copy) NSDictionary *params;
@property (copy) NSString *label;
@property BOOL enabled;
@property NSInteger position;
@property double createdAt;

@property (readonly) NSString *kindDisplayName;
@property (readonly) NSString *formattedTime;
@end

@interface SongVersion : NSObject
@property long long versionID;
@property long long trackID;
@property (copy) NSString *name;
@property (copy) NSArray<NSNumber *> *changeIDs;
@property double createdAt;
@property BOOL isDefault;
@end
