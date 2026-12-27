#import "AudioEffects.h"

const NSUInteger kEQBandCount = 10;
const float kEQBandFrequencies[10] = {
    32.0f, 64.0f, 125.0f, 250.0f, 500.0f,
    1000.0f, 2000.0f, 4000.0f, 8000.0f, 16000.0f
};

NSArray<NSString *> *EQBandLabels(void) {
    return @[@"32", @"64", @"125", @"250", @"500", @"1k", @"2k", @"4k", @"8k", @"16k"];
}

NSArray<NSString *> *ReverbPresetNames(void) {
    return @[
        @"Small Room", @"Medium Room", @"Large Room", @"Medium Hall",
        @"Large Hall", @"Plate", @"Medium Chamber", @"Large Chamber",
        @"Cathedral", @"Large Room 2", @"Medium Hall 2", @"Medium Hall 3", @"Large Hall 2"
    ];
}

static NSArray<NSNumber *> *FlatBands(void) {
    return @[@0, @0, @0, @0, @0, @0, @0, @0, @0, @0];
}

static NSArray<NSNumber *> *SanitizeBands(NSArray *raw) {
    NSMutableArray<NSNumber *> *out = [NSMutableArray arrayWithCapacity:kEQBandCount];
    for (NSUInteger i = 0; i < kEQBandCount; i++) {
        float v = (i < raw.count && [raw[i] respondsToSelector:@selector(floatValue)]) ? [raw[i] floatValue] : 0.0f;
        if (!isfinite(v)) v = 0.0f;
        v = MAX(-12.0f, MIN(12.0f, v));
        [out addObject:@(v)];
    }
    return out;
}

@implementation AudioEffectSettings

+ (instancetype)flatSettings {
    return [AudioEffectSettings new];
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _eqEnabled = YES;
    _eqBands = FlatBands();
    _bassBoost = 0.0f;
    _normalizeEnabled = NO;
    _normalizeTargetDB = -16.0f;
    _playbackRate = 1.0f;
    _pitchCents = 0.0f;
    _presetName = @"Flat";
    _balance = 0.0f;
    _monoMode = NO;
    _reverbMix = 0.0f;
    _reverbPreset = 3; // Medium Hall
    _highPassFreq = 0.0f;
    _lowPassFreq = 0.0f;
    _compressorEnabled = NO;
    _compressorThresholdDB = -18.0f;
    _limiterEnabled = NO;
    _crossfadeSeconds = 0.0f;
    return self;
}

- (void)setEqBands:(NSArray<NSNumber *> *)eqBands {
    _eqBands = SanitizeBands(eqBands);
}

- (void)setBassBoost:(float)bassBoost {
    _bassBoost = isfinite(bassBoost) ? MAX(0.0f, MIN(12.0f, bassBoost)) : 0.0f;
}

- (void)setPlaybackRate:(float)playbackRate {
    _playbackRate = isfinite(playbackRate) ? MAX(0.5f, MIN(2.0f, playbackRate)) : 1.0f;
}

- (void)setPitchCents:(float)pitchCents {
    _pitchCents = isfinite(pitchCents) ? MAX(-1200.0f, MIN(1200.0f, pitchCents)) : 0.0f;
}

- (void)setBalance:(float)balance {
    _balance = isfinite(balance) ? MAX(-1.0f, MIN(1.0f, balance)) : 0.0f;
}

- (void)setReverbMix:(float)reverbMix {
    _reverbMix = isfinite(reverbMix) ? MAX(0.0f, MIN(100.0f, reverbMix)) : 0.0f;
}

- (void)setReverbPreset:(NSInteger)reverbPreset {
    _reverbPreset = MAX(0, MIN(12, reverbPreset));
}

- (void)setHighPassFreq:(float)highPassFreq {
    if (!isfinite(highPassFreq) || highPassFreq < 15.0f) _highPassFreq = 0.0f;
    else _highPassFreq = MAX(20.0f, MIN(2000.0f, highPassFreq));
}

