// 1.5 Duplicate Finder window: side-by-side comparison, Listen to A / Listen to B,
// and user-confirmed Keep A / Keep B (moves discarded file to Rejected, never deletes permanently).
#import <Cocoa/Cocoa.h>
#import "DestinationManager.h"
#import "DuplicateFinder.h"
#import "FileOrganizer.h"
#import "LibraryManager.h"
#import "PlayerController.h"

@interface DuplicateFinderWindowController : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library
                      organizer:(FileOrganizer *)organizer
                   destinations:(DestinationManager *)destinations
                         player:(PlayerController *)player;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onDidChangeLibrary)(void);

- (void)show;
- (void)scanLibrary:(id)sender;
@end
