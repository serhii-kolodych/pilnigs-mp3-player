// What the player is doing right now, as plain values for the screen to draw.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, RepeatMode) { RepeatOff, RepeatAll, RepeatOne };

@interface PlayerState : NSObject
@property BOOL hasSongs, loaded, playing, canGoBack, canGoForward;
@property (copy) NSString *title, *info, *folderText;
@property NSTimeInterval currentTime, duration;
@property float volume;              // 0..1
@property (copy) NSString *undoText; // nil when there is nothing to undo
@property BOOL shuffle;
@property RepeatMode repeatMode;
@property BOOL currentIsFavourite;
@property (copy) NSString *sortProgressText; // "" when no sorting session is active
@property (copy) NSString *effectsSummary;   // e.g. "EQ: Rock · Norm" or "Sound: Flat"

// Example values for the screen editor.
+ (instancetype)sample;
@end
