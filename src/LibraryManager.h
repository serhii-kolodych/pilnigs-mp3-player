// Finds songs in folders and keeps one database row for each song.
#import <Cocoa/Cocoa.h>
#import "AudioAnalyzer.h"
#import "Database.h"
#import "Song.h"

// Posted on the main thread when songs were added or their tags were read.
extern NSNotificationName const LibraryDidChangeNotification;

// Where a song is: which drive, and the path on that drive.
@interface TrackRef : NSObject
@property (copy, readonly) NSString *volumeID; // "" = this Mac
@property (copy, readonly) NSString *relPath;
@property (copy, readonly) NSString *path;     // full path right now
@end

@interface LibraryManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;

// Every song in the folder and its subfolders, in Finder's "Name" order.
- (NSArray<NSURL *> *)scanFolder:(NSURL *)root;
// Same scan, skipping any subfolders listed in excluded (such as sort destination folders).
- (NSArray<NSURL *> *)scanFolder:(NSURL *)root excludingFolders:(NSArray<NSURL *> *)excluded;

// Rows for these files. Folders give all songs in them, other files are left out.
- (NSArray<NSNumber *> *)trackIDsForFiles:(NSArray<NSURL *> *)urls;

// Songs of a playlist in its order, or every song that was ever scanned (nil).
// Works in the background, the block runs on the main thread.
- (void)loadSongs:(NSNumber *)playlistID done:(void (^)(NSArray<Song *> *songs))done;

// Synchronous snapshot of all existing songs (for DuplicateFinder, QualityInspector, SmartPlaylists, Stats).
- (NSArray<Song *> *)allExistingSongsSync;

// Reads tags of new and changed songs in the background.
- (void)readNewTags;
- (void)refreshLibrary;

// The file has a new name: its row (with history, playlists, plays) follows it.
- (void)noteMoved:(NSURL *)from to:(NSURL *)to prefix:(NSString *)prefix;
- (void)noteMoved:(NSURL *)from to:(NSURL *)to;
- (void)noteNumbered:(NSURL *)url prefix:(NSString *)prefix;

// Favourites, Rating, Needs Editing, Metadata, and Audio Analysis
- (BOOL)isFavourite:(NSURL *)url;
- (BOOL)setFavourite:(BOOL)favourite forURL:(NSURL *)url;
- (BOOL)setRating:(NSInteger)rating forTrackID:(NSNumber *)trackID;
- (BOOL)setNeedsEditing:(BOOL)needsEditing forURL:(NSURL *)url;
- (BOOL)updateMetadataForTrackID:(NSNumber *)trackID
                           title:(NSString *)title
                          artist:(NSString *)artist
                           album:(NSString *)album
                           genre:(NSString *)genre
                            year:(NSNumber *)year
                     trackNumber:(NSNumber *)trackNumber
                        comments:(NSString *)comments
                             bpm:(NSNumber *)bpm
                          rating:(NSNumber *)rating
                      hasArtwork:(NSNumber *)hasArtwork;
- (BOOL)saveAnalysis:(AudioAnalysisResult *)result forURL:(NSURL *)url;

// Embedded album artwork thumbnail (cached in memory).
+ (NSImage *)artworkForURL:(NSURL *)url;
+ (void)invalidateArtworkCacheForURL:(NSURL *)url;

// Counts one play of the song.
- (void)notePlayed:(NSURL *)url;

// Main thread only.
- (TrackRef *)refForURL:(NSURL *)url;
+ (NSNumber *)trackIDForRef:(TrackRef *)ref in:(DBConnection *)db;
@end
