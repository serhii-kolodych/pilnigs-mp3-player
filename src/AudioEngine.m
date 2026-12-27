#import "AudioEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <math.h>

NSNotificationName const AudioEngineOutputDeviceDidChangeNotification = @"AudioEngineOutputDeviceDidChange";

// EQ bands: 0..9 = 10-band parametric EQ, 10 = Bass Boost low-shelf, 11 = High-Pass, 12 = Low-Pass
static const NSUInteger kTotalEQBands = 13;
static const NSUInteger kBandBassBoost = 10;
static const NSUInteger kBandHighPass  = 11;
static const NSUInteger kBandLowPass   = 12;

static void ConfigureEQNode(AVAudioUnitEQ *eq) {
    NSArray<AVAudioUnitEQFilterParameters *> *bands = eq.bands;
    for (NSUInteger i = 0; i < kEQBandCount && i < bands.count; i++) {
        AVAudioUnitEQFilterParameters *b = bands[i];
        b.filterType = AVAudioUnitEQFilterTypeParametric;
        b.frequency = kEQBandFrequencies[i];
        b.bandwidth = 1.0f;
        b.gain = 0.0f;
        b.bypass = NO;
    }
    if (bands.count > kBandBassBoost) {
        AVAudioUnitEQFilterParameters *bass = bands[kBandBassBoost];
        bass.filterType = AVAudioUnitEQFilterTypeLowShelf;
        bass.frequency = 85.0f;
        bass.gain = 0.0f;
        bass.bypass = YES;
    }
    if (bands.count > kBandHighPass) {
        AVAudioUnitEQFilterParameters *hp = bands[kBandHighPass];
        hp.filterType = AVAudioUnitEQFilterTypeHighPass;
        hp.frequency = 20.0f;
        hp.bypass = YES;
    }
    if (bands.count > kBandLowPass) {
        AVAudioUnitEQFilterParameters *lp = bands[kBandLowPass];
        lp.filterType = AVAudioUnitEQFilterTypeLowPass;
        lp.frequency = 20000.0f;
        lp.bypass = YES;
    }
}

static AVAudioUnitEffect *CreateDynamicsNode(void) {
    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Effect,
        .componentSubType = kAudioUnitSubType_DynamicsProcessor,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
        .componentFlags = 0,
        .componentFlagsMask = 0
    };
    return [[AVAudioUnitEffect alloc] initWithAudioComponentDescription:desc];
}

static float ComputeNormGainDB(AudioEffectSettings *settings, NSNumber *loudnessDB) {
    if (!settings || !settings.normalizeEnabled || !loudnessDB) return 0.0f;
    return [AudioEngine normalizationGainDBForRMS:loudnessDB.floatValue peakDB:NAN targetDB:settings.normalizeTargetDB];
}

