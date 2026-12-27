#import "AudioEditor.h"
#import "AudioEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <Accelerate/Accelerate.h>
#import <math.h>

// ---------------------------------------------------------------- AudioEditSegment

@implementation AudioEditSegment

+ (instancetype)segmentWithStart:(double)start end:(double)end reversed:(BOOL)reversed {
    AudioEditSegment *s = [AudioEditSegment new];
    s.start = MAX(0.0, start);
    s.end = MAX(s.start, end);
    s.reversed = reversed;
    return s;
}

- (double)duration {
    return MAX(0.0, self.end - self.start);
}

- (id)copyWithZone:(NSZone *)zone {
    return [AudioEditSegment segmentWithStart:self.start end:self.end reversed:self.reversed];
}

@end

// ---------------------------------------------------------------- AudioEditState

@implementation AudioEditState

+ (instancetype)initialStateForDuration:(double)duration {
    AudioEditState *st = [AudioEditState new];
    st.sourceDuration = MAX(0.0, duration);
    st.segments = [NSMutableArray array];
    if (duration > 0.0) {
        [st.segments addObject:[AudioEditSegment segmentWithStart:0.0 end:duration reversed:NO]];
    }
    st.selectionStart = 0.0;
    st.selectionEnd = duration;
    st.fadeInSeconds = 0.0;
    st.fadeOutSeconds = 0.0;
    st.volumeGainDB = 0.0f;
    st.applyCurrentEQ = NO;
    st.markers = [NSMutableArray array];
    return st;
}

- (id)copyWithZone:(NSZone *)zone {
    AudioEditState *c = [AudioEditState new];
    c.sourceDuration = self.sourceDuration;
    c.segments = [NSMutableArray arrayWithCapacity:self.segments.count];
    for (AudioEditSegment *seg in self.segments) [c.segments addObject:[seg copy]];
    c.selectionStart = self.selectionStart;
    c.selectionEnd = self.selectionEnd;
    c.fadeInSeconds = self.fadeInSeconds;
    c.fadeOutSeconds = self.fadeOutSeconds;
    c.volumeGainDB = self.volumeGainDB;
    c.applyCurrentEQ = self.applyCurrentEQ;
    c.markers = [self.markers mutableCopy];
    return c;
}

- (double)editedDuration {
    double total = 0.0;
    for (AudioEditSegment *seg in self.segments) total += seg.duration;
    return total;
}

// Slice the existing segments to keep only edited-timeline range [t0, t1].
- (NSMutableArray<AudioEditSegment *> *)segmentsInRangeFrom:(double)t0 to:(double)t1 {
    NSMutableArray<AudioEditSegment *> *out = [NSMutableArray array];
    if (t1 <= t0 + 0.005) return out;
    double cursor = 0.0;
    for (AudioEditSegment *seg in self.segments) {
        double segLen = seg.duration;
        double segStart = cursor;
        double segEnd = cursor + segLen;
        cursor = segEnd;

        double ov0 = MAX(t0, segStart);
        double ov1 = MIN(t1, segEnd);
        if (ov1 <= ov0 + 0.001) continue;

        double local0 = ov0 - segStart;
        double local1 = ov1 - segStart;
        if (!seg.reversed) {
            [out addObject:[AudioEditSegment segmentWithStart:seg.start + local0
                                                          end:seg.start + local1
                                                     reversed:NO]];
        } else {
            double s0 = seg.end - local1;
            double s1 = seg.end - local0;
            [out addObject:[AudioEditSegment segmentWithStart:s0 end:s1 reversed:YES]];
        }
    }
    return out;
}

- (BOOL)trimToSelection {
    double dur = [self editedDuration];
    double s0 = MAX(0.0, MIN(dur, self.selectionStart));
    double s1 = MAX(s0, MIN(dur, self.selectionEnd));
    if (s1 - s0 < 0.05) return NO;
    NSMutableArray<AudioEditSegment *> *kept = [self segmentsInRangeFrom:s0 to:s1];
    if (kept.count == 0) return NO;
    self.segments = kept;

    // Shift markers inside [s0, s1]
    NSMutableArray<NSNumber *> *newMarkers = [NSMutableArray array];
    for (NSNumber *m in self.markers) {
        double mt = m.doubleValue;
        if (mt > s0 + 0.02 && mt < s1 - 0.02) [newMarkers addObject:@(mt - s0)];
    }
    self.markers = newMarkers;
    self.selectionStart = 0.0;
    self.selectionEnd = [self editedDuration];
    return YES;
}

