#import "QualityInspector.h"
#import <AVFoundation/AVFoundation.h>
#import <Accelerate/Accelerate.h>
#import <math.h>

@implementation QualityIssue

- (NSString *)kindDisplayName {
    switch (self.kind) {
        case QualityIssueCorrupted:        return @"Corrupted File";
        case QualityIssueEmpty:            return @"Empty / Incomplete";
        case QualityIssueLowBitrate:       return @"Low Bitrate";
        case QualityIssueExcessiveSilence: return @"Excessive Silence";
        case QualityIssueClipping:         return @"Potential Clipping";
        case QualityIssueUnusuallyQuiet:   return @"Unusually Quiet";
        case QualityIssueMissingMetadata:  return @"Missing Metadata";
        case QualityIssueMissingArtwork:   return @"Missing Artwork";
    }
    return @"Issue";
}

- (NSString *)severity {
    switch (self.kind) {
        case QualityIssueCorrupted:
        case QualityIssueEmpty:
            return @"Error";
        case QualityIssueLowBitrate:
        case QualityIssueExcessiveSilence:
        case QualityIssueClipping:
        case QualityIssueUnusuallyQuiet:
            return @"Warning";
        case QualityIssueMissingMetadata:
        case QualityIssueMissingArtwork:
            return @"Info";
    }
    return @"Info";
}

@end

@implementation QualityInspector

static QualityIssue *MakeIssue(Song *s, QualityIssueKind kind, NSString *detail) {
    QualityIssue *q = [QualityIssue new];
    q.song = s;
    q.kind = kind;
    q.detail = detail;
    return q;
}

