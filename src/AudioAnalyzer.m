#import "AudioAnalyzer.h"
#import <AVFoundation/AVFoundation.h>
#import <Accelerate/Accelerate.h>
#import <CommonCrypto/CommonDigest.h>
#import <math.h>

@implementation AudioAnalysisResult
@end

// Krumhansl-Schmuckler major & minor key profiles (C, C#, D, D#, E, F, F#, G, G#, A, A#, B)
static const float kMajorProfile[12] = { 6.35f, 2.23f, 3.48f, 2.33f, 4.38f, 4.09f, 2.52f, 5.19f, 2.39f, 3.66f, 2.29f, 2.88f };
static const float kMinorProfile[12] = { 6.33f, 2.68f, 3.52f, 5.38f, 2.60f, 3.53f, 2.54f, 4.75f, 3.98f, 2.69f, 3.34f, 3.17f };
static NSString *const kPitchNames[12] = { @"C", @"C#", @"D", @"Eb", @"E", @"F", @"F#", @"G", @"Ab", @"A", @"Bb", @"B" };

@implementation AudioAnalyzer

+ (NSString *)sha256ForURL:(NSURL *)url {
    if (!url) return @"";
    NSInputStream *stream = [NSInputStream inputStreamWithURL:url];
    if (!stream) return @"";
    [stream open];
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    uint8_t buf[65536];
    NSInteger n = 0;
    while ((n = [stream read:buf maxLength:sizeof(buf)]) > 0) {
        CC_SHA256_Update(&ctx, buf, (CC_LONG)n);
    }
    [stream close];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

static float PearsonCorr12(const float a[12], const float b[12], int shift) {
    float meanA = 0, meanB = 0;
    for (int i = 0; i < 12; i++) { meanA += a[i]; meanB += b[i]; }
    meanA /= 12.0f;
    meanB /= 12.0f;
    float num = 0, denA = 0, denB = 0;
    for (int i = 0; i < 12; i++) {
        float da = a[(i + shift) % 12] - meanA;
        float db = b[i] - meanB;
        num += da * db;
        denA += da * da;
        denB += db * db;
    }
    float den = sqrtf(denA * denB);
    return (den > 1e-6f) ? (num / den) : -1.0f;
}

+ (AudioAnalysisResult *)analyzeURL:(NSURL *)url error:(NSError **)error {
    if (!url) return nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:error];
    if (!file || file.length <= 0 || file.processingFormat.sampleRate <= 0) {
        if (error && !*error) {
            *error = [NSError errorWithDomain:@"EasyPlayerAnalyzer" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Could not decode audio file."}];
        }
        return nil;
    }

    AVAudioFormat *fmt = file.processingFormat;
    double sr = fmt.sampleRate;
    double duration = (double)file.length / sr;

    // Read up to 60 seconds (centered if longer than 60s) into mono float array
    double analyzeSec = MIN(duration, 60.0);
    AVAudioFramePosition startFrame = (duration > 60.0) ? (AVAudioFramePosition)((duration - 60.0) * 0.5 * sr) : 0;
    AVAudioFramePosition framesToRead = (AVAudioFramePosition)MIN(file.length - startFrame, (AVAudioFramePosition)(analyzeSec * sr));
    if (framesToRead < 512) return nil;

    // Decimate to ~22050 Hz for fast FFT & onset detection
    NSInteger decim = (sr >= 40000.0) ? 2 : 1;
    double effSR = sr / (double)decim;
    NSUInteger monoCap = (NSUInteger)(framesToRead / decim) + 16;
    float *mono = calloc(monoCap, sizeof(float));
    if (!mono) return nil;

    file.framePosition = startFrame;
    const AVAudioFrameCount chunk = 16384;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:chunk];
    NSUInteger monoCount = 0;
    double sumSq = 0.0;
    float peak = 0.0f;
    AVAudioFramePosition readTotal = 0;

    while (readTotal < framesToRead) {
        AVAudioFrameCount want = (AVAudioFrameCount)MIN((AVAudioFramePosition)chunk, framesToRead - readTotal);
        NSError *rErr = nil;
        if (![file readIntoBuffer:buf frameCount:want error:&rErr] || buf.frameLength == 0) break;
        AVAudioFrameCount n = buf.frameLength;
        AVAudioChannelCount chCount = fmt.channelCount;
        float invCh = 1.0f / (float)MAX(1, chCount);

        for (AVAudioFrameCount i = 0; i < n; i += decim) {
            float s = 0.0f;
            for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
                float *d = buf.floatChannelData[ch];
                if (d) s += d[i];
            }
            s *= invCh;
            if (monoCount < monoCap) mono[monoCount++] = s;
            float a = fabsf(s);
            if (a > peak) peak = a;
            sumSq += (double)s * (double)s;
        }
        readTotal += n;
    }

    AudioAnalysisResult *res = [AudioAnalysisResult new];
    res.duration = duration;
    res.sha256 = [self sha256ForURL:url];
    double rms = (monoCount > 0) ? sqrt(sumSq / (double)monoCount) : 0.0;
    res.rmsDB = (rms > 1e-6) ? (float)(20.0 * log10(rms)) : -96.0f;
    res.peakDB = (peak > 1e-6f) ? (float)(20.0 * log10f(peak)) : -96.0f;

    // 1. BPM Detection via onset strength envelope + autocorrelation
    const NSUInteger hop = 512;
    const NSUInteger win = 1024;
    if (monoCount > win + hop * 8) {
        NSUInteger nFrames = (monoCount - win) / hop;
        float *energy = calloc(nFrames, sizeof(float));
        float *onset = calloc(nFrames, sizeof(float));
        if (energy && onset) {
            for (NSUInteger f = 0; f < nFrames; f++) {
                float e = 0.0f;
                vDSP_svesq(mono + f * hop, 1, &e, win);
                energy[f] = sqrtf(e / (float)win);
            }
            // Half-wave rectified first difference (onset strength)
            float meanOnset = 0.0f;
            for (NSUInteger f = 1; f < nFrames; f++) {
                float diff = energy[f] - energy[f - 1];
                onset[f] = diff > 0.0f ? diff : 0.0f;
                meanOnset += onset[f];
            }
            meanOnset /= (float)MAX(1, nFrames);
            for (NSUInteger f = 0; f < nFrames; f++) onset[f] -= meanOnset;

            double envRate = effSR / (double)hop;
            NSInteger minLag = (NSInteger)floor(envRate * 60.0 / 200.0); // 200 BPM
            NSInteger maxLag = (NSInteger)ceil(envRate * 60.0 / 60.0);   // 60 BPM
            if (maxLag >= (NSInteger)nFrames / 2) maxLag = (NSInteger)nFrames / 2 - 1;

            float bestScore = -1.0f;
            NSInteger bestLag = 0;
            for (NSInteger lag = MAX(2, minLag); lag <= maxLag; lag++) {
                float corr = 0.0f;
                NSUInteger count = nFrames - (NSUInteger)lag;
                vDSP_dotpr(onset, 1, onset + lag, 1, &corr, count);
                corr /= (float)MAX(1, count);

                // Add harmonic reinforcement at 2*lag if within range
                if (lag * 2 < (NSInteger)nFrames / 2) {
                    float c2 = 0.0f;
                    vDSP_dotpr(onset, 1, onset + lag * 2, 1, &c2, nFrames - (NSUInteger)(lag * 2));
                    corr += 0.35f * (c2 / (float)(nFrames - (NSUInteger)(lag * 2)));
                }

                // Gentle perceptual tempo prior peaking near 120 BPM
                double bpmCand = 60.0 * envRate / (double)lag;
                double logDist = log2(bpmCand / 120.0);
                float prior = (float)exp(-0.5 * (logDist * logDist) / (0.65 * 0.65));
                float score = corr * prior;
                if (score > bestScore) {
                    bestScore = score;
                    bestLag = lag;
                }
            }

            if (bestLag > 0 && bestScore > 1e-7f) {
                double bpm = 60.0 * envRate / (double)bestLag;
                while (bpm < 65.0) bpm *= 2.0;
                while (bpm > 195.0) bpm *= 0.5;
                res.bpm = (float)round(bpm * 10.0) / 10.0f;
            }
        }
        free(energy);
        free(onset);
    }

    // 2. Musical Key Detection (12-bin Chroma via vDSP FFT) + 3. Acoustic Fingerprint (64-bit spectral hash)
    const vDSP_Length log2N = 12; // 4096-point FFT
    const NSUInteger fftN = 1u << log2N;
    const NSUInteger halfN = fftN / 2;

    if (monoCount >= fftN) {
        FFTSetup setup = vDSP_create_fftsetup(log2N, kFFTRadix2);
        float *hann = calloc(fftN, sizeof(float));
        float *windowed = calloc(fftN, sizeof(float));
        float *realp = calloc(halfN, sizeof(float));
        float *imagp = calloc(halfN, sizeof(float));
        float *mags = calloc(halfN, sizeof(float));
        vDSP_hann_window(hann, fftN, vDSP_HANN_NORM);

        DSPSplitComplex split = { realp, imagp };
        float chroma[12] = {0};

        // For 64-bit fingerprint: 17 time slices x 5 frequency bands
        const int kSlices = 17;
        const int kBands = 5;
        float bandEdges[6] = { 60.0f, 250.0f, 600.0f, 1500.0f, 4000.0f, 10000.0f };
        float sliceBands[17][5];
        memset(sliceBands, 0, sizeof(sliceBands));
        int sliceCounts[17];
        memset(sliceCounts, 0, sizeof(sliceCounts));

        NSUInteger step = MAX(fftN / 2, (monoCount - fftN) / 64);
        if (step < fftN / 2) step = fftN / 2;

        for (NSUInteger pos = 0; pos + fftN <= monoCount; pos += step) {
            vDSP_vmul(mono + pos, 1, hann, 1, windowed, 1, fftN);
            vDSP_ctoz((const DSPComplex *)windowed, 2, &split, 1, halfN);
            vDSP_fft_zrip(setup, &split, 1, log2N, kFFTDirection_Forward);
            vDSP_zvmags(&split, 1, mags, 1, halfN);

            int sliceIdx = (int)((double)pos / (double)MAX(1, monoCount - fftN) * (kSlices - 1));
            if (sliceIdx < 0) sliceIdx = 0;
            if (sliceIdx >= kSlices) sliceIdx = kSlices - 1;
            sliceCounts[sliceIdx]++;

            for (NSUInteger bin = 1; bin < halfN; bin++) {
                float freq = (float)bin * (float)effSR / (float)fftN;
                float mag = sqrtf(mags[bin]);
                if (freq >= 65.0f && freq <= 2000.0f) {
                    float midi = 69.0f + 12.0f * log2f(freq / 440.0f);
                    int pc = ((int)llroundf(midi)) % 12;
                    if (pc < 0) pc += 12;
                    chroma[pc] += mag;
                }
                for (int b = 0; b < kBands; b++) {
                    if (freq >= bandEdges[b] && freq < bandEdges[b + 1]) {
                        sliceBands[sliceIdx][b] += mags[bin];
                        break;
                    }
                }
            }
        }

        // Best key from Krumhansl-Schmuckler correlation
        float chromaSum = 0.0f;
        for (int i = 0; i < 12; i++) chromaSum += chroma[i];
        if (chromaSum > 1e-4f) {
            float bestCorr = -2.0f;
            int bestKey = 0;
            BOOL bestMinor = NO;
            for (int shift = 0; shift < 12; shift++) {
                float cmaj = PearsonCorr12(chroma, kMajorProfile, shift);
                if (cmaj > bestCorr) { bestCorr = cmaj; bestKey = shift; bestMinor = NO; }
                float cmin = PearsonCorr12(chroma, kMinorProfile, shift);
                if (cmin > bestCorr) { bestCorr = cmin; bestKey = shift; bestMinor = YES; }
            }
            res.musicalKey = [NSString stringWithFormat:@"%@ %@", kPitchNames[bestKey], bestMinor ? @"minor" : @"major"];
        } else {
            res.musicalKey = @"";
        }

        // Build 64-bit perceptual fingerprint from 16 time-deltas x 4 band-deltas
        for (int s = 0; s < kSlices; s++) {
            float denom = (float)MAX(1, sliceCounts[s]);
            for (int b = 0; b < kBands; b++) {
                sliceBands[s][b] = log1pf(sliceBands[s][b] / denom);
            }
        }
        uint64_t fp = 0;
        int bit = 0;
        for (int s = 1; s < kSlices && bit < 64; s++) {
            for (int b = 0; b < 4 && bit < 64; b++) {
                float dCurr = sliceBands[s][b] - sliceBands[s][b + 1];
                float dPrev = sliceBands[s - 1][b] - sliceBands[s - 1][b + 1];
                if (dCurr - dPrev > 0.0f) fp |= (1ULL << bit);
                bit++;
            }
        }
        res.fingerprint = [NSString stringWithFormat:@"%016llx", fp];

        vDSP_destroy_fftsetup(setup);
        free(hann);
        free(windowed);
        free(realp);
        free(imagp);
        free(mags);
    } else {
        res.musicalKey = @"";
        res.fingerprint = @"0000000000000000";
    }

    free(mono);
    return res;
}

+ (NSInteger)hammingDistanceBetweenFingerprint:(NSString *)fpA andFingerprint:(NSString *)fpB {
    if (fpA.length < 16 || fpB.length < 16) return 64;
    unsigned long long a = 0, b = 0;
    [[NSScanner scannerWithString:fpA] scanHexLongLong:&a];
    [[NSScanner scannerWithString:fpB] scanHexLongLong:&b];
    return __builtin_popcountll(a ^ b);
}

@end
