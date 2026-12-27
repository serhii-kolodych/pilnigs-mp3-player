#import "SortSessionManager.h"

NSNotificationName const SortSessionDidChangeNotification = @"SortSessionDidChange";

@implementation SortSession

- (id)copyWithZone:(NSZone *)zone {
    SortSession *s = [SortSession new];
    s.sourcePath = self.sourcePath;
    s.totalCount = self.totalCount;
    s.reviewedCount = self.reviewedCount;
    s.keptCount = self.keptCount;
    s.rejectedCount = self.rejectedCount;
    s.editingCount = self.editingCount;
    s.lastSongPath = self.lastSongPath;
    return s;
}

- (double)progress {
    if (self.totalCount <= 0) return 0.0;
    return MIN(1.0, MAX(0.0, (double)self.reviewedCount / (double)self.totalCount));
}

- (NSString *)summaryText {
    if (self.totalCount <= 0) return @"";
    int pct = (int)lround(self.progress * 100.0);
    return [NSString stringWithFormat:@"Sorting: %ld / %ld (%d%%)   ·   %ld kept   ·   %ld rejected",
            (long)self.reviewedCount, (long)self.totalCount, pct,
            (long)self.keptCount, (long)self.rejectedCount];
}

- (NSString *)detailText {
    return [NSString stringWithFormat:@"%ld kept   ·   %ld rejected   ·   %ld need editing",
            (long)self.keptCount, (long)self.rejectedCount, (long)self.editingCount];
}

@end

@interface SortSessionManager ()
@property (strong) Database *db;
@property (strong, readwrite) SortSession *currentSession;
// sourcePath -> NSMutableDictionary<songPath, categoryString>
@property (strong) NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSString *> *> *reviewedByFolder;
@end

@implementation SortSessionManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    self.reviewedByFolder = [NSMutableDictionary dictionary];
    return self;
}

static NSString *StdPath(NSURL *url) {
    return url.URLByStandardizingPath.path ?: @"";
}

static NSMutableDictionary<NSString *, NSString *> *DecodeReviewed(NSString *json) {
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    if (![json isKindOfClass:NSString.class] || json.length == 0) return map;
    id obj = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if ([obj isKindOfClass:NSDictionary.class]) {
        for (id k in obj) {
            if ([k isKindOfClass:NSString.class] && [obj[k] isKindOfClass:NSString.class]) map[k] = obj[k];
        }
    } else if ([obj isKindOfClass:NSArray.class]) {
        for (id item in obj) {
            if ([item isKindOfClass:NSString.class]) map[item] = @"kept";
        }
    }
    return map;
}

static NSString *EncodeReviewed(NSDictionary<NSString *, NSString *> *map) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:map ?: @{} options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
}

- (void)notifyChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:SortSessionDidChangeNotification object:self];
}

- (void)persist:(SortSession *)s reviewed:(NSDictionary<NSString *, NSString *> *)reviewed {
    if (!self.db.available || s.sourcePath.length == 0) return;
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    NSString *json = EncodeReviewed(reviewed);
    [self.db write:^(DBConnection *db) {
        [db transaction:^BOOL{
            if (![db execute:@"INSERT OR IGNORE INTO sort_sessions (source_path, total_count, reviewed_count, kept_count, rejected_count, editing_count, reviewed_paths, last_song_path, started_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
                        args:@[s.sourcePath, @(s.totalCount), @(s.reviewedCount), @(s.keptCount), @(s.rejectedCount), @(s.editingCount),
                               json, s.lastSongPath ?: NSNull.null, now, now]]) return NO;
            return [db execute:@"UPDATE sort_sessions SET total_count = ?, reviewed_count = ?, kept_count = ?, rejected_count = ?, editing_count = ?, reviewed_paths = ?, last_song_path = ?, updated_at = ? WHERE source_path = ?"
                          args:@[@(s.totalCount), @(s.reviewedCount), @(s.keptCount), @(s.rejectedCount), @(s.editingCount),
                                 json, s.lastSongPath ?: NSNull.null, now, s.sourcePath]];
        }];
    }];
}