static void ApplyEffectsToNodes(AudioEffectSettings *settings,
                                NSNumber *loudnessDB,
                                AVAudioPlayerNode *playerNode,
                                AVAudioUnitTimePitch *timePitch,
                                AVAudioUnitEQ *eq,
                                AVAudioUnitReverb *reverb,
                                AVAudioUnitEffect *dynamics,
                                float *outNormGainDB) {
    AudioEffectSettings *s = settings ?: [AudioEffectSettings flatSettings];

    playerNode.pan = s.monoMode ? 0.0f : s.balance;

    timePitch.rate = s.playbackRate;
    timePitch.pitch = s.pitchCents;
    BOOL timePitchActive = (fabsf(s.playbackRate - 1.0f) > 0.005f || fabsf(s.pitchCents) > 1.0f);
    timePitch.bypass = !timePitchActive;

    NSArray<AVAudioUnitEQFilterParameters *> *bands = eq.bands;
    for (NSUInteger i = 0; i < kEQBandCount && i < bands.count; i++) {
        float g = (s.eqEnabled && i < s.eqBands.count) ? s.eqBands[i].floatValue : 0.0f;
        bands[i].gain = g;
        bands[i].bypass = (!s.eqEnabled || fabsf(g) < 0.01f);
    }
    if (bands.count > kBandBassBoost) {
        float bass = s.bassBoost;
        bands[kBandBassBoost].gain = bass;
        bands[kBandBassBoost].bypass = (fabsf(bass) < 0.01f);
    }
    if (bands.count > kBandHighPass) {
        BOOL hpOn = (s.highPassFreq >= 20.0f);
        bands[kBandHighPass].frequency = hpOn ? s.highPassFreq : 20.0f;
        bands[kBandHighPass].bypass = !hpOn;
    }
    if (bands.count > kBandLowPass) {
        BOOL lpOn = (s.lowPassFreq >= 1000.0f && s.lowPassFreq < 19950.0f);
        bands[kBandLowPass].frequency = lpOn ? s.lowPassFreq : 20000.0f;
        bands[kBandLowPass].bypass = !lpOn;
    }

    float normDB = ComputeNormGainDB(s, loudnessDB);
    eq.globalGain = normDB;
    if (outNormGainDB) *outNormGainDB = normDB;

    if (reverb) {
        BOOL revOn = (s.reverbMix > 0.5f);
        if (revOn) {
            [reverb loadFactoryPreset:(AVAudioUnitReverbPreset)s.reverbPreset];
        }
        reverb.wetDryMix = revOn ? s.reverbMix : 0.0f;
        reverb.bypass = !revOn;
    }

    if (dynamics) {
        BOOL dynOn = (s.compressorEnabled || s.limiterEnabled);
        dynamics.bypass = !dynOn;
        if (dynOn && dynamics.audioUnit) {
            float thresh = s.compressorEnabled ? s.compressorThresholdDB : -1.0f;
            float headRoom = s.limiterEnabled ? 1.0f : 5.0f;
            float attack = s.limiterEnabled ? 0.001f : 0.005f;
            float release = s.limiterEnabled ? 0.05f : 0.12f;
            AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_Threshold, kAudioUnitScope_Global, 0, thresh, 0);
            AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_HeadRoom, kAudioUnitScope_Global, 0, headRoom, 0);
            AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_AttackTime, kAudioUnitScope_Global, 0, attack, 0);
            AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_ReleaseTime, kAudioUnitScope_Global, 0, release, 0);
        }
    }
}

@interface AudioEngine ()
@property (strong) AVAudioEngine *engine;
@property (strong) AVAudioPlayerNode *playerNode;
@property (strong) AVAudioUnitTimePitch *timePitchNode;
@property (strong) AVAudioUnitEQ *eqNode;
@property (strong) AVAudioUnitReverb *reverbNode;
@property (strong) AVAudioUnitEffect *dynamicsNode;
@property (strong) AVAudioMixerNode *inputMixerNode, *monoMixerNode;
@property (strong) AVAudioFile *audioFile;
@property (strong) AVAudioFormat *connectedFormat;
@property BOOL connectedMono;

@property BOOL isPlaying;
@property BOOL needsSchedule;
@property NSTimeInterval pausedTime;
@property AVAudioFramePosition segmentStartFrame;
@property NSUInteger scheduleToken;
@property (nonatomic, readwrite) float appliedNormalizationGainDB;
@end

@implementation AudioEngine

+ (void)initialize {
    if (self == [AudioEngine class]) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            AudioObjectPropertyAddress addr = {
                kAudioHardwarePropertyDefaultOutputDevice,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMaster
            };
            AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &addr, dispatch_get_main_queue(),
                                                ^(UInt32 inNumberAddresses, const AudioObjectPropertyAddress *inAddresses) {
                [[NSNotificationCenter defaultCenter] postNotificationName:AudioEngineOutputDeviceDidChangeNotification object:nil];
            });
        });
    }
}

