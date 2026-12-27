#import "SmartPlaylistManager.h"

@implementation SmartPlaylistRule

- (NSDictionary *)toDictionary {
    return @{
        @"field": self.field ?: @"bpm",
        @"op": self.op ?: @">=",
        @"value": self.value ?: @"",
        @"value2": self.value2 ?: @""
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    SmartPlaylistRule *r = [SmartPlaylistRule new];
    r.field = [dict[@"field"] isKindOfClass:[NSString class]] ? dict[@"field"] : @"bpm";
    r.op = [dict[@"op"] isKindOfClass:[NSString class]] ? dict[@"op"] : @">=";
    r.value = [dict[@"value"] isKindOfClass:[NSString class]] ? dict[@"value"] : @"";
    r.value2 = [dict[@"value2"] isKindOfClass:[NSString class]] ? dict[@"value2"] : @"";
    return r;
}

- (BOOL)matchesSong:(Song *)song {
    NSString *f = self.field.lowercaseString;
    NSString *op = self.op.lowercaseString;

    // Numeric fields
    BOOL isNum = ([f isEqualToString:@"bpm"] || [f isEqualToString:@"rating"] || [f isEqualToString:@"duration"] ||
                  [f isEqualToString:@"plays"] || [f isEqualToString:@"bitrate"] || [f isEqualToString:@"year"]);
    if (isNum) {
        double v = 0;
        if ([f isEqualToString:@"bpm"]) v = song.bpm;
        else if ([f isEqualToString:@"rating"]) v = song.rating;
        else if ([f isEqualToString:@"duration"]) v = song.duration;
        else if ([f isEqualToString:@"plays"]) v = song.plays;
        else if ([f isEqualToString:@"bitrate"]) v = song.bitrate;
        else if ([f isEqualToString:@"year"]) v = song.year;

        double t1 = self.value.doubleValue;
        double t2 = self.value2.doubleValue;
        if ([op isEqualToString:@"is"] || [op isEqualToString:@"="]) return fabs(v - t1) < 0.01;
        if ([op isEqualToString:@">"]) return v > t1;
        if ([op isEqualToString:@">="]) return v >= t1;
        if ([op isEqualToString:@"<"]) return v < t1;
        if ([op isEqualToString:@"<="]) return v <= t1;
        if ([op isEqualToString:@"between"]) return v >= MIN(t1, t2) && v <= MAX(t1, t2);
        return NO;
    }

    if ([f isEqualToString:@"favourite"]) {
        BOOL want = [self.value.lowercaseString isEqualToString:@"yes"] || [self.value isEqualToString:@"1"] || [self.value.lowercaseString isEqualToString:@"true"];
        return song.favourite == want;
    }

    // String fields
    NSString *sv = @"";
    if ([f isEqualToString:@"genre"]) sv = song.genre ?: @"";
    else if ([f isEqualToString:@"artist"]) sv = song.artist ?: @"";
    else if ([f isEqualToString:@"title"]) sv = song.title ?: @"";
    else if ([f isEqualToString:@"format"]) sv = song.format ?: @"";
    else if ([f isEqualToString:@"key"]) sv = song.musicalKey ?: @"";

    if ([op isEqualToString:@"is"] || [op isEqualToString:@"="]) {
        return [sv caseInsensitiveCompare:self.value ?: @""] == NSOrderedSame;
    }
    return [sv rangeOfString:self.value ?: @"" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

@end

@implementation SmartPlaylist

- (NSArray<Song *> *)filterSongs:(NSArray<Song *> *)songs {
    if (self.rules.count == 0) return songs;
    NSMutableArray<Song *> *out = [NSMutableArray array];
    for (Song *s in songs) {
        BOOL ok = self.matchAll ? YES : NO;
        for (SmartPlaylistRule *r in self.rules) {
            BOOL m = [r matchesSong:s];
            if (self.matchAll) { if (!m) { ok = NO; break; } }
            else { if (m) { ok = YES; break; } }
        }
        if (ok) [out addObject:s];
    }
    return out;
}

- (NSString *)rulesSummary {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (SmartPlaylistRule *r in self.rules) {
        if ([r.op isEqualToString:@"between"]) {
            [parts addObject:[NSString stringWithFormat:@"%@ %@–%@", r.field, r.value, r.value2]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%@ %@ %@", r.field, r.op, r.value]];
        }
    }
    return [parts componentsJoinedByString:self.matchAll ? @" AND " : @" OR "];
}

@end

@interface SmartPlaylistManager ()
@property (strong) Database *db;
@end

@implementation SmartPlaylistManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    _db = db;
    [self seedDefaultsIfEmpty];
    return self;
}

- (void)seedDefaultsIfEmpty {
    if (!self.db.available) return;
    NSNumber *cnt = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT COUNT(*) AS c FROM smart_playlists" args:nil].firstObject[@"c"];
    }];
    if (cnt.integerValue > 0) return;

    SmartPlaylist *workout = [SmartPlaylist new];
    workout.name = @"Workout (140–180 BPM)";
    workout.matchAll = YES;
    SmartPlaylistRule *r1 = [SmartPlaylistRule new]; r1.field = @"bpm"; r1.op = @"between"; r1.value = @"140"; r1.value2 = @"180";
    workout.rules = @[r1];
    [self saveSmartPlaylist:workout error:nil];

    SmartPlaylist *top = [SmartPlaylist new];
    top.name = @"Top Rated (4+ ★)";
    top.matchAll = YES;
    SmartPlaylistRule *r2 = [SmartPlaylistRule new]; r2.field = @"rating"; r2.op = @">="; r2.value = @"4";
    top.rules = @[r2];
    [self saveSmartPlaylist:top error:nil];
}

- (NSArray<SmartPlaylist *> *)all {
    if (!self.db.available) return @[];
    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT * FROM smart_playlists ORDER BY name" args:nil];
    }];
    NSMutableArray<SmartPlaylist *> *out = [NSMutableArray arrayWithCapacity:rows.count];
    for (DBRow *row in rows) {
        SmartPlaylist *sp = [SmartPlaylist new];
        sp.smartID = row[@"id"];
        sp.name = row[@"name"] ?: @"Smart Playlist";
        sp.matchAll = YES;
        NSString *json = row[@"rules_json"];
        if ([json isKindOfClass:[NSString class]] && json.length) {
            id obj = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) {
                sp.matchAll = obj[@"matchAll"] ? [obj[@"matchAll"] boolValue] : YES;
                NSMutableArray<SmartPlaylistRule *> *rules = [NSMutableArray array];
                for (NSDictionary *rd in obj[@"rules"]) {
                    if ([rd isKindOfClass:[NSDictionary class]]) [rules addObject:[SmartPlaylistRule fromDictionary:rd]];
                }
                sp.rules = rules;
            }
        }
        [out addObject:sp];
    }
    return out;
}

