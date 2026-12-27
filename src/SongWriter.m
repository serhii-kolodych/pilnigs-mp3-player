#import "SongWriter.h"
#import <AVFoundation/AVFoundation.h>

static BOOL Failure(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"EasyPlayerSongWriter" code:1
                                       userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}

@interface SongWriter ()
@property (strong) NSNumber *loudness;
@property (strong) NSDictionary *original;
@property (readwrite, strong) NSURL *backup;
@end

@implementation SongWriter
- (instancetype)initWithURL:(NSURL *)url timeline:(AudioEditState *)timeline
                    effects:(AudioEffectSettings *)effects loudness:(NSNumber *)loudness {
    if (!(self = [super init])) return nil;
    _source = url.URLByStandardizingPath;
    _original = [NSFileManager.defaultManager attributesOfItemAtPath:_source.path error:nil];
    _timeline = [timeline copy];
    _timeline.applyCurrentEQ = YES;
    _effects = [effects copy] ?: [AudioEffectSettings flatSettings];
    // Crossfade is a transition between tracks, not an effect on an individual file.
    _effects.crossfadeSeconds = 0;
    _loudness = loudness;
    return self;
}

- (double)outputDuration {
    return self.timeline.editedDuration / MAX(.5, self.effects.playbackRate);
}

- (BOOL)hasAudioChanges {
    AudioEditSegment *first = self.timeline.segments.firstObject;
    return self.timeline.segments.count != 1 || first.reversed || first.start > 0 ||
        fabs(first.end-self.timeline.sourceDuration) > .00001 || self.timeline.fadeInSeconds > 0 ||
        self.timeline.fadeOutSeconds > 0 || self.timeline.volumeGainDB != 0 || !self.effects.isFlat;
}

+ (NSString *)mp3Encoder {
    for (NSString *path in @[@"/opt/homebrew/bin/lame", @"/usr/local/bin/lame"])
        if ([NSFileManager.defaultManager isExecutableFileAtPath:path]) return path;
    return nil;
}

- (BOOL)sourceUnchanged {
    NSDictionary *now = [NSFileManager.defaultManager attributesOfItemAtPath:self.source.path error:nil];
    for (NSString *key in @[NSFileSystemFileNumber,NSFileSystemNumber,NSFileSize,NSFileModificationDate])
        if (![self.original[key] isEqual:now[key]]) return NO;
    return [now.fileType isEqual:NSFileTypeRegular];
}

// LAME writes an untagged stream. Keep the original ID3 blocks, including the cover.
- (BOOL)copyMP3TagsTo:(NSURL *)file error:(NSError **)error {
    NSData *src = [NSData dataWithContentsOfURL:self.source options:NSDataReadingMappedIfSafe error:error];
    if (!src) return NO;
    const unsigned char *b = src.bytes;
    NSUInteger prefix = 0;
    if (src.length >= 10 && memcmp(b,"ID3",3)==0) {
        prefix = 10 + ((b[6]&127)<<21) + ((b[7]&127)<<14) + ((b[8]&127)<<7) + (b[9]&127);
        if (b[3]==4 && (b[5]&16)) prefix += 10;
        if (prefix > src.length) return Failure(error, @"The MP3 tag is incomplete.");
    }
    BOOL tail = src.length >= 128 && !memcmp(b+src.length-128,"TAG",3);
    if (!prefix && !tail) return YES;
    NSData *encoded = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:error];
    if (!encoded) return NO;
    NSMutableData *tagged = [NSMutableData dataWithBytes:b length:prefix];
    [tagged appendData:encoded];
    if (tail) [tagged appendBytes:b+src.length-128 length:128];
    return [tagged writeToURL:file options:NSDataWritingAtomic error:error];
}

- (BOOL)encodeWAV:(NSURL *)wav to:(NSURL *)out lossless:(BOOL)lossless error:(NSError **)error {
    NSString *ext = out.pathExtension.lowercaseString;
    NSTask *task = [NSTask new];
    if ([ext isEqual:@"mp3"]) {
        NSString *encoder = SongWriter.mp3Encoder;
        if (!encoder) return Failure(error, @"MP3 updates need LAME. Export a WAV or M4A copy instead.");
        task.executableURL = [NSURL fileURLWithPath:encoder];
        task.arguments = @[@"--silent",@"-V",@"0",wav.path,out.path];
    } else {
        NSDictionary *pairs = @{@"m4a":@[@"m4af",lossless ? @"alac" : @"aac"], @"m4b":@[@"m4bf",@"aac"],
                                @"aac":@[@"adts",@"aac"], @"flac":@[@"flac",@"flac"], @"caf":@[@"caff",@"LEI16"],
                                @"aif":@[@"AIFF",@"BEI16"], @"aiff":@[@"AIFF",@"BEI16"]};
        NSArray *pair = pairs[ext];
        if (!pair) return Failure(error, @"Choose a supported audio format.");
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/afconvert"];
        NSMutableArray *args = [@[@"-f",pair[0],@"-d",pair[1]] mutableCopy];
        if ([pair[1] isEqual:@"aac"]) {
            AVAudioFile *pcm = [[AVAudioFile alloc] initForReading:wav error:error];
            if (!pcm) return NO;
            if (pcm.processingFormat.sampleRate >= 44100)
                [args addObjectsFromArray:@[@"-b",pcm.processingFormat.channelCount == 1 ? @"128000" : @"256000"]];
        }
        [args addObjectsFromArray:@[wav.path,out.path]];
        task.arguments = args;
    }
    if (![task launchAndReturnError:error]) return NO;
    [task waitUntilExit];
    if (task.terminationStatus != 0) return Failure(error, @"The audio encoder failed. The original is unchanged.");
    if ([ext isEqual:@"mp3"] && [self.source.pathExtension.lowercaseString isEqual:@"mp3"])
        return [self copyMP3TagsTo:out error:error];
    return YES;
}

