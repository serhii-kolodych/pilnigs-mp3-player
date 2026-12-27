#import "AudioEditor.h"

// A frozen snapshot of the song and both panels. Rendering is done off the UI thread.
@interface SongWriter : NSObject
@property (readonly, strong) NSURL *source;
@property (readonly, strong) NSURL *backup;
@property (readonly, copy) AudioEditState *timeline;
@property (readonly, copy) AudioEffectSettings *effects;
@property (readonly) double outputDuration;
@property (readonly) BOOL hasAudioChanges;
- (instancetype)initWithURL:(NSURL *)url timeline:(AudioEditState *)timeline
                    effects:(AudioEffectSettings *)effects loudness:(NSNumber *)loudness;
+ (NSString *)mp3Encoder;
- (BOOL)writeToURL:(NSURL *)destination update:(BOOL)update losslessM4A:(BOOL)lossless error:(NSError **)error;
@end
