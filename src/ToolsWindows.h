// Section 6 convenience windows: Bookmarks & Notes, Mini Player, Playback Statistics,
// and Configurable Keyboard Shortcuts.
#import <Cocoa/Cocoa.h>
#import "BookmarkManager.h"
#import "LibraryManager.h"
#import "PlayerController.h"
#import "ShortcutManager.h"

@interface BookmarksWindowController : NSObject
- (instancetype)initWithBookmarks:(BookmarkManager *)bookmarks player:(PlayerController *)player;
@property (strong, readonly) NSWindow *window;
- (void)show;
- (void)refresh;
@end

@interface MiniPlayerWindowController : NSObject
- (instancetype)initWithPlayer:(PlayerController *)player;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onExpandToMain)(void);
- (void)show;
- (void)refresh:(PlayerState *)state;
- (void)setAlwaysOnTop:(BOOL)onTop;
@end

@interface StatsWindowController : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library;
@property (strong, readonly) NSWindow *window;
- (void)show;
- (void)refresh;
@end

@interface ShortcutsWindowController : NSObject
- (instancetype)initWithShortcuts:(ShortcutManager *)shortcuts;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onDidChangeShortcuts)(void);
- (void)show;
@end
