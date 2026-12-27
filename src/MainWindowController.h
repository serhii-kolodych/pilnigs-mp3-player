#import "PlayerWorkspace.h"
#import <Cocoa/Cocoa.h>
#import "PlayerState.h"
#import "ScreenStore.h"

@interface MainWindowController : NSObject
// target gets the button presses, see ControlCatalog.m
- (instancetype)initWithStore:(ScreenStore *)store target:(id)target;
@property (strong, readonly) NSWindow *window;
@property (strong, readonly) PlayerWorkspace *workspace;
@property (strong, readonly) NSWindow *designWindow;
@property (copy) void (^onShow)(void);
@property (copy) void (^onDropFiles)(NSArray<NSURL *> *urls);

- (void)show;
- (void)refresh:(PlayerState *)state;
- (void)editScreen;
// NO if the user wants to stay in the editor. Asks only when there are unsaved changes.
- (BOOL)mayClose;
@end
