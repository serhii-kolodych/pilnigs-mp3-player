// Section 6 Bookmarks & Personal Notes: timestamped notes inside songs.
#import <Foundation/Foundation.h>
#import "Database.h"
#import "LibraryManager.h"

@interface SongBookmark : NSObject
@property long long bookmarkID;
@property long long trackID;
@property double timestamp;
@property (copy) NSString *note;
@property double createdAt;
@end

@interface BookmarkManager : NSObject
- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library;
- (NSArray<SongBookmark *> *)bookmarksForURL:(NSURL *)url;
- (SongBookmark *)addBookmarkAt:(double)timestamp note:(NSString *)note forURL:(NSURL *)url;
- (BOOL)deleteBookmarkID:(long long)bookmarkID;
@end
