#import "HistoryManager.h"

NSNotificationName const HistoryDidChangeNotification = @"HistoryDidChange";

NSString *const HistoryOpenFolder     = @"open_folder";
NSString *const HistoryPlay           = @"play";
NSString *const HistoryTrash          = @"trash";
NSString *const HistoryDeleteForever  = @"delete_forever";
NSString *const HistoryRestore        = @"restore";
NSString *const HistoryCopy           = @"copy";
NSString *const HistoryRename         = @"rename";
NSString *const HistoryMove           = @"move";
NSString *const HistoryReject         = @"reject";
NSString *const HistoryPlaylistAdd    = @"playlist_add";
NSString *const HistoryPlaylistRemove = @"playlist_remove";
NSString *const HistoryUndoCopy       = @"undo_copy";
NSString *const HistoryFavourite      = @"favourite";
NSString *const HistoryUnfavourite    = @"unfavourite";
NSString *const HistoryUpdateAudio    = @"update_audio";
NSString *const HistoryExportEdited   = @"export_edited";

static NSDateFormatter *TimeFormatter(void) {
    static NSDateFormatter *f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f = [NSDateFormatter new];
        f.dateFormat = @"yyyy-MM-dd HH:mm";
    });
    return f;
}

static NSDateFormatter *ShortTimeFormatter(void) {
    static NSDateFormatter *f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f = [NSDateFormatter new];
        f.dateFormat = @"MM-dd HH:mm:ss";
    });
    return f;
}

@implementation HistoryEntry

- (BOOL)isUndone { return self.undoneAt != nil; }

- (BOOL)canUndo {
    if (!self.ok || self.isUndone || self.details[@"undo_of"] != nil) return NO;
    if ([self.action isEqualToString:HistoryMove] ||
        [self.action isEqualToString:HistoryReject] ||
        [self.action isEqualToString:HistoryTrash]) {
        return self.sourcePath.length > 0 && self.destPath.length > 0;
    }
    if ([self.action isEqualToString:HistoryCopy]) {
        return self.destPath.length > 0;
    }
    if ([self.action isEqualToString:HistoryPlaylistAdd]) {
        return self.details[@"playlist_id"] != nil && self.sourcePath.length > 0;
    }
    if ([self.action isEqualToString:HistoryFavourite] || [self.action isEqualToString:HistoryUnfavourite]) {
        return self.sourcePath.length > 0;
    }
    return NO;
}

- (NSString *)songName {
    if ([self.action isEqualToString:HistoryOpenFolder]) {
        return self.sourcePath.lastPathComponent ?: @"Folder";
    }
    NSString *p = self.sourcePath.length ? self.sourcePath : self.destPath;
    return p.lastPathComponent ?: @"";
}

- (NSString *)actionDisplayName {
    if ([self.action isEqualToString:HistoryMove])           return @"Moved";
    if ([self.action isEqualToString:HistoryReject])         return @"Rejected";
    if ([self.action isEqualToString:HistoryCopy])           return @"Copied";
    if ([self.action isEqualToString:HistoryPlaylistAdd])    return @"Added to playlist";
    if ([self.action isEqualToString:HistoryPlaylistRemove]) return @"Removed from playlist";
    if ([self.action isEqualToString:HistoryUndoCopy])       return @"Removed copy";
    if ([self.action isEqualToString:HistoryFavourite])      return @"Favourited";
    if ([self.action isEqualToString:HistoryUnfavourite])    return @"Unfavourited";
    if ([self.action isEqualToString:HistoryUpdateAudio])    return @"Updated audio · backup";
    if ([self.action isEqualToString:HistoryExportEdited])   return @"Exported with effects";
    if ([self.action isEqualToString:HistoryTrash])          return @"Trashed";
    if ([self.action isEqualToString:HistoryRestore])        return @"Restored";
    if ([self.action isEqualToString:HistoryRename])         return @"Renamed";
    if ([self.action isEqualToString:HistoryPlay])           return @"Played";
    if ([self.action isEqualToString:HistoryOpenFolder])     return @"Opened folder";
    if ([self.action isEqualToString:HistoryDeleteForever])  return @"Deleted";
    return self.action ?: @"";
}

