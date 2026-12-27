// Persistent, searchable history window with multi-step undo, restore, Finder reveal, and CSV export.
#import <Cocoa/Cocoa.h>
#import "HistoryManager.h"
#import "PlayerController.h"

@interface HistoryWindowController : NSObject
- (instancetype)initWithHistory:(HistoryManager *)history player:(PlayerController *)player;
@property (copy) void (^onDidUndo)(void);
@property (strong, readonly) NSWindow *window;

- (void)show;
- (void)reload;
@end
