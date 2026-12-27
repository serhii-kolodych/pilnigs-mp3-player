#import "BookmarkManager.h"

@implementation SongBookmark
@end

@interface BookmarkManager ()
@property (strong) Database *db;
@property (strong) LibraryManager *library;
@end

@implementation BookmarkManager

- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library {
    self = [super init];
    if (!self) return nil;
    _db = db;
    _library = library;
    return self;
}

- (NSArray<SongBookmark *> *)bookmarksForURL:(NSURL *)url {
    if (!url || !self.db.available) return @[];
    TrackRef *ref = [self.library refForURL:url];
    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT b.* FROM bookmarks b JOIN tracks t ON t.id = b.track_id WHERE t.volume_id = ? AND t.rel_path = ? ORDER BY b.timestamp ASC"
                    args:@[ref.volumeID, ref.relPath]];
    }];
    NSMutableArray<SongBookmark *> *out = [NSMutableArray arrayWithCapacity:rows.count];
    for (DBRow *r in rows) {
        SongBookmark *b = [SongBookmark new];
        b.bookmarkID = [r[@"id"] longLongValue];
        b.trackID = [r[@"track_id"] longLongValue];
        b.timestamp = [r[@"timestamp"] doubleValue];
        b.note = r[@"note"] ?: @"";
        b.createdAt = [r[@"created_at"] doubleValue];
        [out addObject:b];
    }
    return out;
}

- (SongBookmark *)addBookmarkAt:(double)timestamp note:(NSString *)note forURL:(NSURL *)url {
    if (!url || !self.db.available) return nil;
    TrackRef *ref = [self.library refForURL:url];
    NSString *cleanNote = [note stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!cleanNote.length) cleanNote = @"Bookmark";
    double now = [NSDate date].timeIntervalSince1970;

    return [self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return nil;
        if (![db execute:@"INSERT INTO bookmarks (track_id, timestamp, note, created_at) VALUES (?, ?, ?, ?)"
                    args:@[tid, @(MAX(0.0, timestamp)), cleanNote, @(now)]]) return nil;
        NSNumber *bid = [db query:@"SELECT last_insert_rowid() AS id" args:nil].firstObject[@"id"];
        SongBookmark *b = [SongBookmark new];
        b.bookmarkID = bid.longLongValue;
        b.trackID = tid.longLongValue;
        b.timestamp = MAX(0.0, timestamp);
        b.note = cleanNote;
        b.createdAt = now;
        return b;
    }];
}

- (BOOL)deleteBookmarkID:(long long)bookmarkID {
    if (!self.db.available) return NO;
    return [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"DELETE FROM bookmarks WHERE id = ?" args:@[@(bookmarkID)]]);
    }] boolValue];
}

@end
