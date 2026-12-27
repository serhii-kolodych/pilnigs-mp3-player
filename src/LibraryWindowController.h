// The library window: all songs, smart views, folders, smart playlists, playlists, search,
// sorting, extra columns (artwork, bitrate, BPM, key, rating), moving songs, numbered export, M3U8.
#import "PlayerWorkspace.h"
#import "LibraryManager.h"
#import "PlayerController.h"
#import "PlaylistManager.h"
#import "SmartPlaylistManager.h"
#import "SongExporter.h"

@interface LibraryWindowController : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library
                      playlists:(PlaylistManager *)playlists
                 smartPlaylists:(SmartPlaylistManager *)smartPlaylists
                         player:(PlayerController *)player
                       exporter:(SongExporter *)exporter;
@property (strong, readonly) DockContent *panel;
@property (copy) void (^onShow)(DockContent *panel);
@property (copy) void (^onEditMetadata)(NSArray<Song *> *songs);
@property (copy) void (^onOpenInEditor)(NSURL *url);

- (void)show;
- (void)newPlaylist;
- (void)newSmartPlaylist;
- (void)importM3UPlaylist;
- (void)exportCurrentAsM3U8;
- (NSArray<Song *> *)selectedSongs;
- (void)refresh;       // files were deleted or came back
- (void)playerChanged; // cheap, is called four times a second
- (BOOL)mayClose;      // asks if songs are being copied right now
+ (NSArray<NSURL *> *)playable:(NSArray<Song *> *)songs; // files that are there
@end