- (BOOL)cutSelectionFromMiddle {
    double dur = [self editedDuration];
    double s0 = MAX(0.0, MIN(dur, self.selectionStart));
    double s1 = MAX(s0, MIN(dur, self.selectionEnd));
    if (s1 - s0 < 0.05) return NO;
    if (s0 <= 0.02 && s1 >= dur - 0.02) return NO; // cutting everything is not allowed

    NSMutableArray<AudioEditSegment *> *left = [self segmentsInRangeFrom:0.0 to:s0];
    NSMutableArray<AudioEditSegment *> *right = [self segmentsInRangeFrom:s1 to:dur];
    NSMutableArray<AudioEditSegment *> *combined = [NSMutableArray arrayWithArray:left];
    [combined addObjectsFromArray:right];
    if (combined.count == 0) return NO;
    self.segments = combined;

    double cutLen = s1 - s0;
    NSMutableArray<NSNumber *> *newMarkers = [NSMutableArray array];
    for (NSNumber *m in self.markers) {
        double mt = m.doubleValue;
        if (mt < s0) [newMarkers addObject:@(mt)];
        else if (mt > s1) [newMarkers addObject:@(mt - cutLen)];
    }
    self.markers = newMarkers;
    self.selectionStart = 0.0;
    self.selectionEnd = [self editedDuration];
    return YES;
}

- (BOOL)reverseSelection {
    double dur = [self editedDuration];
    double s0 = MAX(0.0, MIN(dur, self.selectionStart));
    double s1 = MAX(s0, MIN(dur, self.selectionEnd));
    if (s1 - s0 < 0.05) return NO;

    NSMutableArray<AudioEditSegment *> *left = [self segmentsInRangeFrom:0.0 to:s0];
    NSMutableArray<AudioEditSegment *> *mid = [self segmentsInRangeFrom:s0 to:s1];
    NSMutableArray<AudioEditSegment *> *right = [self segmentsInRangeFrom:s1 to:dur];
    if (mid.count == 0) return NO;

    NSMutableArray<AudioEditSegment *> *revMid = [NSMutableArray arrayWithCapacity:mid.count];
    for (AudioEditSegment *seg in mid.reverseObjectEnumerator) {
        [revMid addObject:[AudioEditSegment segmentWithStart:seg.start end:seg.end reversed:!seg.reversed]];
    }

    NSMutableArray<AudioEditSegment *> *combined = [NSMutableArray arrayWithArray:left];
    [combined addObjectsFromArray:revMid];
    [combined addObjectsFromArray:right];
    self.segments = combined;
    return YES;
}

- (void)addMarkerAt:(double)time {
    double dur = [self editedDuration];
    if (time <= 0.05 || time >= dur - 0.05) return;
    for (NSNumber *m in self.markers) {
        if (fabs(m.doubleValue - time) < 0.1) return;
    }
    [self.markers addObject:@(time)];
    [self.markers sortUsingSelector:@selector(compare:)];
}

- (void)clearMarkers {
    [self.markers removeAllObjects];
}

@end

// ---------------------------------------------------------------- WaveformData

@implementation WaveformData
@end

// ---------------------------------------------------------------- AudioEditor

@implementation AudioEditor

+ (NSString *)fileExtensionForFormat:(AudioExportFormat)format {
    switch (format) {
        case AudioExportFormatM4A:  return @"m4a";
        case AudioExportFormatWAV:  return @"wav";
        case AudioExportFormatAIFF: return @"aiff";
        case AudioExportFormatCAF:  return @"caf";
        case AudioExportFormatALAC: return @"m4a";
    }
    return @"m4a";
}

+ (NSArray<NSString *> *)formatDisplayNames {
    return @[
        @"M4A (AAC 256 kbps)",
        @"WAV (16-bit PCM)",
        @"AIFF (16-bit PCM)",
        @"CAF (16-bit PCM)",
        @"M4A (Apple Lossless)"
    ];
}

