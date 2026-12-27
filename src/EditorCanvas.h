// The page inside the screen editor: drop tiles on it, then select, move, resize and remove them.
#import "Controls.h"
#import "ScreenLayout.h"

extern NSPasteboardType const ControlPasteboardType; // carries ControlSpec.identifier

@class EditorCanvas;
@protocol EditorCanvasDelegate <NSObject>
- (void)canvasDidChange:(EditorCanvas *)canvas; // the design or the selection
@end

@interface EditorCanvas : FlippedView
- (instancetype)initWithScreen:(ScreenLayout *)screen;

@property (weak) id<EditorCanvasDelegate> delegate;
@property (strong, readonly) ScreenLayout *screen; // change it only with the methods below
@property (nonatomic) BOOL snap;                   // stick to the grid
@property (readonly) NSArray<ScreenItem *> *selectedItems;

// Every change can be undone.
- (void)addControl:(ControlSpec *)spec;                                 // near the middle of the page
- (void)changeSelection:(NSString *)undoName with:(void (^)(ScreenItem *item))block;
- (void)removeSelection;
- (void)bringSelectionToFront;
- (void)setPageSize:(NSSize)size;                                       // moves items that would fall off the page
- (void)replaceWith:(ScreenLayout *)screen undoName:(NSString *)undoName;

- (void)clearSelection;
- (void)selectControl:(ControlSpec *)spec; // every copy of it on the page. Does nothing if there is none.
@end
