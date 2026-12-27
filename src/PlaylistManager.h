// Playlists. A playlist is an ordered list of songs (tracks.id) from any folder.
#import <Foundation/Foundation.h>
#import "Database.h"

@interface Playlist : NSObject
@property (strong) NSNumber *playlistID;
@property (copy) NSString *name;
@end

@interface PlaylistManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;

- (NSArray<Playlist *> *)all;
- (Playlist *)create;                                         // "New playlist". nil on failure
- (BOOL)rename:(NSNumber *)playlistID to:(NSString *)name;    // NO if the name is taken
- (BOOL)remove:(NSNumber *)playlistID;                        // song files are not touched

// Adding, removing, moving and sorting are all "set the new contents".
- (NSArray<NSNumber *> *)contentsOf:(NSNumber *)playlistID;   // nil on failure
- (BOOL)setContents:(NSArray<NSNumber *> *)trackIDs of:(NSNumber *)playlistID;
@end
