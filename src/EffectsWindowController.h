// Collapsible Audio Effects panel (10-band EQ, bass boost, presets, loudness normalisation,
// playback speed, pitch) and Per-Song Checkbox History (changes, versions, default version, export).
#import "PlayerWorkspace.h"
#import "PlayerController.h"
#import "SoundManager.h"

@interface EffectsWindowController : NSObject
- (instancetype)initWithSound:(SoundManager *)sound player:(PlayerController *)player;
@property (strong, readonly) DockContent *panel;
@property (copy) void (^onShow)(DockContent *panel);

@property (copy) void (^onWriteSong)(NSURL *song, BOOL update);
- (void)show;
- (void)showHistorySection;
- (void)refresh;
- (void)setEffectsCollapsed:(BOOL)collapsed;
@end