static NSDictionary *OutputSettingsForFormat(AudioExportFormat format, double sampleRate, AVAudioChannelCount channels) {
    switch (format) {
        case AudioExportFormatM4A:
            return @{
                AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                AVSampleRateKey: @(sampleRate),
                AVNumberOfChannelsKey: @(channels),
                AVEncoderBitRateKey: @(256000),
            };
        case AudioExportFormatALAC:
            return @{
                AVFormatIDKey: @(kAudioFormatAppleLossless),
                AVSampleRateKey: @(sampleRate),
                AVNumberOfChannelsKey: @(channels),
                AVEncoderBitDepthHintKey: @16,
            };
        case AudioExportFormatAIFF:
            return @{
                AVFormatIDKey: @(kAudioFormatLinearPCM),
                AVSampleRateKey: @(sampleRate),
                AVNumberOfChannelsKey: @(channels),
                AVLinearPCMBitDepthKey: @16,
                AVLinearPCMIsFloatKey: @NO,
                AVLinearPCMIsBigEndianKey: @YES,
                AVLinearPCMIsNonInterleaved: @NO,
            };
        case AudioExportFormatCAF:
        case AudioExportFormatWAV:
        default:
            return @{
                AVFormatIDKey: @(kAudioFormatLinearPCM),
                AVSampleRateKey: @(sampleRate),
                AVNumberOfChannelsKey: @(channels),
                AVLinearPCMBitDepthKey: @16,
                AVLinearPCMIsFloatKey: @NO,
                AVLinearPCMIsBigEndianKey: @NO,
                AVLinearPCMIsNonInterleaved: @NO,
            };
    }
}

+ (WaveformData *)loadWaveformForURL:(NSURL *)url bins:(NSUInteger)bins error:(NSError **)error {
    if (!url || bins == 0) return nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:error];
    if (!file || file.length <= 0 || file.processingFormat.sampleRate <= 0) {
        if (error && !*error) {
            *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Could not decode audio file for waveform."}];
        }
        return nil;
    }

    AVAudioFormat *fmt = file.processingFormat;
    AVAudioFramePosition totalFrames = file.length;
    NSUInteger numBins = MIN(bins, (NSUInteger)MAX(1, totalFrames));

    float *peaks = calloc(numBins * 2, sizeof(float));
    if (!peaks) return nil;

    const AVAudioFrameCount chunkSize = 32768;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:chunkSize];
    AVAudioFramePosition frameCursor = 0;

    while (frameCursor < totalFrames) {
        NSError *readErr = nil;
        if (![file readIntoBuffer:buf error:&readErr] || buf.frameLength == 0) break;
        AVAudioFrameCount n = buf.frameLength;
        AVAudioChannelCount chCount = fmt.channelCount;

        // Walk frames in strides mapped to bins
        for (AVAudioFrameCount i = 0; i < n; ) {
            NSUInteger bin = (NSUInteger)(((double)(frameCursor + i) / (double)totalFrames) * (double)numBins);
            if (bin >= numBins) bin = numBins - 1;
            AVAudioFramePosition nextBinFrame = (AVAudioFramePosition)ceil(((double)(bin + 1) / (double)numBins) * (double)totalFrames);
            AVAudioFrameCount runEnd = (AVAudioFrameCount)MIN((AVAudioFramePosition)n, MAX((AVAudioFramePosition)(i + 1), nextBinFrame - frameCursor));
            AVAudioFrameCount runLen = runEnd - i;

            float bMin = peaks[bin * 2];
            float bMax = peaks[bin * 2 + 1];
            for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
                float *data = buf.floatChannelData[ch];
                if (!data) continue;
                float cMin = 0.0f, cMax = 0.0f;
                vDSP_minv(data + i, 1, &cMin, runLen);
                vDSP_maxv(data + i, 1, &cMax, runLen);
                if (cMin < bMin) bMin = cMin;
                if (cMax > bMax) bMax = cMax;
            }
            peaks[bin * 2] = bMin;
            peaks[bin * 2 + 1] = bMax;
            i = runEnd;
        }
        frameCursor += n;
    }

    WaveformData *wf = [WaveformData new];
    wf.peaks = [NSData dataWithBytesNoCopy:peaks length:numBins * 2 * sizeof(float) freeWhenDone:YES];
    wf.binCount = numBins;
    wf.duration = (double)totalFrames / fmt.sampleRate;
    wf.sampleRate = fmt.sampleRate;
    wf.channels = fmt.channelCount;
    return wf;
}