+ (NSArray<QualityIssue *> *)inspectSong:(Song *)song {
    NSMutableArray<QualityIssue *> *issues = [NSMutableArray array];
    if (!song || !song.url) return issues;

    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:song.url.path error:nil];
    unsigned long long fsize = [attrs fileSize];
    if (!attrs || fsize < 4096) {
        [issues addObject:MakeIssue(song, QualityIssueEmpty,
                                    [NSString stringWithFormat:@"File size is only %llu bytes", fsize])];
        return issues;
    }

    NSError *err = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:song.url error:&err];
    if (!file || file.length <= 0 || file.processingFormat.sampleRate <= 0) {
        [issues addObject:MakeIssue(song, QualityIssueCorrupted,
                                    err.localizedDescription ?: @"Audio decoder could not open file")];
        return issues;
    }

    AVAudioFormat *fmt = file.processingFormat;
    double sr = fmt.sampleRate;
    double dur = (double)file.length / sr;
    if (dur < 1.0) {
        [issues addObject:MakeIssue(song, QualityIssueEmpty,
                                    [NSString stringWithFormat:@"Duration is only %.2f seconds", dur])];
    }

    // Low bitrate check for lossy formats
    NSString *ext = song.url.pathExtension.lowercaseString;
    BOOL lossy = ([ext isEqualToString:@"mp3"] || [ext isEqualToString:@"m4a"] || [ext isEqualToString:@"aac"] || [ext isEqualToString:@"m4b"]);
    NSInteger kbps = song.bitrate;
    if (kbps <= 0 && dur > 0.5) kbps = (NSInteger)llround(((double)fsize * 8.0) / (dur * 1000.0));
    if (lossy && kbps > 0 && kbps < 128) {
        [issues addObject:MakeIssue(song, QualityIssueLowBitrate,
                                    [NSString stringWithFormat:@"%ld kbps (%@)", (long)kbps, song.format])];
    }

    // Decode waveform statistics: RMS, peak, clipping ratio, and silent fraction
    const AVAudioFrameCount winFrames = (AVAudioFrameCount)MAX(512, llround(sr * 0.1)); // 100ms windows
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:winFrames];

    double sumSq = 0.0;
    double totalSamples = 0.0;
    NSUInteger clippedSamples = 0;
    float peak = 0.0f;
    NSUInteger totalWins = 0, silentWins = 0;
    NSUInteger leadSilent = 0, trailSilent = 0;
    BOOL sawSound = NO;
    float silThresh = powf(10.0f, -50.0f / 20.0f);

    // Sample across file (every window for files <= 180s, or stride for huge files)
    AVAudioFramePosition stepFrames = (dur > 180.0) ? (AVAudioFramePosition)(winFrames * 3) : winFrames;
    for (AVAudioFramePosition pos = 0; pos < file.length; pos += stepFrames) {
        file.framePosition = pos;
        NSError *rErr = nil;
        if (![file readIntoBuffer:buf frameCount:winFrames error:&rErr] || buf.frameLength == 0) break;
        AVAudioFrameCount n = buf.frameLength;
        float winMaxRMS = 0.0f;

        for (AVAudioChannelCount ch = 0; ch < fmt.channelCount; ch++) {
            float *d = buf.floatChannelData[ch];
            if (!d) continue;
            float rms = 0.0f;
            vDSP_rmsqv(d, 1, &rms, n);
            if (rms > winMaxRMS) winMaxRMS = rms;
            for (AVAudioFrameCount i = 0; i < n; i++) {
                float a = fabsf(d[i]);
                if (a > peak) peak = a;
                if (a >= 0.999f) clippedSamples++;
                sumSq += (double)d[i] * (double)d[i];
            }
            totalSamples += n;
        }
        totalWins++;
        if (winMaxRMS < silThresh) {
            silentWins++;
            if (!sawSound) leadSilent++;
            trailSilent++;
        } else {
            sawSound = YES;
            trailSilent = 0;
        }
    }

    if (totalSamples > 0) {
        double rms = sqrt(sumSq / totalSamples);
        float rmsDB = (rms > 1e-6) ? (float)(20.0 * log10(rms)) : -96.0f;
        float peakDB = (peak > 1e-6f) ? (float)(20.0 * log10f(peak)) : -96.0f;
        double clipRatio = (double)clippedSamples / totalSamples;
        double silRatio = (totalWins > 0) ? ((double)silentWins / (double)totalWins) : 0.0;
        double winDur = (double)stepFrames / sr;

        if (clipRatio >= 0.001) {
            [issues addObject:MakeIssue(song, QualityIssueClipping,
                                        [NSString stringWithFormat:@"%.2f%% of samples hit 0 dBFS", clipRatio * 100.0])];
        }
        if (rmsDB < -26.0f || peakDB < -12.0f) {
            [issues addObject:MakeIssue(song, QualityIssueUnusuallyQuiet,
                                        [NSString stringWithFormat:@"RMS %.1f dBFS, peak %.1f dBFS", rmsDB, peakDB])];
        }
        if (silRatio >= 0.20 || (leadSilent * winDur >= 5.0) || (trailSilent * winDur >= 5.0)) {
            [issues addObject:MakeIssue(song, QualityIssueExcessiveSilence,
                                        [NSString stringWithFormat:@"%.0f%% silent (lead %.1fs, trail %.1fs)",
                                         silRatio * 100.0, leadSilent * winDur, trailSilent * winDur])];
        }
    }

    // Metadata & artwork checks
    NSString *fnameStem = song.url.URLByDeletingPathExtension.lastPathComponent ?: @"";
    if (song.artist.length == 0 || song.title.length == 0 || [song.title isEqualToString:fnameStem]) {
        NSMutableArray *missing = [NSMutableArray array];
        if (song.artist.length == 0) [missing addObject:@"artist"];
        if (song.title.length == 0 || [song.title isEqualToString:fnameStem]) [missing addObject:@"title tag"];
        if (missing.count > 0) {
            [issues addObject:MakeIssue(song, QualityIssueMissingMetadata,
                                        [NSString stringWithFormat:@"Missing %@", [missing componentsJoinedByString:@" and "]])];
        }
    }
    if (!song.hasArtwork) {
        [issues addObject:MakeIssue(song, QualityIssueMissingArtwork, @"No embedded album artwork")];
    }

    return issues;
}

+ (NSArray<QualityIssue *> *)inspectSongs:(NSArray<Song *> *)songs
                                 progress:(void (^)(NSUInteger done, NSUInteger total))progress {
    NSMutableArray<QualityIssue *> *all = [NSMutableArray array];
    NSUInteger total = songs.count;
    for (NSUInteger i = 0; i < total; i++) {
        @autoreleasepool {
            [all addObjectsFromArray:[self inspectSong:songs[i]]];
            if (progress) progress(i + 1, total);
        }
    }
    return all;
}

@end