- (NSString *)destinationDisplayName {
    NSString *named = self.details[@"destination"];
    if ([named isKindOfClass:NSString.class] && named.length) {
        if ([self.details[@"renamed"] boolValue]) return [named stringByAppendingString:@" (renamed)"];
        return named;
    }
    NSString *pl = self.details[@"playlist_name"];
    if ([pl isKindOfClass:NSString.class] && pl.length) return pl;
    if (self.destPath.length) {
        NSString *dir = self.destPath.stringByDeletingLastPathComponent.lastPathComponent;
        if ([self.details[@"renamed"] boolValue]) return [NSString stringWithFormat:@"%@ (renamed)", dir];
        return dir;
    }
    if ([self.action isEqualToString:HistoryOpenFolder] && self.details[@"songs"]) {
        return [NSString stringWithFormat:@"%@ songs", self.details[@"songs"]];
    }
    return @"";
}

- (NSString *)statusDisplayName {
    if (!self.ok) return @"Failed";
    if (self.isUndone) return @"Undone";
    return @"OK";
}

- (NSString *)formattedTime {
    return [ShortTimeFormatter() stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.timestamp]];
}

- (NSString *)formattedDateTime {
    return [TimeFormatter() stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.timestamp]];
}

@end

@interface HistoryManager ()
@property (strong) Database *db;
@property (strong) LibraryManager *library;
@end

@implementation HistoryManager

- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    self.library = library;
    return self;
}

- (void)notifyChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:HistoryDidChangeNotification object:self];
    });
}

static id JSONOrNull(NSDictionary *dict) {
    if (!dict || dict.count == 0) return NSNull.null;
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    if (!data) return NSNull.null;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: (id)NSNull.null;
}

static NSDictionary *ParseJSON(NSString *text) {
    if (![text isKindOfClass:NSString.class] || text.length == 0) return nil;
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}

- (void)record:(NSString *)action song:(NSURL *)song destination:(NSURL *)destination error:(NSError *)error {
    [self record:action song:song from:song destination:destination details:nil error:error];
}

- (void)record:(NSString *)action song:(NSURL *)song from:(NSURL *)source destination:(NSURL *)destination error:(NSError *)error {
    [self record:action song:song from:source destination:destination details:nil error:error];
}

- (void)record:(NSString *)action song:(NSURL *)song from:(NSURL *)source destination:(NSURL *)destination
       details:(NSDictionary *)details error:(NSError *)error {
    id sourcePath = source.path ?: (id)NSNull.null;
    TrackRef *ref = song ? [self.library refForURL:song] : nil;
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    id dest = destination.path ?: (id)NSNull.null;
    id reason = error ? (error.localizedDescription ?: @"Unknown error") : (id)NSNull.null;
    id detailsJSON = JSONOrNull(details);
    [self.db write:^(DBConnection *db) {
        id tid = ref ? ([LibraryManager trackIDForRef:ref in:db] ?: (id)NSNull.null) : (id)NSNull.null;
        [db execute:@"INSERT INTO history (at, track_id, action, ok, source_path, dest_path, error, details) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
               args:@[now, tid, action, error ? @0 : @1, sourcePath, dest, reason, detailsJSON]];
        [self notifyChanged];
    }];
}

- (void)recordFolderOpened:(NSURL *)folder songCount:(NSUInteger)count {
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    NSString *path = folder.path;
    NSString *details = [NSString stringWithFormat:@"{\"songs\":%lu}", (unsigned long)count];
    [self.db write:^(DBConnection *db) {
        [db execute:@"INSERT INTO history (at, action, source_path, details) VALUES (?, ?, ?, ?)"
               args:@[now, HistoryOpenFolder, path, details]];
        [self notifyChanged];
    }];
}

+ (HistoryEntry *)entryFromRow:(DBRow *)r {
    HistoryEntry *e = [HistoryEntry new];
    e.entryID = [r[@"id"] longLongValue];
    e.timestamp = [r[@"at"] doubleValue];
    e.trackID = r[@"track_id"];
    e.action = r[@"action"] ?: @"";
    e.ok = [r[@"ok"] boolValue];
    e.sourcePath = r[@"source_path"];
    e.destPath = r[@"dest_path"];
    e.errorText = r[@"error"];
    e.details = ParseJSON(r[@"details"]);
    e.undoneAt = r[@"undone_at"];
    return e;
}

static BOOL IsOrganiserAction(NSString *action) {
    return ![action isEqualToString:HistoryPlay] && ![action isEqualToString:HistoryOpenFolder];
}