+ (WaveformData *)waveformForState:(AudioEditState *)state fromSource:(WaveformData *)source bins:(NSUInteger)bins {
    if (!state || !source || source.binCount == 0 || source.duration <= 0) return source;
    double editedDur = [state editedDuration];
    if (editedDur <= 0.0) return source;

    NSUInteger numBins = MAX(64, bins);
    float *out = calloc(numBins * 2, sizeof(float));
    if (!out) return source;
    const float *src = (const float *)source.peaks.bytes;
    NSUInteger srcBins = source.binCount;

    double cursor = 0.0;
    for (AudioEditSegment *seg in state.segments) {
        double segLen = seg.duration;
        NSUInteger b0 = (NSUInteger)floor((cursor / editedDur) * numBins);
        NSUInteger b1 = (NSUInteger)ceil(((cursor + segLen) / editedDur) * numBins);
        b1 = MIN(numBins, MAX(b0 + 1, b1));

        for (NSUInteger b = b0; b < b1; b++) {
            double frac = (b1 > b0) ? ((double)(b - b0) / (double)(b1 - b0)) : 0.0;
            double srcTime = seg.reversed ? (seg.end - frac * segLen) : (seg.start + frac * segLen);
            NSUInteger sb = (NSUInteger)llround((srcTime / source.duration) * (srcBins - 1));
            if (sb >= srcBins) sb = srcBins - 1;
            out[b * 2] = src[sb * 2];
            out[b * 2 + 1] = src[sb * 2 + 1];
        }
        cursor += segLen;
    }

    WaveformData *wf = [WaveformData new];
    wf.peaks = [NSData dataWithBytesNoCopy:out length:numBins * 2 * sizeof(float) freeWhenDone:YES];
    wf.binCount = numBins;
    wf.duration = editedDur;
    wf.sampleRate = source.sampleRate;
    wf.channels = source.channels;
    return wf;
}