+ (BOOL)currentOutputDeviceUID:(NSString **)outUID name:(NSString **)outName {
    AudioDeviceID deviceID = kAudioObjectUnknown;
    UInt32 size = sizeof(deviceID);
    AudioObjectPropertyAddress addr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMaster
    };
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL, &size, &deviceID) != noErr ||
        deviceID == kAudioObjectUnknown) {
        return NO;
    }

    CFStringRef uid = NULL;
    size = sizeof(uid);
    addr.mSelector = kAudioDevicePropertyDeviceUID;
    if (AudioObjectGetPropertyData(deviceID, &addr, 0, NULL, &size, &uid) == noErr && uid) {
        if (outUID) *outUID = CFBridgingRelease(uid);
        else CFRelease(uid);
    } else if (outUID) {
        *outUID = [NSString stringWithFormat:@"device-%u", (unsigned)deviceID];
    }

    CFStringRef name = NULL;
    size = sizeof(name);
    addr.mSelector = kAudioObjectPropertyName;
    if (AudioObjectGetPropertyData(deviceID, &addr, 0, NULL, &size, &name) == noErr && name) {
        if (outName) *outName = CFBridgingRelease(name);
        else CFRelease(name);
    } else if (outName) {
        *outName = @"Default Output";
    }
    return YES;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _volume = 0.8f;
    _fadeGain = 1.0f;
    _effects = [AudioEffectSettings flatSettings];

    _engine = [[AVAudioEngine alloc] init];
    _playerNode = [[AVAudioPlayerNode alloc] init];
    _timePitchNode = [[AVAudioUnitTimePitch alloc] init];
    _eqNode = [[AVAudioUnitEQ alloc] initWithNumberOfBands:kTotalEQBands];
    ConfigureEQNode(_eqNode);
    _reverbNode = [[AVAudioUnitReverb alloc] init];
    _reverbNode.wetDryMix = 0.0f;
    _reverbNode.bypass = YES;
    _dynamicsNode = CreateDynamicsNode();
    _dynamicsNode.bypass = YES;
    _inputMixerNode = [AVAudioMixerNode new];
    [_engine attachNode:_inputMixerNode];
    _monoMixerNode = [[AVAudioMixerNode alloc] init];

    [_engine attachNode:_playerNode];
    [_engine attachNode:_timePitchNode];
    [_engine attachNode:_eqNode];
    [_engine attachNode:_reverbNode];
    [_engine attachNode:_dynamicsNode];
    [_engine attachNode:_monoMixerNode];

    [self applyCurrentEffects];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleConfigChange:)
                                                 name:AVAudioEngineConfigurationChangeNotification
                                               object:_engine];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self unload];
}

- (void)handleConfigChange:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.audioFile) return;
        BOOL wasPlaying = self.isPlaying;
        NSTimeInterval pos = self.currentTime;
        [self connectGraphForFormat:self.audioFile.processingFormat];
        self.pausedTime = pos;
        self.needsSchedule = YES;
        if (wasPlaying) {
            self.isPlaying = NO;
            [self play];
        }
    });
}

- (void)connectGraphForFormat:(AVAudioFormat *)format {
    if (!format) return;
    [self.engine stop];
    [self.engine disconnectNodeOutput:self.playerNode];
    [self.engine disconnectNodeOutput:self.inputMixerNode];
    [self.engine disconnectNodeOutput:self.timePitchNode];
    [self.engine disconnectNodeOutput:self.eqNode];
    [self.engine disconnectNodeOutput:self.reverbNode];
    [self.engine disconnectNodeOutput:self.dynamicsNode];
    [self.engine disconnectNodeOutput:self.monoMixerNode];

    BOOL mono = self.effects.monoMode && format.channelCount > 1;
    AVAudioFormat *monoFormat = mono ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:format.sampleRate channels:1] : format;

    // Reverb and dynamics can reject a mono input bus. Convert only inside the
    // effects chain, retaining the file format for scheduling and output.
    AVAudioFormat *source = format;
    [self.engine connect:self.playerNode to:self.inputMixerNode format:source];
    format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:source.sampleRate channels:2];
    [self.engine connect:self.inputMixerNode to:self.timePitchNode format:format];
    [self.engine connect:self.timePitchNode to:self.eqNode format:format];
    [self.engine connect:self.eqNode to:self.reverbNode format:format];
    [self.engine connect:self.reverbNode to:self.dynamicsNode format:format];
    [self.engine connect:self.dynamicsNode to:self.monoMixerNode format:format];
    [self.engine connect:self.monoMixerNode to:self.engine.mainMixerNode format:monoFormat];
    self.engine.mainMixerNode.outputVolume = self.volume * self.fadeGain;
    self.connectedFormat = source;
    self.connectedMono = mono;
    [self applyCurrentEffects];
    [self.engine prepare];
}

- (void)applyCurrentEffects {
    float normDB = 0.0f;
    ApplyEffectsToNodes(self.effects, self.trackLoudnessDB, self.playerNode,
                        self.timePitchNode, self.eqNode, self.reverbNode, self.dynamicsNode, &normDB);
    self.appliedNormalizationGainDB = normDB;
}

