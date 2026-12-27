// Every function that can be put on the screen. A new function of the app is one new
// entry in ControlCatalog.m, and its tile then appears in the screen editor by itself.
#import <Cocoa/Cocoa.h>
#import "PlayerState.h"

typedef NS_ENUM(NSInteger, ControlKind) {
    ControlKindButton,
    ControlKindText,
    ControlKindSeekBar,
    ControlKindVolumeBar,
};

@interface ControlSpec : NSObject
@property (copy, readonly) NSString *identifier; // saved in the layout, never rename
@property (copy, readonly) NSString *name;       // shown in the editor
@property (copy, readonly) NSString *icon;       // shown on the tile
@property (readonly) ControlKind kind;
@property (readonly) NSSize defaultSize, minSize;
@property (readonly) CGFloat textSize;           // at the default size, 0 = has no text
@end

@interface ControlCatalog : NSObject
+ (NSArray<ControlSpec *> *)all;
+ (ControlSpec *)specFor:(NSString *)identifier; // nil if unknown

// textSize 0 = automatic: the text grows and shrinks with the frame.
+ (CGFloat)textSizeFor:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize;

// Button presses go to target. Use nil for a picture that does nothing.
+ (NSView *)viewFor:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize target:(id)target;
+ (void)place:(NSView *)view spec:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize;
+ (void)update:(NSView *)view spec:(ControlSpec *)spec state:(PlayerState *)state;
@end
