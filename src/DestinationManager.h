// Configurable quick destination folders (keys 1-9 and 0 = Rejected) and sorting preferences.
#import <Foundation/Foundation.h>
#import "Database.h"

extern NSNotificationName const DestinationsDidChangeNotification;

typedef NS_ENUM(NSInteger, DestinationAction) {
    DestinationActionMove = 0,
    DestinationActionCopy = 1,
    DestinationActionPlaylist = 2,
};

typedef NS_ENUM(NSInteger, DestinationCategory) {
    DestinationCategoryKept = 0,
    DestinationCategoryEditing = 1,
    DestinationCategoryRejected = 2,
};

@interface SortDestination : NSObject <NSCopying>
@property NSInteger slot; // 1..9, or 0 for Rejected
@property (copy) NSString *name;
@property DestinationAction action;
@property (copy) NSString *folderPath;   // nil/empty if not yet configured
@property (strong) NSNumber *playlistID; // used when action == DestinationActionPlaylist
@property DestinationCategory category;

@property (readonly) NSString *keyLabel; // "1".."9", "0"
@property (readonly) NSString *actionString;
@property (readonly) NSString *categoryString;
+ (DestinationAction)actionFromString:(NSString *)s;
+ (DestinationCategory)categoryFromString:(NSString *)s;
@end

@interface DestinationManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;

// Ordered 1..9, then 0 (Rejected).
- (NSArray<SortDestination *> *)allDestinations;
- (SortDestination *)destinationForSlot:(NSInteger)slot;
- (BOOL)saveDestination:(SortDestination *)destination;

// Resolves the folder URL for a move/copy destination.
// For slot 0 (Rejected) without a custom folder, defaults to <sourceFolder>/Rejected
// (or ~/Music/Easy Player Rejected when no source folder is open).
- (NSURL *)resolvedFolderFor:(SortDestination *)destination sourceFolder:(NSURL *)sourceFolder;

// Destination folders that should be excluded when scanning sourceFolder.
- (NSArray<NSURL *> *)excludedFoldersForSource:(NSURL *)sourceFolder;

// Optional setting: automatically advance to the next song after sorting.
@property (nonatomic) BOOL autoPlayNext;
@end