- (void)setEffects:(AudioEffectSettings *)effects {
    BOOL oldMono = _effects.monoMode;
    _effects = effects ? [effects copy] : [AudioEffectSettings flatSettings];
    if (self.audioFile && (oldMono != _effects.monoMode)) {
        BOOL wasPlaying = self.isPlaying;
        NSTimeInterval pos = self.currentTime;
        [self connectGraphForFormat:self.audioFile.processingFormat];
        self.pausedTime = pos;
        self.needsSchedule = YES;
        if (wasPlaying) {
            self.isPlaying = NO;
            [self play];
        }
        return;
    }
    [self applyCurrentEffects];
}

- (void)setTrackLoudnessDB:(NSNumber *)trackLoudnessDB {
    _trackLoudnessDB = trackLoudnessDB;
    [self applyCurrentEffects];
}

- (void)setFadeGain:(float)fadeGain {
    _fadeGain = MAX(0.0f, MIN(1.0f, fadeGain));
    self.engine.mainMixerNode.outputVolume = self.volume * _fadeGain;
}

- (BOOL)load:(NSURL *)url error:(NSError **)error {
    [self unload];
    if (!url) return NO;

    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:error];
    if (!file || file.length <= 0 || file.processingFormat.sampleRate <= 0) {
        if (error && !*error) {
            *error = [NSError errorWithDomain:@"EasyPlayerAudio" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Could not decode audio file."}];
        }
        return NO;
    }

    self.audioFile = file;
    self.pausedTime = 0;
    self.segmentStartFrame = 0;
    self.isPlaying = NO;
    self.needsSchedule = YES;
    self.fadeGain = 1.0f;

    BOOL sameFormat = self.connectedFormat &&
        self.connectedFormat.sampleRate == file.processingFormat.sampleRate &&
        self.connectedFormat.channelCount == file.processingFormat.channelCount &&
        self.connectedMono == (self.effects.monoMode && file.processingFormat.channelCount > 1);
    if (!sameFormat) {
        [self connectGraphForFormat:file.processingFormat];
    } else {
        self.engine.mainMixerNode.outputVolume = self.volume * self.fadeGain;
        [self applyCurrentEffects];
    }
    return YES;
}

- (void)unload {
    self.scheduleToken++;
    [self.playerNode stop];
    if (self.engine.isRunning) [self.engine pause];
    self.audioFile = nil;
    self.isPlaying = NO;
    self.needsSchedule = NO;
    self.pausedTime = 0;
    self.segmentStartFrame = 0;
}

- (BOOL)loaded { return self.audioFile != nil; }
- (BOOL)playing { return self.isPlaying; }

- (NSTimeInterval)duration {
    if (!self.audioFile) return 0;
    double sr = self.audioFile.processingFormat.sampleRate;
    return sr > 0 ? (double)self.audioFile.length / sr : 0;
}

- (NSTimeInterval)currentTime {
    if (!self.audioFile) return 0;
    if (!self.isPlaying || self.needsSchedule) return self.pausedTime;
    AVAudioTime *nodeTime = self.playerNode.lastRenderTime;
    if (!nodeTime || !nodeTime.isSampleTimeValid) return self.pausedTime;
    AVAudioTime *playerTime = [self.playerNode playerTimeForNodeTime:nodeTime];
    if (!playerTime) return self.pausedTime;
    double sr = self.audioFile.processingFormat.sampleRate;
    if (sr <= 0) return self.pausedTime;
    double t = (double)(self.segmentStartFrame + playerTime.sampleTime) / sr;
    return MAX(0.0, MIN(self.duration, t));
}

- (void)setCurrentTime:(NSTimeInterval)t {
    if (!self.audioFile) return;
    double clamped = MAX(0.0, MIN(self.duration, t));
    self.pausedTime = clamped;
    BOOL wasPlaying = self.isPlaying;
    self.scheduleToken++;
    [self.playerNode stop];
    self.needsSchedule = YES;
    if (wasPlaying) {
        self.isPlaying = NO;
        [self play];
    }
}

- (void)setVolume:(float)v {
    _volume = MAX(0.0f, MIN(1.0f, v));
    self.engine.mainMixerNode.outputVolume = _volume * self.fadeGain;
}

