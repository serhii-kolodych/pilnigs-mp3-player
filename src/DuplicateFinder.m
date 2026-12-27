#import "DuplicateFinder.h"
#import "AudioAnalyzer.h"
#import <math.h>

@implementation DuplicatePair

- (NSString *)reasonText {
    switch (self.matchType) {
        case DuplicateMatchExact:
            return @"Identical file (exact SHA-256 match)";
        case DuplicateMatchAcoustic: {
            BOOL diffFmt = ![self.songA.format isEqualToString:self.songB.format];
            BOOL diffBR  = (self.songA.bitrate != self.songB.bitrate);
            if (diffFmt) return [NSString stringWithFormat:@"Same recording (%@ vs %@)", self.songA.format, self.songB.format];
            if (diffBR)  return [NSString stringWithFormat:@"Same recording (%ld vs %ld kbps)", (long)self.songA.bitrate, (long)self.songB.bitrate];
            return @"Same recording (acoustic fingerprint match)";
        }
        case DuplicateMatchMetadataAcrossFolders:
            return @"Potential duplicate across folders";
    }
    return @"Duplicate";
}

@end

@implementation DuplicateFinder

static NSString *NormKey(NSString *s) {
    if (!s.length) return @"";
    NSString *low = s.lowercaseString;
    NSCharacterSet *alnum = NSCharacterSet.alphanumericCharacterSet;
    NSMutableString *out = [NSMutableString stringWithCapacity:low.length];
    for (NSUInteger i = 0; i < low.length; i++) {
        unichar c = [low characterAtIndex:i];
        if ([alnum characterIsMember:c]) [out appendFormat:@"%C", c];
    }
    return out;
}

+ (NSArray<DuplicatePair *> *)findDuplicatesInSongs:(NSArray<Song *> *)songs
                                            library:(LibraryManager *)library
                                           progress:(void (^)(NSUInteger done, NSUInteger total))progress {
    NSMutableArray<Song *> *valid = [NSMutableArray array];
    for (Song *s in songs) {
        if (s.exists && s.url) [valid addObject:s];
    }
    NSUInteger total = valid.count;
    if (total < 2) return @[];

    // Ensure every song has SHA-256 & acoustic fingerprint (using cached values from DB when present)
    NSMutableArray<NSString *> *hashes = [NSMutableArray arrayWithCapacity:total];
    NSMutableArray<NSString *> *fps = [NSMutableArray arrayWithCapacity:total];
    NSMutableArray<NSNumber *> *durs = [NSMutableArray arrayWithCapacity:total];

    for (NSUInteger i = 0; i < total; i++) {
        @autoreleasepool {
            Song *s = valid[i];
            NSString *sha = s.sha256;
            NSString *fp = s.fingerprint;
            double dur = s.duration;

            if (sha.length < 64 || fp.length < 16 || dur <= 0) {
                AudioAnalysisResult *ar = [AudioAnalyzer analyzeURL:s.url error:nil];
                if (ar) {
                    sha = ar.sha256 ?: @"";
                    fp = ar.fingerprint ?: @"";
                    if (dur <= 0) dur = ar.duration;
                    s.sha256 = sha;
                    s.fingerprint = fp;
                    s.duration = dur;
                    if (ar.bpm > 0 && s.bpm <= 0) s.bpm = ar.bpm;
                    if (ar.musicalKey.length && s.musicalKey.length == 0) s.musicalKey = ar.musicalKey;
                    [library saveAnalysis:ar forURL:s.url];
                } else {
                    sha = [AudioAnalyzer sha256ForURL:s.url];
                    fp = @"";
                }
            }
            [hashes addObject:sha ?: @""];
            [fps addObject:fp ?: @""];
            [durs addObject:@(dur)];
            if (progress) progress(i + 1, total);
        }
    }

    NSMutableArray<DuplicatePair *> *pairs = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    for (NSUInteger i = 0; i < total; i++) {
        for (NSUInteger j = i + 1; j < total; j++) {
            Song *a = valid[i], *b = valid[j];
            NSString *pairKey = [NSString stringWithFormat:@"%lu-%lu", (unsigned long)i, (unsigned long)j];
            if ([seen containsObject:pairKey]) continue;

            // 1. Exact SHA-256 match
            if (hashes[i].length == 64 && [hashes[i] isEqualToString:hashes[j]]) {
                DuplicatePair *p = [DuplicatePair new];
                p.songA = a; p.songB = b;
                p.matchType = DuplicateMatchExact;
                p.fingerprintDistance = 0;
                [pairs addObject:p];
                [seen addObject:pairKey];
                continue;
            }

            double dA = durs[i].doubleValue, dB = durs[j].doubleValue;
            BOOL durClose = (dA > 0 && dB > 0 && fabs(dA - dB) <= 2.5);

            // 2. Acoustic fingerprint match (same recording in different format/bitrate)
            if (durClose && fps[i].length == 16 && fps[j].length == 16) {
                NSInteger dist = [AudioAnalyzer hammingDistanceBetweenFingerprint:fps[i] andFingerprint:fps[j]];
                if (dist <= 10) {
                    DuplicatePair *p = [DuplicatePair new];
                    p.songA = a; p.songB = b;
                    p.matchType = DuplicateMatchAcoustic;
                    p.fingerprintDistance = dist;
                    [pairs addObject:p];
                    [seen addObject:pairKey];
                    continue;
                }
            }

            // 3. Potential duplicate across folders by normalized artist+title or stem
            if (durClose && ![a.folderPath isEqualToString:b.folderPath]) {
                NSString *ta = NormKey(a.title), *tb = NormKey(b.title);
                NSString *aa = NormKey(a.artist), *ab = NormKey(b.artist);
                BOOL sameTitle = (ta.length >= 3 && [ta isEqualToString:tb]);
                BOOL sameArtist = (aa.length == 0 && ab.length == 0) || (aa.length >= 2 && [aa isEqualToString:ab]);
                if (sameTitle && sameArtist) {
                    DuplicatePair *p = [DuplicatePair new];
                    p.songA = a; p.songB = b;
                    p.matchType = DuplicateMatchMetadataAcrossFolders;
                    p.fingerprintDistance = 64;
                    [pairs addObject:p];
                    [seen addObject:pairKey];
                }
            }
        }
    }

    return pairs;
}

@end