- (NSArray<HistoryEntry *> *)entriesMatching:(NSString *)query filter:(HistoryFilter)filter limit:(NSInteger)limit {
    if (!self.db.available) return @[];
    NSInteger fetchLimit = limit > 0 ? limit : 1000;
    NSString *needle = [[query ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];

    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        if (filter == HistoryFilterFailures) {
            return [db query:@"SELECT * FROM history WHERE ok = 0 ORDER BY at DESC, id DESC LIMIT ?" args:@[@(fetchLimit)]];
        }
        if (filter == HistoryFilterUndoable) {
            return [db query:@"SELECT * FROM history WHERE ok = 1 AND undone_at IS NULL AND action IN ('move','reject','trash','copy','playlist_add','favourite','unfavourite') ORDER BY at DESC, id DESC LIMIT ?"
                        args:@[@(fetchLimit)]];
        }
        if (filter == HistoryFilterOrganiser) {
            return [db query:@"SELECT * FROM history WHERE action NOT IN ('play','open_folder') ORDER BY at DESC, id DESC LIMIT ?"
                        args:@[@(fetchLimit)]];
        }
        return [db query:@"SELECT * FROM history ORDER BY at DESC, id DESC LIMIT ?" args:@[@(fetchLimit)]];
    }];

    NSMutableArray<HistoryEntry *> *out = [NSMutableArray arrayWithCapacity:rows.count];
    for (DBRow *r in rows) {
        HistoryEntry *e = [HistoryManager entryFromRow:r];
        if (filter == HistoryFilterOrganiser && !IsOrganiserAction(e.action)) continue;
        if (filter == HistoryFilterUndoable && !e.canUndo) continue;
        if (needle.length > 0) {
            BOOL hit = ([e.songName.lowercaseString containsString:needle] ||
                        [e.sourcePath.lowercaseString containsString:needle] ||
                        [e.destPath.lowercaseString containsString:needle] ||
                        [e.actionDisplayName.lowercaseString containsString:needle] ||
                        [e.destinationDisplayName.lowercaseString containsString:needle] ||
                        [e.formattedDateTime.lowercaseString containsString:needle] ||
                        [e.errorText.lowercaseString containsString:needle]);
            if (!hit) continue;
        }
        [out addObject:e];
    }
    return out;
}

- (HistoryEntry *)latestUndoableEntry {
    if (!self.db.available) return nil;
    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT * FROM history WHERE ok = 1 AND undone_at IS NULL AND action IN ('move','reject','trash','copy','playlist_add','favourite','unfavourite') ORDER BY at DESC, id DESC LIMIT 100"
                    args:nil];
    }];
    for (DBRow *r in rows) {
        HistoryEntry *e = [HistoryManager entryFromRow:r];
        if (e.canUndo) return e;
    }
    return nil;
}

- (BOOL)markUndone:(long long)entryID {
    if (!self.db.available) return NO;
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"UPDATE history SET undone_at = ? WHERE id = ? AND undone_at IS NULL"
                        args:@[now, @(entryID)]]);
    }] boolValue];
    if (ok) [self notifyChanged];
    return ok;
}

static NSString *CSVField(NSString *s) {
    if (!s) return @"";
    if ([s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@",\"\n\r"]].location == NSNotFound) {
        return s;
    }
    NSString *escaped = [s stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
    return [NSString stringWithFormat:@"\"%@\"", escaped];
}

- (BOOL)exportEntries:(NSArray<HistoryEntry *> *)entries toCSVURL:(NSURL *)url error:(NSError **)error {
    NSMutableString *csv = [NSMutableString stringWithString:@"Time,Song,Action,Status,Destination,Original Path,Destination Path,Undone,Error\n"];
    for (HistoryEntry *e in entries) {
        NSString *undoneStr = e.isUndone ? [TimeFormatter() stringFromDate:[NSDate dateWithTimeIntervalSince1970:e.undoneAt.doubleValue]] : @"";
        NSArray<NSString *> *cols = @[
            CSVField(e.formattedDateTime),
            CSVField(e.songName),
            CSVField(e.actionDisplayName),
            CSVField(e.statusDisplayName),
            CSVField(e.destinationDisplayName),
            CSVField(e.sourcePath ?: @""),
            CSVField(e.destPath ?: @""),
            CSVField(undoneStr),
            CSVField(e.errorText ?: @"")
        ];
        [csv appendFormat:@"%@\n", [cols componentsJoinedByString:@","]];
    }
    return [csv writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:error];
}

@end
