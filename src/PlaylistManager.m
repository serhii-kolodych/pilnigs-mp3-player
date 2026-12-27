#import "PlaylistManager.h"

@implementation Playlist
@end

@interface PlaylistManager ()
@property (strong) Database *db;
@end

@implementation PlaylistManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    return self;
}

- (NSArray<Playlist *> *)all {
    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT id, name FROM playlists ORDER BY created_at, id" args:nil];
    }];
    NSMutableArray<Playlist *> *list = [NSMutableArray array];
    for (DBRow *r in rows) {
        Playlist *p = [Playlist new];
        p.playlistID = r[@"id"];
        p.name = r[@"name"] ?: @"";
        [list addObject:p];
    }
    return list;
}

- (Playlist *)create {
    NSMutableSet *taken = [NSMutableSet set];
    for (Playlist *p in [self all]) [taken addObject:p.name];
    NSString *name = @"New playlist";
    for (int n = 2; [taken containsObject:name]; n++) name = [NSString stringWithFormat:@"New playlist %d", n];
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    NSNumber *pid = [self.db sync:^id(DBConnection *db) {
        BOOL ok = [db execute:@"INSERT INTO playlists (name, created_at) VALUES (?, ?)" args:@[name, now]];
        return ok ? @(db.lastInsertID) : nil;
    }];
    if (!pid) return nil;
    Playlist *p = [Playlist new];
    p.playlistID = pid;
    p.name = name;
    return p;
}

- (BOOL)rename:(NSNumber *)playlistID to:(NSString *)name {
    return [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"UPDATE playlists SET name = ? WHERE id = ?" args:@[name, playlistID]]);
    }] boolValue];
}

- (BOOL)remove:(NSNumber *)playlistID {
    return [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"DELETE FROM playlists WHERE id = ?" args:@[playlistID]]);
    }] boolValue];
}

- (NSArray<NSNumber *> *)contentsOf:(NSNumber *)playlistID {
    return [self.db sync:^id(DBConnection *db) {
        return [[db query:@"SELECT track_id FROM playlist_items WHERE playlist_id = ? ORDER BY position" args:@[playlistID]]
                valueForKey:@"track_id"];
    }];
}

- (BOOL)setContents:(NSArray<NSNumber *> *)trackIDs of:(NSNumber *)playlistID {
    return [[self.db sync:^id(DBConnection *db) {
        return @([db transaction:^BOOL{
            if (![db execute:@"DELETE FROM playlist_items WHERE playlist_id = ?" args:@[playlistID]]) return NO;
            NSInteger n = 0;
            for (NSNumber *tid in trackIDs) {
                if (![db execute:@"INSERT INTO playlist_items (playlist_id, track_id, position) VALUES (?, ?, ?)"
                            args:@[playlistID, tid, @(n++)]]) return NO;
            }
            return YES;
        }]);
    }] boolValue];
}

@end