+ (BOOL)detectNonSilentSegmentsInURL:(NSURL *)url
                         thresholdDB:(float)thresholdDB
                   minSilenceSeconds:(double)minSilence
                      removeInternal:(BOOL)removeInternal
                         outSegments:(NSArray<AudioEditSegment *> **)outSegments
                               error:(NSError **)error {
    if (!url) return NO;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:error];
    if (!file || file.length <= 0 || file.processingFormat.sampleRate <= 0) return NO;

    AVAudioFormat *fmt = file.processingFormat;
    double sr = fmt.sampleRate;
    double duration = (double)file.length / sr;
    float thresholdLin = powf(10.0f, thresholdDB / 20.0f);

    // Compute RMS per 50ms window
    AVAudioFrameCount winFrames = (AVAudioFrameCount)MAX(256, llround(sr * 0.05));
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:winFrames];
    NSMutableArray<NSNumber *> *isAudible = [NSMutableArray array];

    while (file.framePosition < file.length) {
        NSError *rErr = nil;
        if (![file readIntoBuffer:buf frameCount:winFrames error:&rErr] || buf.frameLength == 0) break;
        float maxRMS = 0.0f;
        for (AVAudioChannelCount ch = 0; ch < fmt.channelCount; ch++) {
            float *d = buf.floatChannelData[ch];
            if (!d) continue;
            float rms = 0.0f;
            vDSP_rmsqv(d, 1, &rms, buf.frameLength);
            if (rms > maxRMS) maxRMS = rms;
        }
        [isAudible addObject:@(maxRMS >= thresholdLin)];
    }

    if (isAudible.count == 0) {
        if (outSegments) *outSegments = @[[AudioEditSegment segmentWithStart:0 end:duration reversed:NO]];
        return YES;
    }

    NSInteger firstAud = -1, lastAud = -1;
    for (NSInteger i = 0; i < (NSInteger)isAudible.count; i++) {
        if (isAudible[i].boolValue) {
            if (firstAud < 0) firstAud = i;
            lastAud = i;
        }
    }
    if (firstAud < 0) {
        // Entire file is silent; keep original so we don't produce an empty file
        if (outSegments) *outSegments = @[[AudioEditSegment segmentWithStart:0 end:duration reversed:NO]];
        return YES;
    }

    double winSec = (double)winFrames / sr;
    double leadStart = MAX(0.0, (double)firstAud * winSec - 0.05);
    double trailEnd = MIN(duration, (double)(lastAud + 1) * winSec + 0.05);

    if (!removeInternal) {
        if (outSegments) *outSegments = @[[AudioEditSegment segmentWithStart:leadStart end:trailEnd reversed:NO]];
        return YES;
    }

    // Also remove internal silent runs >= minSilence
    NSInteger minSilentWins = (NSInteger)ceil(MAX(0.5, minSilence) / winSec);
    NSMutableArray<AudioEditSegment *> *segs = [NSMutableArray array];
    NSInteger runStart = firstAud;
    NSInteger silentCount = 0;

    for (NSInteger i = firstAud; i <= lastAud; i++) {
        if (!isAudible[i].boolValue) {
            silentCount++;
        } else {
            if (silentCount >= minSilentWins) {
                NSInteger segEndWin = i - silentCount;
                double s0 = MAX(0.0, runStart * winSec - 0.03);
                double s1 = MIN(duration, (segEndWin + 1) * winSec + 0.03);
                if (s1 > s0 + 0.05) {
                    [segs addObject:[AudioEditSegment segmentWithStart:s0 end:s1 reversed:NO]];
                }
                runStart = i;
            }
            silentCount = 0;
        }
    }
    double finalS0 = MAX(0.0, runStart * winSec - 0.03);
    if (trailEnd > finalS0 + 0.05) {
        [segs addObject:[AudioEditSegment segmentWithStart:finalS0 end:trailEnd reversed:NO]];
    }
    if (segs.count == 0) {
        [segs addObject:[AudioEditSegment segmentWithStart:leadStart end:trailEnd reversed:NO]];
    }
    if (outSegments) *outSegments = segs;
    return YES;
}

