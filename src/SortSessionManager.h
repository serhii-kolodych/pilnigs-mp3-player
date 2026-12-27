// Tracks and persists sorting session progress for each source folder so work can continue tomorrow.
#import <Foundation/Foundation.h>
#import "Database.h"
#import "DestinationManager.h"

extern NSNotificationName const SortSessionDidChangeNotification;

@interface SortSession : NSObject <NSCopying>
@property (copy) NSString *sourcePath;
@property NSInteger totalCount;
@property NSInteger reviewedCount;
@property NSInteger keptCount;
@property NSInteger rejectedCount;
@property NSInteger editingCount;
@property (copy) NSString *lastSongPath;

@property (readonly) double progress;        // 0.0 .. 1.0
@property (readonly) NSString *summaryText;  // "300 / 500 reviewed (60%) · 184 kept · 92 rejected"
@property (readonly) NSString *detailText;   // "184 kept   ·   92 rejected   ·   24 need editing"
@end

@interface SortSessionManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;

@property (strong, readonly) SortSession *currentSession;

// Loads or creates a session for folder, syncing totalCount = reviewedCount + remainingUnsorted.
- (SortSession *)openSessionForFolder:(NSURL *)folder remainingUnsorted:(NSUInteger)remaining;
- (void)clearCurrentSession;

// Records one sorted song in folder (deduplicated by song path so copies don't double-count).
- (void)recordSortedSong:(NSURL *)song inFolder:(NSURL *)folder category:(DestinationCategory)category;
// Reverts a sorted song when undone.
- (void)undoSortedSong:(NSURL *)song inFolder:(NSURL *)folder category:(DestinationCategory)category;

// Resets progress for folder back to 0 / remaining.
- (SortSession *)resetSessionForFolder:(NSURL *)folder remainingUnsorted:(NSUInteger)remaining;
@end
