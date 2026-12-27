// 1.5 Metadata Editor & Automatic Filename Formatter window (single or batch songs, with preview).
#import <Cocoa/Cocoa.h>
#import "MetadataManager.h"
#import "Song.h"

@interface MetadataEditorWindowController : NSObject
- (instancetype)initWithMetadataManager:(MetadataManager *)metadata;
@property (strong, readonly) NSWindow *window;
@property (copy) void (^onDidUpdateSongs)(NSDictionary<NSString *, NSURL *> *renamed);

- (void)showForSongs:(NSArray<Song *> *)songs;
@end