// Helper: render segments + fades + volume gain into a WAV or target format file.
static BOOL RenderSegmentsToFile(NSURL *sourceURL,
                                 NSArray<AudioEditSegment *> *segments,
                                 double fadeInSeconds,
                                 double fadeOutSeconds,
                                 float volumeGainDB,
                                 NSURL *destURL,
                                 AudioExportFormat format,
                                 NSError **error) {
    AVAudioFile *sourceFile = [[AVAudioFile alloc] initForReading:sourceURL error:error];
    if (!sourceFile || sourceFile.length <= 0) return NO;

    AVAudioFormat *fmt = sourceFile.processingFormat;
    double sr = fmt.sampleRate;
    AVAudioChannelCount chCount = fmt.channelCount;

    // Total output frames
    AVAudioFramePosition totalOutFrames = 0;
    for (AudioEditSegment *seg in segments) {
        AVAudioFramePosition f0 = (AVAudioFramePosition)llround(seg.start * sr);
        AVAudioFramePosition f1 = (AVAudioFramePosition)llround(seg.end * sr);
        f0 = MAX(0, MIN(sourceFile.length, f0));
        f1 = MAX(f0, MIN(sourceFile.length, f1));
        totalOutFrames += (f1 - f0);
    }
    if (totalOutFrames <= 0) {
        if (error) *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:2
                                            userInfo:@{NSLocalizedDescriptionKey: @"Selection is empty."}];
        return NO;
    }

    [[NSFileManager defaultManager] removeItemAtURL:destURL error:nil];
    NSDictionary *settings = OutputSettingsForFormat(format, sr, chCount);
    AVAudioFile *outFile = [[AVAudioFile alloc] initForWriting:destURL settings:settings error:error];
    if (!outFile) return NO;

    float gainLin = powf(10.0f, volumeGainDB / 20.0f);
    AVAudioFramePosition fadeInFrames = (AVAudioFramePosition)llround(MAX(0.0, fadeInSeconds) * sr);
    AVAudioFramePosition fadeOutFrames = (AVAudioFramePosition)llround(MAX(0.0, fadeOutSeconds) * sr);
    AVAudioFramePosition spliceFrames = (AVAudioFramePosition)llround(0.004 * sr); // 4ms anti-click edge ramp

    const AVAudioFrameCount chunkCap = 16384;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:chunkCap];
    AVAudioFramePosition outCursor = 0;

    for (NSUInteger sIdx = 0; sIdx < segments.count; sIdx++) {
        AudioEditSegment *seg = segments[sIdx];
        AVAudioFramePosition f0 = (AVAudioFramePosition)llround(seg.start * sr);
        AVAudioFramePosition f1 = (AVAudioFramePosition)llround(seg.end * sr);
        f0 = MAX(0, MIN(sourceFile.length, f0));
        f1 = MAX(f0, MIN(sourceFile.length, f1));
        AVAudioFramePosition segFrames = f1 - f0;
        if (segFrames <= 0) continue;

        BOOL rampStart = (sIdx > 0);
        BOOL rampEnd = (sIdx + 1 < segments.count);

        AVAudioFramePosition segWritten = 0;
        while (segWritten < segFrames) {
            AVAudioFrameCount toRead = (AVAudioFrameCount)MIN((AVAudioFramePosition)chunkCap, segFrames - segWritten);
            AVAudioFramePosition readPos = seg.reversed ? (f1 - segWritten - toRead) : (f0 + segWritten);
            sourceFile.framePosition = readPos;

            NSError *readErr = nil;
            if (![sourceFile readIntoBuffer:buf frameCount:toRead error:&readErr] || buf.frameLength == 0) {
                if (error && !*error) *error = readErr;
                return NO;
            }
            AVAudioFrameCount n = buf.frameLength;

            for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
                float *d = buf.floatChannelData[ch];
                if (!d) continue;
                if (seg.reversed) {
                    vDSP_vrvrs(d, 1, n);
                }
                if (fabsf(gainLin - 1.0f) > 0.001f) {
                    vDSP_vsmul(d, 1, &gainLin, d, 1, n);
                }
                // Apply global fade-in, fade-out, splice anti-click, and soft clamp
                for (AVAudioFrameCount i = 0; i < n; i++) {
                    AVAudioFramePosition gPos = outCursor + i;
                    AVAudioFramePosition sPos = segWritten + i;
                    float env = 1.0f;
                    if (fadeInFrames > 0 && gPos < fadeInFrames) {
                        float t = (float)gPos / (float)fadeInFrames;
                        env *= 0.5f * (1.0f - cosf((float)M_PI * t));
                    }
                    if (fadeOutFrames > 0 && gPos >= totalOutFrames - fadeOutFrames) {
                        float t = (float)(totalOutFrames - gPos) / (float)fadeOutFrames;
                        env *= 0.5f * (1.0f - cosf((float)M_PI * MAX(0.0f, t)));
                    }
                    if (rampStart && sPos < spliceFrames) {
                        env *= (float)sPos / (float)spliceFrames;
                    }
                    if (rampEnd && sPos >= segFrames - spliceFrames) {
                        env *= (float)(segFrames - sPos) / (float)spliceFrames;
                    }
                    float sample = d[i] * env;
                    if (sample > 1.0f) sample = 1.0f;
                    else if (sample < -1.0f) sample = -1.0f;
                    d[i] = sample;
                }
            }

            if (![outFile writeFromBuffer:buf error:error]) return NO;
            segWritten += n;
            outCursor += n;
        }
    }
    return YES;
}