- (void)scheduleFromTime:(NSTimeInterval)seconds {
    if (!self.audioFile) return;
    double sr = self.audioFile.processingFormat.sampleRate;
    AVAudioFramePosition startFrame = (AVAudioFramePosition)llround(MAX(0.0, seconds) * sr);
    if (startFrame >= self.audioFile.length) {
        startFrame = MAX(0, self.audioFile.length - 1);
    }
    AVAudioFrameCount remaining = (AVAudioFrameCount)MIN((AVAudioFramePosition)UINT32_MAX,
                                                         self.audioFile.length - startFrame);
    self.segmentStartFrame = startFrame;
    NSUInteger token = ++self.scheduleToken;
    __weak typeof(self) weakSelf = self;
    [self.playerNode scheduleSegment:self.audioFile
                       startingFrame:startFrame
                          frameCount:remaining
                              atTime:nil
                   completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            AudioEngine *strongSelf = weakSelf;
            if (!strongSelf || strongSelf.scheduleToken != token) return;
            if (!strongSelf.isPlaying) return;
            strongSelf.isPlaying = NO;
            strongSelf.pausedTime = strongSelf.duration;
            strongSelf.needsSchedule = YES;
            [strongSelf.delegate audioEngineDidFinish:strongSelf ok:YES];
        });
    }];
    self.needsSchedule = NO;
}

- (void)play {
    if (!self.audioFile || self.isPlaying) return;
    if (!self.engine.isRunning) {
        NSError *err = nil;
        if (![self.engine startAndReturnError:&err]) {
            [self connectGraphForFormat:self.audioFile.processingFormat];
            if (![self.engine startAndReturnError:&err]) {
                [self.delegate audioEngineDidFinish:self ok:NO];
                return;
            }
        }
    }
    if (self.needsSchedule) {
        NSTimeInterval startAt = self.pausedTime;
        if (startAt >= self.duration - 0.05) startAt = 0;
        [self scheduleFromTime:startAt];
    }
    [self.playerNode play];
    self.isPlaying = YES;
}

- (void)pause {
    if (!self.audioFile) return;
    if (self.isPlaying) {
        self.pausedTime = self.currentTime;
        [self.playerNode pause];
        self.isPlaying = NO;
    }
}

- (void)rewind {
    if (!self.audioFile) return;
    self.scheduleToken++;
    [self.playerNode stop];
    self.isPlaying = NO;
    self.pausedTime = 0;
    self.segmentStartFrame = 0;
    self.needsSchedule = YES;
}

- (void)checkABRepeat {
    if (!self.abRepeatEnabled || !self.isPlaying || !self.audioFile) return;
    if (self.abPointB > self.abPointA + 0.1) {
        NSTimeInterval now = self.currentTime;
        if (now >= self.abPointB) {
            self.currentTime = self.abPointA;
        }
    }
}

// ---------------------------------------------------------------- Loudness measurement

+ (BOOL)measureLoudnessForURL:(NSURL *)url outRMSDB:(float *)outRMSDB outPeakDB:(float *)outPeakDB {
    if (!url) return NO;
    NSError *err = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:&err];
    if (!file || file.length <= 0) return NO;

    AVAudioFormat *format = file.processingFormat;
    const AVAudioFrameCount chunkFrames = 16384;
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:chunkFrames];
    if (!buffer) return NO;

    double sumSq = 0.0;
    double sampleCount = 0.0;
    float peak = 0.0f;

    AVAudioFramePosition totalFrames = file.length;
    AVAudioFramePosition step = (totalFrames > 2646000) ? (totalFrames / 12) : 0;

    if (step == 0) {
        while (file.framePosition < totalFrames) {
            NSError *readErr = nil;
            if (![file readIntoBuffer:buffer error:&readErr] || buffer.frameLength == 0) break;
            AVAudioFrameCount frames = buffer.frameLength;
            AVAudioChannelCount chCount = format.channelCount;
            for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
                float *samples = buffer.floatChannelData[ch];
                if (!samples) continue;
                for (AVAudioFrameCount i = 0; i < frames; i++) {
                    float s = samples[i];
                    float a = fabsf(s);
                    if (a > peak) peak = a;
                    sumSq += (double)s * (double)s;
                }
                sampleCount += frames;
            }
        }
    } else {
        for (AVAudioFramePosition pos = 0; pos < totalFrames; pos += step) {
            file.framePosition = pos;
            NSError *readErr = nil;
            if (![file readIntoBuffer:buffer frameCount:chunkFrames error:&readErr] || buffer.frameLength == 0) continue;
            AVAudioFrameCount frames = buffer.frameLength;
            AVAudioChannelCount chCount = format.channelCount;
            for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
                float *samples = buffer.floatChannelData[ch];
                if (!samples) continue;
                for (AVAudioFrameCount i = 0; i < frames; i++) {
                    float s = samples[i];
                    float a = fabsf(s);
                    if (a > peak) peak = a;
                    sumSq += (double)s * (double)s;
                }
                sampleCount += frames;
            }
        }
    }

    if (sampleCount <= 0.0) return NO;
    double rms = sqrt(sumSq / sampleCount);
    float rmsDB = (rms > 1e-6) ? (float)(20.0 * log10(rms)) : -96.0f;
    float peakDB = (peak > 1e-6f) ? (float)(20.0 * log10f(peak)) : -96.0f;

    if (outRMSDB) *outRMSDB = rmsDB;
    if (outPeakDB) *outPeakDB = peakDB;
    return YES;
}

