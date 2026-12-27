// 2.0 Music Quality Inspector window: scans library or folder for audio & metadata issues.
#import <Cocoa/Cocoa.h>
#import "DestinationManager.h"
#import "FileOrganizer.h"
#import "LibraryManager.h"
#import "PlayerController.h"
#import "QualityInspector.h"

@interface QualityInspectorWindowController : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library
                      organizer:(FileOrganizer *)organizer
                   destinations:(DestinationManager *)destinations
                         player:(PlayerController *)player;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onOpenInEditor)(NSURL *url);
@property (copy) void (^onDidChangeLibrary)(void);

- (void)show;
- (void)scanLibrary:(id)sender;
@end
