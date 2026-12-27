// 2.0 Advanced Audio Analysis: native Accelerate/vDSP BPM detection, musical key detection,
// perceptual acoustic fingerprinting, and SHA-256 content hashing (zero third-party libraries).
#import <Foundation/Foundation.h>

@interface AudioAnalysisResult : NSObject
@property (nonatomic) float bpm;                  // 0 if undetermined, else ~60..200
@property (nonatomic, copy) NSString *musicalKey; // e.g. "C major", "A minor", or ""
@property (nonatomic, copy) NSString *fingerprint; // 16-char hex 64-bit perceptual hash
@property (nonatomic, copy) NSString *sha256;     // 64-char hex exact file hash
@property (nonatomic) double duration;
@property (nonatomic) float rmsDB;
@property (nonatomic) float peakDB;
@end

@interface AudioAnalyzer : NSObject
+ (NSString *)sha256ForURL:(NSURL *)url;
+ (AudioAnalysisResult *)analyzeURL:(NSURL *)url error:(NSError **)error;
+ (NSInteger)hammingDistanceBetweenFingerprint:(NSString *)fpA andFingerprint:(NSString *)fpB;
@end
