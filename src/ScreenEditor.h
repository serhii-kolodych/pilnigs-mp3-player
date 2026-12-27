// The screen editor: the page in the middle, tiles to drag from on the right, exact numbers below them.
#import "Controls.h"
#import "ScreenLayout.h"

@protocol ScreenEditorDelegate <NSObject>
- (void)editorWantsToSave;
- (void)editorWantsToCancel;
@end

@interface ScreenEditor : FlippedView
// maxPage: the biggest page that fits on this display.
- (instancetype)initWithFrame:(NSRect)frame screen:(ScreenLayout *)screen maxPage:(NSSize)maxPage;
+ (NSSize)sizeForPage:(NSSize)page; // the editor size that shows the whole page
+ (NSSize)minSize;

@property (weak) id<ScreenEditorDelegate> delegate;
- (void)begin;                  // call when the editor is in the window
- (void)end;                    // call before it leaves the window
- (void)commitFields;           // takes over a number that is still being typed
- (ScreenLayout *)screen;
@property (readonly) BOOL edited;
@end
