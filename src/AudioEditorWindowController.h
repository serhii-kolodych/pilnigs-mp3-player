// 1.4 Audio Editor window: interactive waveform, trim, cut middle, silence removal, fades,
// reverse, markers/split, combine, volume gain, format conversion, and non-destructive export.
#import "PlayerWorkspace.h"
#import "AudioEditor.h"
#import "HistoryManager.h"
#import "PlayerController.h"

@interface AudioEditorWindowController : NSObject
- (instancetype)initWithPlayer:(PlayerController *)player history:(HistoryManager *)history;
@property (strong, readonly) DockContent *panel;
@property (weak) PlayerWorkspace *workspace;
@property (copy) void (^onUpdateLock)(NSURL *song);
@property (copy) void (^onShow)(DockContent *panel);

- (void)show;
- (void)loadSongURL:(NSURL *)url;
- (void)syncWithPlayer;
- (void)playerChanged;
- (void)seekBy:(double)seconds;
- (void)togglePreview:(id)sender;
- (void)pausePreview;

// Menu/shortcut actions
- (void)trimSelection:(id)sender;
@property (readonly) BOOL writing;
- (void)writeSong:(NSURL *)song update:(BOOL)update;
- (void)exportEditedAudio:(id)sender;
- (void)undoEdit:(id)sender;
- (void)setStartPoint:(id)sender;
- (void)setEndPoint:(id)sender;
- (void)toggleLoopSelection:(id)sender;
- (void)zoomIn:(id)sender;
- (void)zoomOut:(id)sender;
@end
