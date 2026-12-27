// The drawn parts of the screen. They know nothing about songs.
#import <Cocoa/Cocoa.h>

NSColor *PlayerBackground(void);
NSColor *RGB(int r, int g, int b);
NSTextField *MakeLabel(NSRect f, CGFloat size, BOOL bold, NSColor *color, NSTextAlignment align);
NSString *FormatTime(NSTimeInterval t); // 3:42 or 1:02:33

@interface FlippedView : NSView
@end

@interface BigButton : NSButton
@property (nonatomic, strong) NSColor *fillColor;
@property (nonatomic, copy) NSString *symbol; // big line on top, can be empty
@property (nonatomic, copy) NSString *label;
@property (nonatomic) CGFloat symbolSize, labelSize;
@property (nonatomic) BOOL singleLine;        // cut a long label with "…" instead of wrapping it
@end

@interface VolumeBar : NSView
@property (nonatomic) float level; // 0..1
@end

// Position in the song. Click or drag to move. It grows with its frame.
@interface SeekBar : NSView
@property (nonatomic) double position; // 0..1. Setting it is ignored while the user drags.
@property (nonatomic) BOOL active;     // grey and not clickable when NO
@property (weak) id target;
@property SEL action;                  // sent all the time while dragging
@end