- (void)setLowPassFreq:(float)lowPassFreq {
    if (!isfinite(lowPassFreq) || lowPassFreq < 500.0f || lowPassFreq >= 19950.0f) _lowPassFreq = 0.0f;
    else _lowPassFreq = MAX(1000.0f, MIN(20000.0f, lowPassFreq));
}

- (void)setCompressorThresholdDB:(float)compressorThresholdDB {
    _compressorThresholdDB = isfinite(compressorThresholdDB) ? MAX(-30.0f, MIN(0.0f, compressorThresholdDB)) : -18.0f;
}

- (void)setCrossfadeSeconds:(float)crossfadeSeconds {
    _crossfadeSeconds = isfinite(crossfadeSeconds) ? MAX(0.0f, MIN(12.0f, crossfadeSeconds)) : 0.0f;
}

- (id)copyWithZone:(NSZone *)zone {
    AudioEffectSettings *c = [[AudioEffectSettings allocWithZone:zone] init];
    c.eqEnabled = self.eqEnabled;
    c.eqBands = [self.eqBands copy];
    c.bassBoost = self.bassBoost;
    c.normalizeEnabled = self.normalizeEnabled;
    c.normalizeTargetDB = self.normalizeTargetDB;
    c.playbackRate = self.playbackRate;
    c.pitchCents = self.pitchCents;
    c.presetName = [self.presetName copy];
    c.balance = self.balance;
    c.monoMode = self.monoMode;
    c.reverbMix = self.reverbMix;
    c.reverbPreset = self.reverbPreset;
    c.highPassFreq = self.highPassFreq;
    c.lowPassFreq = self.lowPassFreq;
    c.compressorEnabled = self.compressorEnabled;
    c.compressorThresholdDB = self.compressorThresholdDB;
    c.limiterEnabled = self.limiterEnabled;
    c.crossfadeSeconds = self.crossfadeSeconds;
    return c;
}

- (BOOL)isFlat {
    if (self.normalizeEnabled) return NO;
    if (fabsf(self.bassBoost) > 0.05f) return NO;
    if (fabsf(self.playbackRate - 1.0f) > 0.005f) return NO;
    if (fabsf(self.pitchCents) > 1.0f) return NO;
    if (fabsf(self.balance) > 0.02f) return NO;
    if (self.monoMode) return NO;
    if (self.reverbMix > 0.5f) return NO;
    if (self.highPassFreq >= 20.0f) return NO;
    if (self.lowPassFreq >= 1000.0f) return NO;
    if (self.compressorEnabled || self.limiterEnabled) return NO;
    if (self.crossfadeSeconds > 0.1f) return NO;
    if (self.eqEnabled) {
        for (NSNumber *n in self.eqBands) {
            if (fabsf(n.floatValue) > 0.05f) return NO;
        }
    }
    return YES;
}

- (NSString *)shortSummary {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (self.eqEnabled) {
        BOOL nonZero = NO;
        for (NSNumber *n in self.eqBands) if (fabsf(n.floatValue) > 0.05f) { nonZero = YES; break; }
        if (nonZero || (self.presetName.length && ![self.presetName isEqualToString:@"Flat"])) {
            [parts addObject:[NSString stringWithFormat:@"EQ: %@", self.presetName.length ? self.presetName : @"Custom"]];
        }
    } else {
        [parts addObject:@"EQ: Off"];
    }
    if (self.bassBoost > 0.05f) [parts addObject:[NSString stringWithFormat:@"Bass +%.1fdB", self.bassBoost]];
    if (self.normalizeEnabled) [parts addObject:@"Norm"];
    if (fabsf(self.playbackRate - 1.0f) > 0.005f) [parts addObject:[NSString stringWithFormat:@"%.2f×", self.playbackRate]];
    if (fabsf(self.pitchCents) > 1.0f) [parts addObject:[NSString stringWithFormat:@"Pitch %+.1fst", self.pitchCents / 100.0f]];
    if (self.monoMode) [parts addObject:@"Mono"];
    if (fabsf(self.balance) > 0.02f) [parts addObject:[NSString stringWithFormat:@"Bal %+.0f%%", self.balance * 100.0f]];
    if (self.reverbMix > 0.5f) [parts addObject:[NSString stringWithFormat:@"Rev %.0f%%", self.reverbMix]];
    if (self.highPassFreq >= 20.0f) [parts addObject:[NSString stringWithFormat:@"HP %.0fHz", self.highPassFreq]];
    if (self.lowPassFreq >= 1000.0f) [parts addObject:[NSString stringWithFormat:@"LP %.1fkHz", self.lowPassFreq / 1000.0f]];
    if (self.compressorEnabled) [parts addObject:@"Comp"];
    if (self.limiterEnabled) [parts addObject:@"Lim"];
    if (self.crossfadeSeconds > 0.1f) [parts addObject:[NSString stringWithFormat:@"XFade %.0fs", self.crossfadeSeconds]];
    if (parts.count == 0) return @"Sound: Flat";
    return [parts componentsJoinedByString:@" · "];
}