+ (float)normalizationGainDBForRMS:(float)rmsDB peakDB:(float)peakDB targetDB:(float)targetDB {
    if (!isfinite(rmsDB) || rmsDB <= -80.0f) return 0.0f;
    float gain = targetDB - rmsDB;
    gain = MAX(-15.0f, MIN(12.0f, gain));
    if (isfinite(peakDB) && peakDB > -80.0f) {
        float maxSafe = -1.0f - peakDB;
        if (gain > maxSafe) gain = maxSafe;
    }
    return gain;
}

// ---------------------------------------------------------------- Offline export

+ (BOOL)exportURL:(NSURL *)sourceURL
            toURL:(NSURL *)destURL
          settings:(AudioEffectSettings *)settings
       loudnessDB:(NSNumber *)loudnessDB
            error:(NSError **)error {
    if (!sourceURL || !destURL) return NO;
    if ([sourceURL.URLByStandardizingPath.path isEqualToString:destURL.URLByStandardizingPath.path]) {
        if (error) {
            *error = [NSError errorWithDomain:@"EasyPlayerExport" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Export must write to a new file so the original audio stays untouched."}];
        }
        return NO;
    }

    AVAudioFile *sourceFile = [[AVAudioFile alloc] initForReading:sourceURL error:error];
    if (!sourceFile || sourceFile.length <= 0) return NO;

    AudioEffectSettings *s = settings ? [settings copy] : [AudioEffectSettings flatSettings];
    NSNumber *loud = loudnessDB;
    if (s.normalizeEnabled && !loud) {
        float rms = 0;
        if ([self measureLoudnessForURL:sourceURL outRMSDB:&rms outPeakDB:nil]) loud = @(rms);
    }

    AVAudioFormat *format = sourceFile.processingFormat;
    BOOL mono = s.monoMode && format.channelCount > 1;
    AVAudioFormat *outFormat = mono ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:format.sampleRate channels:1] : format;

    AVAudioEngine *offline = [[AVAudioEngine alloc] init];
    AVAudioPlayerNode *player = [[AVAudioPlayerNode alloc] init];
    AVAudioUnitTimePitch *timePitch = [[AVAudioUnitTimePitch alloc] init];
    AVAudioUnitEQ *eq = [[AVAudioUnitEQ alloc] initWithNumberOfBands:kTotalEQBands];
    ConfigureEQNode(eq);
    AVAudioUnitReverb *reverb = [[AVAudioUnitReverb alloc] init];
    AVAudioUnitEffect *dynamics = CreateDynamicsNode();
    AVAudioMixerNode *monoMixer = [[AVAudioMixerNode alloc] init];

    [offline attachNode:player];
    [offline attachNode:timePitch];
    [offline attachNode:eq];
    [offline attachNode:reverb];
    [offline attachNode:dynamics];
    [offline attachNode:monoMixer];

    AVAudioMixerNode *inputMixer = [AVAudioMixerNode new];
    [offline attachNode:inputMixer];
    [offline connect:player to:inputMixer format:format];
    format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:format.sampleRate channels:2];
    [offline connect:inputMixer to:timePitch format:format];
    [offline connect:timePitch to:eq format:format];
    [offline connect:eq to:reverb format:format];
    [offline connect:reverb to:dynamics format:format];
    [offline connect:dynamics to:monoMixer format:format];
    [offline connect:monoMixer to:offline.mainMixerNode format:outFormat];

    ApplyEffectsToNodes(s, loud, player, timePitch, eq, reverb, dynamics, nil);

    const AVAudioFrameCount maxFrames = 4096;
    if (![offline enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline
                                     format:outFormat
                          maximumFrameCount:maxFrames
                                      error:error]) {
        return NO;
    }

    if (![offline startAndReturnError:error]) return NO;

    [player scheduleFile:sourceFile atTime:nil completionHandler:nil];
    [player play];

    [[NSFileManager defaultManager] removeItemAtURL:destURL error:nil];

    NSString *ext = destURL.pathExtension.lowercaseString;
    NSDictionary *outSettings;
    if ([ext isEqualToString:@"m4a"]) {
        outSettings = @{
            AVFormatIDKey: @(kAudioFormatMPEG4AAC),
            AVSampleRateKey: @(outFormat.sampleRate),
            AVNumberOfChannelsKey: @(outFormat.channelCount),
            AVEncoderBitRateKey: @(256000),
        };
    } else if ([ext isEqualToString:@"aif"] || [ext isEqualToString:@"aiff"]) {
        outSettings = @{
            AVFormatIDKey: @(kAudioFormatLinearPCM),
            AVSampleRateKey: @(outFormat.sampleRate),
            AVNumberOfChannelsKey: @(outFormat.channelCount),
            AVLinearPCMBitDepthKey: @16,
            AVLinearPCMIsFloatKey: @NO,
            AVLinearPCMIsBigEndianKey: @YES,
            AVLinearPCMIsNonInterleaved: @NO,
        };
    } else if ([ext isEqualToString:@"caf"]) {
        outSettings = @{
            AVFormatIDKey: @(kAudioFormatLinearPCM),
            AVSampleRateKey: @(outFormat.sampleRate),
            AVNumberOfChannelsKey: @(outFormat.channelCount),
            AVLinearPCMBitDepthKey: @16,
            AVLinearPCMIsFloatKey: @NO,
            AVLinearPCMIsBigEndianKey: @NO,
            AVLinearPCMIsNonInterleaved: @NO,
        };
    } else {
        outSettings = @{
            AVFormatIDKey: @(kAudioFormatLinearPCM),
            AVSampleRateKey: @(outFormat.sampleRate),
            AVNumberOfChannelsKey: @(outFormat.channelCount),
            AVLinearPCMBitDepthKey: @16,
            AVLinearPCMIsFloatKey: @NO,
            AVLinearPCMIsBigEndianKey: @NO,
            AVLinearPCMIsNonInterleaved: @NO,
        };
    }

    AVAudioFile *outFile = [[AVAudioFile alloc] initForWriting:destURL settings:outSettings error:error];
    if (!outFile) {
        [offline stop];
        return NO;
    }

    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:offline.manualRenderingFormat
                                                             frameCapacity:offline.manualRenderingMaximumFrameCount];
    double rate = MAX(0.5, MIN(2.0, (double)s.playbackRate));
    AVAudioFramePosition expectedFrames = (AVAudioFramePosition)ceil((double)sourceFile.length / rate);
    AVAudioFramePosition rendered = 0;

    while (rendered < expectedFrames) {
        AVAudioFrameCount framesToRender = (AVAudioFrameCount)MIN((AVAudioFramePosition)buffer.frameCapacity,
                                                                  expectedFrames - rendered);
        NSError *renderErr = nil;
        AVAudioEngineManualRenderingStatus status = [offline renderOffline:framesToRender
                                                                  toBuffer:buffer
                                                                     error:&renderErr];
        if (status == AVAudioEngineManualRenderingStatusSuccess) {
            if (buffer.frameLength > 0) {
                if (![outFile writeFromBuffer:buffer error:error]) {
                    [offline stop];
                    return NO;
                }
                rendered += buffer.frameLength;
            }
        } else if (status == AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode) {
            break;
        } else if (status == AVAudioEngineManualRenderingStatusCannotDoInCurrentContext) {
            continue;
        } else {
            if (error) *error = renderErr;
            [offline stop];
            return NO;
        }
    }

    [player stop];
    [offline stop];
    return YES;
}

@end
