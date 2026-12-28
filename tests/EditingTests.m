#import "Support.h"
#import "SongWriter.h"
#import <AVFAudio/AVFAudio.h>

static double FileDuration(NSURL *url) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:nil];
    Check(file.length > 0);
    return file.length / file.processingFormat.sampleRate;
}

void TestEditing(NSURL *source, NSURL *root) {
    NSData *original = [NSData dataWithContentsOfURL:source];
    WaveformData *wave = [AudioEditor loadWaveformForURL:source bins:1200 error:nil];
    Check(wave.binCount == 1200 && fabs(wave.duration - 12) < .001);
    NSArray<AudioEditSegment *> *segments;
    Check([AudioEditor detectNonSilentSegmentsInURL:source thresholdDB:-45 minSilenceSeconds:.3
        removeInternal:YES outSegments:&segments error:nil]);
    Check(segments.count == 1 && segments.firstObject.start > .3 && segments.lastObject.end < 11.7);
    AudioEditState *state = [AudioEditState initialStateForDuration:12];
    state.selectionStart = 2;
    state.selectionEnd = 10;
    AudioEditState *cut = state.copy;
    Check([cut cutSelectionFromMiddle] && cut.editedDuration == 4);
    Check(state.editedDuration == 12);
    Check([state trimToSelection] && state.editedDuration == 8);
    Check([state reverseSelection] && state.segments.firstObject.reversed);
    Check([AudioEditor waveformForState:state fromSource:wave bins:400].duration == 8);
    state.fadeInSeconds = .3;
    state.fadeOutSeconds = .4;
    state.volumeGainDB = -6;
    AudioEffectSettings *flat = AudioEffectSettings.flatSettings;
    Check(![AudioEditor exportEditedURL:source state:state effects:flat loudnessDB:nil
        toURL:source format:AudioExportFormatWAV error:nil]);
    for (NSInteger format = AudioExportFormatM4A; format <= AudioExportFormatALAC; format++) {
        NSString *name = [NSString stringWithFormat:@"output-%ld.%@", (long)format,
                          [AudioEditor fileExtensionForFormat:format]];
        NSURL *dest = [root URLByAppendingPathComponent:name];
        NSError *error = nil;
        BOOL ok = [AudioEditor exportEditedURL:source state:state effects:flat loudnessDB:nil
            toURL:dest format:format error:&error];
        if (!ok) NSLog(@"%@ %@", name, error);
        Check(ok && fabs(FileDuration(dest) - 8) < .1);
    }
    [state addMarkerAt:5];
    [state addMarkerAt:3];
    Check([state.markers isEqual:@[@3,@5]]);
    NSArray *parts = [AudioEditor splitURL:source state:state effects:flat loudnessDB:nil
        intoFolder:root format:AudioExportFormatWAV error:nil];
    Check(parts.count == 3 && fabs(FileDuration(parts[1]) - 2) < .01);
    NSURL *joined = [root URLByAppendingPathComponent:@"joined.wav"];
    Check([AudioEditor combineURLs:parts toURL:joined format:AudioExportFormatWAV error:nil]);
    Check(fabs(FileDuration(joined) - 8) < .01);
    [state clearMarkers];
    Check(state.markers.count == 0);
    Check([original isEqual:[NSData dataWithContentsOfURL:source]]);
    NSURL *scratch = [root URLByAppendingPathComponent:@"update.wav"];
    Check([original writeToURL:scratch atomically:YES]);
    SongWriter *writer = [[SongWriter alloc] initWithURL:scratch timeline:state effects:flat loudness:nil];
    Check(writer.hasAudioChanges);
    Check(![writer writeToURL:source update:NO losslessM4A:NO error:nil]);
    Check([writer writeToURL:scratch update:YES losslessM4A:NO error:nil]);
    Check([original isEqual:[NSData dataWithContentsOfURL:writer.backup]]);
    Check(fabs(FileDuration(scratch) - 8) < .05);
    Check([original isEqual:[NSData dataWithContentsOfURL:source]]);
}
