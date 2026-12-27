// Quick Sort & Destination Folders window: configure slots 1-9 and 0, track sorting session progress.
#import <Cocoa/Cocoa.h>
#import "DestinationManager.h"
#import "PlayerController.h"
#import "PlaylistManager.h"
#import "SortSessionManager.h"

@interface OrganiserWindowController : NSObject
- (instancetype)initWithDestinations:(DestinationManager *)destinations
                            sessions:(SortSessionManager *)sessions
                           playlists:(PlaylistManager *)playlists
                              player:(PlayerController *)player;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onSortSlot)(NSInteger slot);

- (void)show;
- (void)refresh;
@end