+ (BOOL)exportEditedURL:(NSURL *)sourceURL
                  state:(AudioEditState *)state
                effects:(AudioEffectSettings *)effects
             loudnessDB:(NSNumber *)loudnessDB
                  toURL:(NSURL *)destURL
                 format:(AudioExportFormat)format
                  error:(NSError **)error {
    if (!sourceURL || !state || !destURL) return NO;
    if ([sourceURL.URLByStandardizingPath.path isEqualToString:destURL.URLByStandardizingPath.path]) {
        if (error) {
            *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:3
                                     userInfo:@{NSLocalizedDescriptionKey: @"Export must write to a new file so the original audio stays untouched."}];
        }
        return NO;
    }

    if (state.applyCurrentEQ && effects && ![effects isFlat]) {
        // Two-stage: render edits to temporary WAV, then apply AudioEngine offline effects to destURL.
        NSURL *tmpWav = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                                [NSString stringWithFormat:@"easyplayer_edit_%@.wav", NSUUID.UUID.UUIDString]]];
        BOOL ok1 = RenderSegmentsToFile(sourceURL, state.segments, state.fadeInSeconds, state.fadeOutSeconds,
                                        state.volumeGainDB, tmpWav, AudioExportFormatWAV, error);
        if (!ok1) {
            [[NSFileManager defaultManager] removeItemAtURL:tmpWav error:nil];
            return NO;
        }
        BOOL ok2 = [AudioEngine exportURL:tmpWav toURL:destURL settings:effects loudnessDB:loudnessDB error:error];
        [[NSFileManager defaultManager] removeItemAtURL:tmpWav error:nil];
        return ok2;
    }

    return RenderSegmentsToFile(sourceURL, state.segments, state.fadeInSeconds, state.fadeOutSeconds,
                                state.volumeGainDB, destURL, format, error);
}

+ (BOOL)exportSelectionFromURL:(NSURL *)sourceURL
                         state:(AudioEditState *)state
                       effects:(AudioEffectSettings *)effects
                    loudnessDB:(NSNumber *)loudnessDB
                         toURL:(NSURL *)destURL
                        format:(AudioExportFormat)format
                         error:(NSError **)error {
    AudioEditState *trimmed = [state copy];
    if (![trimmed trimToSelection]) {
        if (error) *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Select a valid region before exporting a fragment."}];
        return NO;
    }
    return [self exportEditedURL:sourceURL state:trimmed effects:effects loudnessDB:loudnessDB toURL:destURL format:format error:error];
}

+ (NSArray<NSURL *> *)splitURL:(NSURL *)sourceURL
                         state:(AudioEditState *)state
                       effects:(AudioEffectSettings *)effects
                    loudnessDB:(NSNumber *)loudnessDB
                    intoFolder:(NSURL *)folder
                        format:(AudioExportFormat)format
                         error:(NSError **)error {
    if (!sourceURL || !state || !folder) return nil;
    double dur = [state editedDuration];
    NSMutableArray<NSNumber *> *points = [NSMutableArray arrayWithObject:@(0.0)];
    for (NSNumber *m in state.markers) {
        if (m.doubleValue > 0.05 && m.doubleValue < dur - 0.05) [points addObject:m];
    }
    [points addObject:@(dur)];

    NSString *baseName = sourceURL.URLByDeletingPathExtension.lastPathComponent ?: @"Track";
    NSString *ext = [self fileExtensionForFormat:format];
    NSMutableArray<NSURL *> *created = [NSMutableArray array];

    for (NSUInteger i = 0; i + 1 < points.count; i++) {
        AudioEditState *part = [state copy];
        part.selectionStart = points[i].doubleValue;
        part.selectionEnd = points[i + 1].doubleValue;
        part.fadeInSeconds = (i == 0) ? state.fadeInSeconds : 0.0;
        part.fadeOutSeconds = (i + 2 == points.count) ? state.fadeOutSeconds : 0.0;
        if (![part trimToSelection]) continue;

        NSString *fname = [NSString stringWithFormat:@"%02lu - %@.%@", (unsigned long)(i + 1), baseName, ext];
        NSURL *dest = [folder URLByAppendingPathComponent:fname];
        if (![self exportEditedURL:sourceURL state:part effects:effects loudnessDB:loudnessDB toURL:dest format:format error:error]) {
            return nil;
        }
        [created addObject:dest];
    }
    return created;
}

