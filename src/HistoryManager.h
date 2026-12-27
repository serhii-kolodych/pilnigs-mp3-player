// The log of everything done with songs. Entries are only added, never removed.
#import <Foundation/Foundation.h>
#import "Database.h"
#import "LibraryManager.h"

extern NSNotificationName const HistoryDidChangeNotification;

// Values of history.action
extern NSString *const HistoryOpenFolder;
extern NSString *const HistoryPlay;
extern NSString *const HistoryTrash;
extern NSString *const HistoryDeleteForever;
extern NSString *const HistoryRestore;
extern NSString *const HistoryCopy;
extern NSString *const HistoryRename;
extern NSString *const HistoryMove;
extern NSString *const HistoryReject;
extern NSString *const HistoryPlaylistAdd;
extern NSString *const HistoryPlaylistRemove;
extern NSString *const HistoryUndoCopy;
extern NSString *const HistoryFavourite;
extern NSString *const HistoryUnfavourite;
extern NSString *const HistoryExportEdited;
extern NSString *const HistoryUpdateAudio;

typedef NS_ENUM(NSInteger, HistoryFilter) {
    HistoryFilterAll = 0,
    HistoryFilterOrganiser = 1,
    HistoryFilterUndoable = 2,
    HistoryFilterFailures = 3,
};

@interface HistoryEntry : NSObject
@property long long entryID;
@property double timestamp;
@property (strong) NSNumber *trackID;
@property (copy) NSString *action;
@property BOOL ok;
@property (copy) NSString *sourcePath;
@property (copy) NSString *destPath;
@property (copy) NSString *errorText;
@property (copy) NSDictionary *details;
@property (strong) NSNumber *undoneAt; // nil if not undone

@property (readonly) NSString *songName;
@property (readonly) NSString *actionDisplayName;
@property (readonly) NSString *destinationDisplayName;
@property (readonly) NSString *statusDisplayName;
@property (readonly) NSString *formattedTime;
@property (readonly) NSString *formattedDateTime;
@property (readonly) BOOL isUndone;
@property (readonly) BOOL canUndo;
@end

@interface HistoryManager : NSObject
- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library;

// song: the song's normal place. destination: where the file went, or nil. error: nil if it worked.
- (void)record:(NSString *)action song:(NSURL *)song destination:(NSURL *)destination error:(NSError *)error;
// For a file that has a new name: song is its place now, source is the old one.
- (void)record:(NSString *)action song:(NSURL *)song from:(NSURL *)source destination:(NSURL *)destination error:(NSError *)error;
// With structured details dictionary (serialized as JSON in history.details).
- (void)record:(NSString *)action song:(NSURL *)song from:(NSURL *)source destination:(NSURL *)destination
       details:(NSDictionary *)details error:(NSError *)error;
- (void)recordFolderOpened:(NSURL *)folder songCount:(NSUInteger)count;

// Persistent browsing & search
- (NSArray<HistoryEntry *> *)entriesMatching:(NSString *)query filter:(HistoryFilter)filter limit:(NSInteger)limit;
- (HistoryEntry *)latestUndoableEntry;
- (BOOL)markUndone:(long long)entryID;

// Export entries to RFC 4180 CSV file
- (BOOL)exportEntries:(NSArray<HistoryEntry *> *)entries toCSVURL:(NSURL *)url error:(NSError **)error;
@end