- (NSDictionary *)toDictionary {
    return @{
        @"eqEnabled": @(self.eqEnabled),
        @"eqBands": self.eqBands ?: FlatBands(),
        @"bassBoost": @(self.bassBoost),
        @"normalizeEnabled": @(self.normalizeEnabled),
        @"normalizeTargetDB": @(self.normalizeTargetDB),
        @"playbackRate": @(self.playbackRate),
        @"pitchCents": @(self.pitchCents),
        @"presetName": self.presetName ?: @"Flat",
        @"balance": @(self.balance),
        @"monoMode": @(self.monoMode),
        @"reverbMix": @(self.reverbMix),
        @"reverbPreset": @(self.reverbPreset),
        @"highPassFreq": @(self.highPassFreq),
        @"lowPassFreq": @(self.lowPassFreq),
        @"compressorEnabled": @(self.compressorEnabled),
        @"compressorThresholdDB": @(self.compressorThresholdDB),
        @"limiterEnabled": @(self.limiterEnabled),
        @"crossfadeSeconds": @(self.crossfadeSeconds),
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    AudioEffectSettings *s = [AudioEffectSettings flatSettings];
    if (![dict isKindOfClass:[NSDictionary class]]) return s;
    if (dict[@"eqEnabled"]) s.eqEnabled = [dict[@"eqEnabled"] boolValue];
    if ([dict[@"eqBands"] isKindOfClass:[NSArray class]]) s.eqBands = dict[@"eqBands"];
    if (dict[@"bassBoost"]) s.bassBoost = [dict[@"bassBoost"] floatValue];
    if (dict[@"normalizeEnabled"]) s.normalizeEnabled = [dict[@"normalizeEnabled"] boolValue];
    if (dict[@"normalizeTargetDB"]) s.normalizeTargetDB = [dict[@"normalizeTargetDB"] floatValue];
    if (dict[@"playbackRate"]) s.playbackRate = [dict[@"playbackRate"] floatValue];
    if (dict[@"pitchCents"]) s.pitchCents = [dict[@"pitchCents"] floatValue];
    if ([dict[@"presetName"] isKindOfClass:[NSString class]]) s.presetName = dict[@"presetName"];
    if (dict[@"balance"]) s.balance = [dict[@"balance"] floatValue];
    if (dict[@"monoMode"]) s.monoMode = [dict[@"monoMode"] boolValue];
    if (dict[@"reverbMix"]) s.reverbMix = [dict[@"reverbMix"] floatValue];
    if (dict[@"reverbPreset"]) s.reverbPreset = [dict[@"reverbPreset"] integerValue];
    if (dict[@"highPassFreq"]) s.highPassFreq = [dict[@"highPassFreq"] floatValue];
    if (dict[@"lowPassFreq"]) s.lowPassFreq = [dict[@"lowPassFreq"] floatValue];
    if (dict[@"compressorEnabled"]) s.compressorEnabled = [dict[@"compressorEnabled"] boolValue];
    if (dict[@"compressorThresholdDB"]) s.compressorThresholdDB = [dict[@"compressorThresholdDB"] floatValue];
    if (dict[@"limiterEnabled"]) s.limiterEnabled = [dict[@"limiterEnabled"] boolValue];
    if (dict[@"crossfadeSeconds"]) s.crossfadeSeconds = [dict[@"crossfadeSeconds"] floatValue];
    return s;
}

@end

@implementation EQPreset

+ (NSArray<EQPreset *> *)builtInPresets {
    NSArray<NSDictionary *> *specs = @[
        @{@"name": @"Flat",       @"bands": @[@0, @0, @0, @0, @0, @0, @0, @0, @0, @0],             @"bass": @0.0},
        @{@"name": @"Bass Boost", @"bands": @[@6, @5, @4, @2, @0, @0, @0, @0, @0, @0],             @"bass": @4.0},
        @{@"name": @"Rock",       @"bands": @[@4, @3, @2, @0, @-1, @0, @2, @3, @4, @4],            @"bass": @1.5},
        @{@"name": @"Electronic", @"bands": @[@5, @4, @2, @0, @-2, @1, @2, @4, @5, @4],            @"bass": @2.5},
        @{@"name": @"Hip-Hop",    @"bands": @[@6, @5, @3, @1, @-1, @-1, @1, @2, @3, @3],           @"bass": @3.5},
        @{@"name": @"Jazz",       @"bands": @[@2, @1, @1, @2, @-1, @-1, @0, @2, @3, @3],           @"bass": @0.0},
        @{@"name": @"Classical",  @"bands": @[@0, @0, @0, @0, @0, @0, @-1, @-1, @-1, @-2],         @"bass": @0.0},
        @{@"name": @"Vocals",     @"bands": @[@-2, @-1, @0, @2, @4, @4, @3, @1, @0, @-1],          @"bass": @0.0},
        @{@"name": @"Night",      @"bands": @[@-3, @-2, @0, @1, @2, @2, @1, @-1, @-2, @-3],        @"bass": @0.0},
        @{@"name": @"Headphones", @"bands": @[@3, @4, @2, @0, @-1, @1, @2, @3, @4, @3],            @"bass": @1.0},
        @{@"name": @"Car",        @"bands": @[@5, @4, @2, @0, @-1, @1, @3, @4, @3, @2],            @"bass": @2.0},
    ];
    NSMutableArray<EQPreset *> *out = [NSMutableArray arrayWithCapacity:specs.count];
    for (NSDictionary *d in specs) {
        EQPreset *p = [EQPreset new];
        p.name = d[@"name"];
        p.builtin = YES;
        p.bands = d[@"bands"];
        p.bassBoost = [d[@"bass"] floatValue];
        [out addObject:p];
    }
    return out;
}

@end

@implementation SongChange

- (NSString *)kindDisplayName {
    if ([self.kind isEqualToString:@"preset"]) return @"Preset";
    if ([self.kind isEqualToString:@"eq"]) return @"Equaliser";
    if ([self.kind isEqualToString:@"bass_boost"]) return @"Bass Boost";
    if ([self.kind isEqualToString:@"normalize"]) return @"Normalisation";
    if ([self.kind isEqualToString:@"speed"]) return @"Speed";
    if ([self.kind isEqualToString:@"pitch"]) return @"Pitch";
    if ([self.kind isEqualToString:@"balance"]) return @"Balance";
    if ([self.kind isEqualToString:@"mono"]) return @"Mono Mode";
    if ([self.kind isEqualToString:@"reverb"]) return @"Reverb";
    if ([self.kind isEqualToString:@"filters"]) return @"Filters";
    if ([self.kind isEqualToString:@"dynamics"]) return @"Dynamics";
    if ([self.kind isEqualToString:@"crossfade"]) return @"Crossfade";
    if ([self.kind isEqualToString:@"snapshot"]) return @"Saved Snapshot";
    return self.kind.capitalizedString ?: @"Effect";
}

- (NSString *)formattedTime {
    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [NSDateFormatter new];
        fmt.dateFormat = @"HH:mm";
    });
    return [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.createdAt]];
}

@end

@implementation SongVersion
@end