+ (BOOL)combineURLs:(NSArray<NSURL *> *)urls
              toURL:(NSURL *)destURL
             format:(AudioExportFormat)format
              error:(NSError **)error {
    if (urls.count < 2 || !destURL) {
        if (error) *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:5
                                            userInfo:@{NSLocalizedDescriptionKey: @"Choose at least two audio files to combine."}];
        return NO;
    }

    // Use the first readable file's sample rate & channel count as the common format (at least stereo if any input is stereo).
    double targetSR = 44100.0;
    AVAudioChannelCount targetCh = 2;
    NSString *destPath = destURL.URLByStandardizingPath.path;
    for (NSURL *u in urls) {
        NSString *srcPath = u.URLByStandardizingPath.path;
        if (srcPath.length && destPath.length && [srcPath caseInsensitiveCompare:destPath] == NSOrderedSame) {
            if (error) *error = [NSError errorWithDomain:@"EasyPlayerEditor" code:6
                                                userInfo:@{NSLocalizedDescriptionKey: @"Choose a new file name. Combining cannot overwrite one of the original files."}];
            return NO;
        }
    }

    AVAudioFile *first = [[AVAudioFile alloc] initForReading:urls[0] error:error];
    if (!first) return NO;
    targetSR = first.processingFormat.sampleRate > 0 ? first.processingFormat.sampleRate : 44100.0;
    targetCh = MAX(1, MIN(2, first.processingFormat.channelCount));
    AVAudioFormat *commonFmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:targetSR channels:targetCh];

    NSString *tmpName = [NSString stringWithFormat:@".easyplayer-combine-%@.%@", NSUUID.UUID.UUIDString, destURL.pathExtension.length ? destURL.pathExtension : @"wav"];
    NSURL *tmpURL = [destURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:tmpName];
    NSDictionary *settings = OutputSettingsForFormat(format, targetSR, targetCh);
    AVAudioFile *outFile = [[AVAudioFile alloc] initForWriting:tmpURL settings:settings error:error];
    if (!outFile) return NO;

    const AVAudioFrameCount chunkCap = 16384;
    for (NSURL *u in urls) {
        AVAudioFile *inFile = [[AVAudioFile alloc] initForReading:u error:error];
        if (!inFile || inFile.length <= 0) {
            outFile = nil;
            [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
            return NO;
        }

        AVAudioFormat *inFmt = inFile.processingFormat;
        BOOL sameFmt = (inFmt.sampleRate == commonFmt.sampleRate && inFmt.channelCount == commonFmt.channelCount);
        if (sameFmt) {
            AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:inFmt frameCapacity:chunkCap];
            while (inFile.framePosition < inFile.length) {
                NSError *rErr = nil;
                if (![inFile readIntoBuffer:buf error:&rErr] || buf.frameLength == 0) break;
                if (![outFile writeFromBuffer:buf error:error]) {
                    outFile = nil;
                    [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
                    return NO;
                }
            }
        } else {
            AVAudioConverter *conv = [[AVAudioConverter alloc] initFromFormat:inFmt toFormat:commonFmt];
            AVAudioPCMBuffer *inBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:inFmt frameCapacity:chunkCap];
            AVAudioPCMBuffer *outBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:commonFmt frameCapacity:chunkCap];
            __block BOOL eof = NO;
            while (!eof) {
                NSError *convErr = nil;
                AVAudioConverterOutputStatus st = [conv convertToBuffer:outBuf error:&convErr
                    withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount inNumberOfPackets, AVAudioConverterInputStatus *outStatus) {
                        NSError *rErr = nil;
                        if (inFile.framePosition >= inFile.length || ![inFile readIntoBuffer:inBuf error:&rErr] || inBuf.frameLength == 0) {
                            eof = YES;
                            *outStatus = AVAudioConverterInputStatus_EndOfStream;
                            return nil;
                        }
                        *outStatus = AVAudioConverterInputStatus_HaveData;
                        return inBuf;
                    }];
                if (st == AVAudioConverterOutputStatus_Error) {
                    if (error) *error = convErr;
                    outFile = nil;
                    [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
                    return NO;
                }
                if (outBuf.frameLength > 0) {
                    if (![outFile writeFromBuffer:outBuf error:error]) {
                        outFile = nil;
                        [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
                        return NO;
                    }
                }
                if (st == AVAudioConverterOutputStatus_EndOfStream) break;
            }
        }
    }
    outFile = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:destURL.path]) {
        if (![fm replaceItemAtURL:destURL withItemAtURL:tmpURL backupItemName:nil options:0 resultingItemURL:nil error:error]) {
            [fm removeItemAtURL:tmpURL error:nil];
            return NO;
        }
    } else if (![fm moveItemAtURL:tmpURL toURL:destURL error:error]) {
        [fm removeItemAtURL:tmpURL error:nil];
        return NO;
    }
    return YES;
}

@end