- (SortSession *)openSessionForFolder:(NSURL *)folder remainingUnsorted:(NSUInteger)remaining {
    if (!folder) { [self clearCurrentSession]; return nil; }
    NSString *path = StdPath(folder);
    SortSession *s = [SortSession new];
    s.sourcePath = path;
    NSMutableDictionary<NSString *, NSString *> *reviewed = [NSMutableDictionary dictionary];

    if (self.db.available) {
        DBRow *row = [self.db sync:^id(DBConnection *db) {
            return [db query:@"SELECT * FROM sort_sessions WHERE source_path = ?" args:@[path]].firstObject;
        }];
        if (row) {
            s.reviewedCount = [row[@"reviewed_count"] integerValue];
            s.keptCount = [row[@"kept_count"] integerValue];
            s.rejectedCount = [row[@"rejected_count"] integerValue];
            s.editingCount = [row[@"editing_count"] integerValue];
            s.lastSongPath = row[@"last_song_path"];
            reviewed = DecodeReviewed(row[@"reviewed_paths"]);
        }
    }

    // Count how many songs in remainingUnsorted were already reviewed (e.g. copied or added to playlist).
    // For moved/rejected songs, they are no longer in remainingUnsorted, so totalCount = remaining + movedReviewed.
    // A simple, consistent invariant: totalCount is at least reviewedCount + remaining, or MAX(existing, reviewed + remainingNotYetReviewed).
    // Since we store reviewed paths, we know how many reviewed files still exist in remaining.
    NSInteger stillInFolder = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in reviewed) {
        if ([fm fileExistsAtPath:p]) stillInFolder++;
    }
    NSInteger movedOut = MAX(0, s.reviewedCount - stillInFolder);
    s.totalCount = MAX(s.reviewedCount, (NSInteger)remaining + movedOut);

    self.reviewedByFolder[path] = reviewed;
    self.currentSession = s;
    [self persist:s reviewed:reviewed];
    [self notifyChanged];
    return [s copy];
}

- (void)clearCurrentSession {
    if (!self.currentSession) return;
    self.currentSession = nil;
    [self notifyChanged];
}

static NSString *CatString(DestinationCategory c) {
    switch (c) {
        case DestinationCategoryEditing:  return @"editing";
        case DestinationCategoryRejected: return @"rejected";
        default:                          return @"kept";
    }
}

- (void)recountSession:(SortSession *)s fromMap:(NSDictionary<NSString *, NSString *> *)map {
    NSInteger kept = 0, rej = 0, edit = 0;
    for (NSString *cat in map.allValues) {
        if ([cat isEqualToString:@"rejected"]) rej++;
        else if ([cat isEqualToString:@"editing"]) edit++;
        else kept++;
    }
    s.keptCount = kept;
    s.rejectedCount = rej;
    s.editingCount = edit;
    s.reviewedCount = (NSInteger)map.count;
    if (s.totalCount < s.reviewedCount) s.totalCount = s.reviewedCount;
}

- (void)recordSortedSong:(NSURL *)song inFolder:(NSURL *)folder category:(DestinationCategory)category {
    if (!song || !folder) return;
    NSString *folderPath = StdPath(folder);
    NSString *songPath = StdPath(song);
    if (!self.currentSession || ![self.currentSession.sourcePath isEqualToString:folderPath]) {
        [self openSessionForFolder:folder remainingUnsorted:1];
    }
    NSMutableDictionary<NSString *, NSString *> *map = self.reviewedByFolder[folderPath];
    if (!map) { map = [NSMutableDictionary dictionary]; self.reviewedByFolder[folderPath] = map; }

    map[songPath] = CatString(category);
    self.currentSession.lastSongPath = songPath;
    [self recountSession:self.currentSession fromMap:map];
    [self persist:self.currentSession reviewed:map];
    [self notifyChanged];
}

- (void)undoSortedSong:(NSURL *)song inFolder:(NSURL *)folder category:(DestinationCategory)category {
    if (!song || !folder) return;
    NSString *folderPath = StdPath(folder);
    NSString *songPath = StdPath(song);

    if (self.currentSession && [self.currentSession.sourcePath isEqualToString:folderPath]) {
        NSMutableDictionary<NSString *, NSString *> *map = self.reviewedByFolder[folderPath];
        if (map[songPath]) {
            [map removeObjectForKey:songPath];
            [self recountSession:self.currentSession fromMap:map];
            [self persist:self.currentSession reviewed:map];
            [self notifyChanged];
        }
        return;
    }

    // Even if another folder is currently open, update the persisted session row for folderPath.
    if (!self.db.available) return;
    DBRow *row = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT * FROM sort_sessions WHERE source_path = ?" args:@[folderPath]].firstObject;
    }];
    if (!row) return;
    NSMutableDictionary<NSString *, NSString *> *map = DecodeReviewed(row[@"reviewed_paths"]);
    if (!map[songPath]) return;
    [map removeObjectForKey:songPath];
    SortSession *s = [SortSession new];
    s.sourcePath = folderPath;
    s.totalCount = [row[@"total_count"] integerValue];
    s.lastSongPath = row[@"last_song_path"];
    [self recountSession:s fromMap:map];
    [self persist:s reviewed:map];
}

- (SortSession *)resetSessionForFolder:(NSURL *)folder remainingUnsorted:(NSUInteger)remaining {
    if (!folder) return nil;
    NSString *path = StdPath(folder);
    SortSession *s = [SortSession new];
    s.sourcePath = path;
    s.totalCount = (NSInteger)remaining;
    s.reviewedCount = 0;
    s.keptCount = 0;
    s.rejectedCount = 0;
    s.editingCount = 0;
    NSMutableDictionary *empty = [NSMutableDictionary dictionary];
    self.reviewedByFolder[path] = empty;
    self.currentSession = s;
    [self persist:s reviewed:empty];
    [self notifyChanged];
    return [s copy];
}

@end