- (BOOL)writeToURL:(NSURL *)destination update:(BOOL)update losslessM4A:(BOOL)lossless error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL same = [self.source.path isEqual:destination.URLByStandardizingPath.path];
    if (!destination.isFileURL || update != same || (!update && [fm fileExistsAtPath:destination.path]))
        return Failure(error, @"Export needs a new filename. No file was replaced.");
    if (![self sourceUnchanged]) return Failure(error, @"The source file changed or is unavailable. Reopen it before saving.");
    if ([destination.pathExtension.lowercaseString isEqual:@"mp3"] && !SongWriter.mp3Encoder)
        return Failure(error, @"MP3 updates need LAME. Export a WAV or M4A copy instead.");
    if (update && !self.hasAudioChanges) return Failure(error, @"There are no audio changes to save.");
    if (update && ![fm isWritableFileAtPath:self.source.path]) return Failure(error, @"The song is read-only. Export a new copy instead.");
    AVAudioFile *input = [[AVAudioFile alloc] initForReading:self.source error:error];
    if (!input) return NO;
    if (fabs(input.length/input.processingFormat.sampleRate-self.timeline.sourceDuration) > .05)
        return Failure(error, @"The song duration changed. Reload the song before saving.");
    if (update) lossless = input.fileFormat.streamDescription->mFormatID == kAudioFormatAppleLossless;
    NSURL *parent = destination.URLByDeletingLastPathComponent;
    NSString *uid = NSUUID.UUID.UUIDString;
    NSURL *stage = [parent URLByAppendingPathComponent:[@".easyplayer-" stringByAppendingString:uid] isDirectory:YES];
    if (![fm createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:nil error:error]) return NO;
    @try {
        NSURL *wav = [stage URLByAppendingPathComponent:@"render.wav"];
        NSURL *out = [stage URLByAppendingPathComponent:destination.lastPathComponent];
        if (![AudioEditor exportEditedURL:self.source state:self.timeline effects:self.effects loudnessDB:self.loudness
                                    toURL:wav format:AudioExportFormatWAV error:error]) return NO;
        if ([destination.pathExtension.lowercaseString isEqual:@"wav"]) out = wav;
        else if (![self encodeWAV:wav to:out lossless:lossless error:error]) return NO;

        AVAudioFile *check = [[AVAudioFile alloc] initForReading:out error:error];
        if (!check) return NO;
        double seconds = check.length / check.processingFormat.sampleRate;
        if (!(seconds > 0) || fabs(seconds-self.outputDuration) > MAX(.2,self.outputDuration*.003))
            return Failure(error, @"The rendered audio did not pass the duration check. The original is unchanged.");
        if (![self sourceUnchanged]) return Failure(error, @"The source changed during rendering. Nothing was saved.");
        if (!update) return [fm moveItemAtURL:out toURL:destination error:error];

        // The backup is hidden from the folder scanner and never overwritten by subsequent saves.
        NSURL *backups = [parent URLByAppendingPathComponent:@".Easy Player Backups" isDirectory:YES];
        NSURL *folder = [backups URLByAppendingPathComponent:uid isDirectory:YES];
        NSURL *backup = [folder URLByAppendingPathComponent:self.source.lastPathComponent];
        if (![fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:error] ||
            ![fm copyItemAtURL:self.source toURL:backup error:error]) return NO;
        self.backup = backup;
        if (![fm contentsEqualAtPath:backup.path andPath:self.source.path] || ![self sourceUnchanged])
            return Failure(error, @"Could not verify the backup. The original is unchanged.");
        return [fm replaceItemAtURL:self.source withItemAtURL:out backupItemName:nil
                           options:0 resultingItemURL:nil error:error];
    } @catch (NSException *exception) {
        return Failure(error, exception.reason ?: @"Could not render the song.");
    } @finally {
        [fm removeItemAtURL:stage error:nil];
    }
}
@end
