// Plays one file using AVAudioEngine (EQ, bass boost, normalisation, speed, pitch,
// stereo balance, mono mode, reverb, high/low-pass filters, compressor/limiter)
// and supports offline rendering of effects to a new audio file.
#import <Foundation/Foundation.h>
#import "AudioEffects.h"

extern NSNotificationName const AudioEngineOutputDeviceDidChangeNotification;

@class AudioEngine;
@protocol AudioEngineDelegate <NSObject>
// ok: NO if the file could not be decoded any further.
- (void)audioEngineDidFinish:(AudioEngine *)engine ok:(BOOL)ok;
@end

@interface AudioEngine : NSObject
@property (weak) id<AudioEngineDelegate> delegate;
@property (nonatomic) float volume; // 0..1
@property (readonly) BOOL loaded;
@property (readonly) BOOL playing;
@property (readonly) NSTimeInterval duration;
@property (nonatomic) NSTimeInterval currentTime;

// Sound effects (playback only; original files are never modified).
@property (nonatomic, copy) AudioEffectSettings *effects;
@property (nonatomic, strong) NSNumber *trackLoudnessDB;          // cached RMS dBFS for current file, or nil
@property (nonatomic, readonly) float appliedNormalizationGainDB; // dB gain currently applied by normalisation

// A-B Repeat
@property (nonatomic) BOOL abRepeatEnabled;
@property (nonatomic) NSTimeInterval abPointA;
@property (nonatomic) NSTimeInterval abPointB;

// Volume multiplier for smooth crossfade / sleep timer fades (0..1, default 1.0)
@property (nonatomic) float fadeGain;

- (BOOL)load:(NSURL *)url error:(NSError **)error; // does not start playing
- (void)unload;                                     // also releases the file
- (void)play;
- (void)pause;
- (void)rewind;                                     // stops at the beginning
- (void)checkABRepeat;                              // called periodically to loop A->B cleanly

// Current CoreAudio default output device (for per-device sound profiles).
+ (BOOL)currentOutputDeviceUID:(NSString **)outUID name:(NSString **)outName;

// Fast loudness measurement (RMS & peak in dBFS) for automatic normalisation.
+ (BOOL)measureLoudnessForURL:(NSURL *)url outRMSDB:(float *)outRMSDB outPeakDB:(float *)outPeakDB;
+ (float)normalizationGainDBForRMS:(float)rmsDB peakDB:(float)peakDB targetDB:(float)targetDB;

// Non-destructive offline render of sourceURL with the given effects to a new audio file (.m4a, .wav, .aiff, .caf).
+ (BOOL)exportURL:(NSURL *)sourceURL
            toURL:(NSURL *)destURL
          settings:(AudioEffectSettings *)settings
       loudnessDB:(NSNumber *)loudnessDB
            error:(NSError **)error;
@end
