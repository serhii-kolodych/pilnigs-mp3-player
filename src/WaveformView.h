// Interactive Core Graphics waveform view with selection handles, zoom, scroll, fade overlays, markers, and playhead.
#import <Cocoa/Cocoa.h>
#import "AudioEditor.h"

@class WaveformView;
@protocol WaveformViewDelegate <NSObject>
@optional
- (void)waveformView:(WaveformView *)view didSeekToTime:(double)seconds;
- (void)waveformView:(WaveformView *)view didChangeSelectionStart:(double)start end:(double)end;
@end

@interface WaveformView : NSView
@property (readonly) BOOL scrubbing;
@property (weak) id<WaveformViewDelegate> delegate;
@property (nonatomic, strong) WaveformData *waveform;
@property (nonatomic) double playheadTime;
@property (nonatomic) double selectionStart;
@property (nonatomic) double selectionEnd;
@property (nonatomic) double fadeInSeconds;
@property (nonatomic) double fadeOutSeconds;
@property (nonatomic, copy) NSArray<NSNumber *> *markers;
@property (nonatomic) double zoomLevel;     // 1.0 .. 32.0
@property (nonatomic) double scrollFraction; // 0.0 .. 1.0 of scrollable span
@end
