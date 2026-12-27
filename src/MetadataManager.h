// 1.5 Metadata Editor & Automatic Filename Formatter.
// Updates SQLite metadata, writes ID3v2.3 tags for MP3 and AVAsset metadata for M4A/M4B,
// and previews/applies batch filename formatting with history logging.
#import <Cocoa/Cocoa.h>
#import "HistoryManager.h"
#import "LibraryManager.h"
#import "Song.h"

@interface SongMetadataEdit : NSObject
@property (copy) NSString *title;       // nil = leave unchanged in batch mode
@property (copy) NSString *artist;
@property (copy) NSString *album;
@property (copy) NSString *genre;
@property (strong) NSNumber *year;
@property (strong) NSNumber *trackNumber;
@property (copy) NSString *comments;
@property (strong) NSNumber *bpm;
@property (strong) NSNumber *rating;
@property (strong) NSData *artworkJPEG; // nil = leave unchanged
@end

@interface FilenamePreviewItem : NSObject
@property (strong) Song *song;
@property (copy) NSString *oldName;
@property (copy) NSString *formattedName;
@property (readonly) BOOL changed;
@end

@interface MetadataManager : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library history:(HistoryManager *)history;

// Apply metadata edits to one or more songs (updates DB + writes embedded tags for MP3/M4A).
- (NSUInteger)applyEdit:(SongMetadataEdit *)edit toSongs:(NSArray<Song *> *)songs errors:(NSArray<NSString *> **)outErrors;

// Generate preview of automatic filename formatting before renaming anything on disk.
+ (NSArray<FilenamePreviewItem *> *)previewFilenamesForSongs:(NSArray<Song *> *)songs
                                                    template:(NSString *)pattern
                                                smartCleanup:(BOOL)smartCleanup;

// Apply previewed renames on disk (logs in HistoryManager and updates LibraryManager).
// Returns old path -> new URL map.
- (NSDictionary<NSString *, NSURL *> *)applyFilenamePreviews:(NSArray<FilenamePreviewItem *> *)items
                                                      errors:(NSArray<NSString *> **)outErrors;
@end
