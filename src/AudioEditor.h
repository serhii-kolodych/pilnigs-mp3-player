// 1.4 Audio Editor: waveform extraction, non-destructive edit timeline (trim, cut middle,
// silence removal, reverse, fades, gain, markers), format conversion, split, and combine.
#import <Foundation/Foundation.h>
#import "AudioEffects.h"

typedef NS_ENUM(NSInteger, AudioExportFormat) {
    AudioExportFormatM4A = 0,   // AAC 256 kbps (.m4a)
    AudioExportFormatWAV = 1,   // Linear PCM 16-bit (.wav)
    AudioExportFormatAIFF = 2,  // AIFF 16-bit (.aiff)
    AudioExportFormatCAF = 3,   // Core Audio Format (.caf)
    AudioExportFormatALAC = 4,  // Apple Lossless (.m4a)
};

@interface AudioEditSegment : NSObject <NSCopying>
@property (nonatomic) double start;    // seconds in source file
@property (nonatomic) double end;      // seconds in source file
@property (nonatomic) BOOL reversed;
@property (readonly) double duration;
+ (instancetype)segmentWithStart:(double)start end:(double)end reversed:(BOOL)reversed;
@end

@interface AudioEditState : NSObject <NSCopying>
@property (nonatomic) double sourceDuration;
@property (nonatomic, strong) NSMutableArray<AudioEditSegment *> *segments;
@property (nonatomic) double selectionStart;   // in edited timeline seconds
@property (nonatomic) double selectionEnd;     // in edited timeline seconds
@property (nonatomic) double fadeInSeconds;    // 0..10
@property (nonatomic) double fadeOutSeconds;   // 0..10
@property (nonatomic) float volumeGainDB;      // -18..+18
@property (nonatomic) BOOL applyCurrentEQ;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *markers; // sorted seconds in edited timeline

+ (instancetype)initialStateForDuration:(double)duration;
- (double)editedDuration;

// Non-destructive timeline edits (operate in edited timeline coordinates)
- (BOOL)trimToSelection;
- (BOOL)cutSelectionFromMiddle;
- (BOOL)reverseSelection;
- (void)addMarkerAt:(double)time;
- (void)clearMarkers;
@end

@interface WaveformData : NSObject
@property (nonatomic, strong) NSData *peaks;     // binCount * 2 floats: [min0, max0, min1, max1, ...]
@property (nonatomic) NSUInteger binCount;
@property (nonatomic) double duration;
@property (nonatomic) double sampleRate;
@property (nonatomic) NSUInteger channels;
@end

@interface AudioEditor : NSObject

+ (NSString *)fileExtensionForFormat:(AudioExportFormat)format;
+ (NSArray<NSString *> *)formatDisplayNames;

// Extract peak waveform envelope for display (using Accelerate/vDSP).
+ (WaveformData *)loadWaveformForURL:(NSURL *)url bins:(NSUInteger)bins error:(NSError **)error;

// Build an edited-timeline view of waveform peaks reflecting trims, cuts, and reversals.
+ (WaveformData *)waveformForState:(AudioEditState *)state fromSource:(WaveformData *)source bins:(NSUInteger)bins;

// Detect leading/trailing silence and optional internal silences below thresholdDB (e.g. -45 dBFS).
+ (BOOL)detectNonSilentSegmentsInURL:(NSURL *)url
                         thresholdDB:(float)thresholdDB
                   minSilenceSeconds:(double)minSilence
                      removeInternal:(BOOL)removeInternal
                         outSegments:(NSArray<AudioEditSegment *> **)outSegments
                               error:(NSError **)error;

// Render edited state to a new file (refuses to overwrite sourceURL).
+ (BOOL)exportEditedURL:(NSURL *)sourceURL
                  state:(AudioEditState *)state
                effects:(AudioEffectSettings *)effects
             loudnessDB:(NSNumber *)loudnessDB
                  toURL:(NSURL *)destURL
                 format:(AudioExportFormat)format
                  error:(NSError **)error;

// Export only the currently selected fragment [selectionStart..selectionEnd] to a new file.
+ (BOOL)exportSelectionFromURL:(NSURL *)sourceURL
                         state:(AudioEditState *)state
                       effects:(AudioEffectSettings *)effects
                    loudnessDB:(NSNumber *)loudnessDB
                         toURL:(NSURL *)destURL
                        format:(AudioExportFormat)format
                         error:(NSError **)error;

// Split at markers and export numbered files into folder. Returns created URLs.
+ (NSArray<NSURL *> *)splitURL:(NSURL *)sourceURL
                         state:(AudioEditState *)state
                       effects:(AudioEffectSettings *)effects
                    loudnessDB:(NSNumber *)loudnessDB
                    intoFolder:(NSURL *)folder
                        format:(AudioExportFormat)format
                         error:(NSError **)error;

// Combine multiple audio files in order into one new output file.
+ (BOOL)combineURLs:(NSArray<NSURL *> *)urls
              toURL:(NSURL *)destURL
             format:(AudioExportFormat)format
              error:(NSError **)error;
@end