- (SmartPlaylist *)saveSmartPlaylist:(SmartPlaylist *)sp error:(NSError **)error {
    if (!sp || !sp.name.length || !self.db.available) return nil;
    NSMutableArray *rDicts = [NSMutableArray array];
    for (SmartPlaylistRule *r in sp.rules) [rDicts addObject:[r toDictionary]];
    NSDictionary *payload = @{@"matchAll": @(sp.matchAll), @"rules": rDicts};
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:error];
    if (!data) return nil;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    double now = [NSDate date].timeIntervalSince1970;

    NSNumber *savedID = [self.db sync:^id(DBConnection *db) {
        if (sp.smartID) {
            BOOL ok = [db execute:@"UPDATE smart_playlists SET name = ?, rules_json = ?, updated_at = ? WHERE id = ?"
                             args:@[sp.name, json, @(now), sp.smartID]];
            return ok ? sp.smartID : nil;
        } else {
            BOOL ok = [db execute:@"INSERT INTO smart_playlists (name, rules_json, created_at, updated_at) VALUES (?, ?, ?, ?)"
                             args:@[sp.name, json, @(now), @(now)]];
            if (!ok) return nil;
            return [db query:@"SELECT last_insert_rowid() AS id" args:nil].firstObject[@"id"];
        }
    }];
    if (!savedID) return nil;
    sp.smartID = savedID;
    return sp;
}

- (BOOL)removeSmartPlaylist:(NSNumber *)smartID {
    if (!smartID || !self.db.available) return NO;
    return [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"DELETE FROM smart_playlists WHERE id = ?" args:@[smartID]]);
    }] boolValue];
}

@end
