#import "Database.h"
#import <sqlite3.h>

// Upgrades. Never edit one that was released: add a new one and list it in Migrations().

// Songs, history, changes and versions of a song, playlists, screens
static NSString *const kUpgrade1 =
    @"CREATE TABLE tracks ("
     "  id INTEGER PRIMARY KEY,"
     "  volume_id TEXT NOT NULL,"            // '' = this Mac, otherwise the drive's ID
     "  rel_path TEXT NOT NULL,"             // path on that drive
     "  last_path TEXT NOT NULL,"            // full path when last seen
     "  file_size INTEGER,"
     "  modified_at REAL,"
     "  added_at REAL NOT NULL,"
     "  play_count INTEGER NOT NULL DEFAULT 0,"
     "  last_played_at REAL,"
     "  default_version_id INTEGER REFERENCES versions(id) ON DELETE SET NULL,"
     "  UNIQUE (volume_id, rel_path)"
     ");"
     "CREATE TABLE history ("
     "  id INTEGER PRIMARY KEY,"
     "  at REAL NOT NULL,"
     "  track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,"
     "  action TEXT NOT NULL,"
     "  ok INTEGER NOT NULL DEFAULT 1,"
     "  source_path TEXT,"
     "  dest_path TEXT,"
     "  error TEXT,"
     "  details TEXT,"                       // JSON
     "  undone_at REAL"
     ");"
     "CREATE INDEX history_at ON history(at);"
     "CREATE INDEX history_track ON history(track_id, at);"
     "CREATE TABLE changes ("
     "  id INTEGER PRIMARY KEY,"
     "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
     "  kind TEXT NOT NULL,"                 // equaliser, filter, speed, trim, fade ...
     "  params TEXT NOT NULL,"               // JSON
     "  label TEXT,"
     "  enabled INTEGER NOT NULL DEFAULT 1," // the checkbox
     "  position INTEGER NOT NULL,"
     "  created_at REAL NOT NULL"
     ");"
     "CREATE INDEX changes_track ON changes(track_id, position);"
     "CREATE TABLE versions ("
     "  id INTEGER PRIMARY KEY,"
     "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
     "  name TEXT NOT NULL,"
     "  created_at REAL NOT NULL,"
     "  UNIQUE (track_id, name)"
     ");"
     "CREATE TABLE version_changes ("
     "  version_id INTEGER NOT NULL REFERENCES versions(id) ON DELETE CASCADE,"
     "  change_id INTEGER NOT NULL REFERENCES changes(id) ON DELETE CASCADE,"
     "  position INTEGER NOT NULL,"
     "  PRIMARY KEY (version_id, change_id)"
     ");"
     "CREATE TABLE playlists ("
     "  id INTEGER PRIMARY KEY,"
     "  name TEXT NOT NULL UNIQUE,"
     "  created_at REAL NOT NULL"
     ");"
     "CREATE TABLE playlist_items ("
     "  id INTEGER PRIMARY KEY,"
     "  playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,"
     "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
     "  position INTEGER NOT NULL"
     ");"
     "CREATE INDEX playlist_items_order ON playlist_items(playlist_id, position);"
     "CREATE TABLE screens ("
     "  id INTEGER PRIMARY KEY,"
     "  name TEXT NOT NULL UNIQUE,"
     "  layout TEXT NOT NULL,"               // JSON, see ScreenLayout
     "  is_active INTEGER NOT NULL DEFAULT 0,"
     "  updated_at REAL NOT NULL"
     ");";

// Song tags. tags_modified is the file's modified_at when its tags were read.
static NSString *const kUpgrade2 =
    @"ALTER TABLE tracks ADD COLUMN title TEXT;"
     "ALTER TABLE tracks ADD COLUMN artist TEXT;"
     "ALTER TABLE tracks ADD COLUMN album TEXT;"
     "ALTER TABLE tracks ADD COLUMN duration REAL;"
     "ALTER TABLE tracks ADD COLUMN tags_modified REAL;"
     "ALTER TABLE tracks ADD COLUMN number_prefix TEXT;"; // "001 - " if the app added it to the file name

// 1.2 Organiser: quick destination folders, persistent sorting sessions, and song favourites.
static NSString *const kUpgrade3 =
    @"CREATE TABLE destinations ("
     "  slot INTEGER PRIMARY KEY,"
     "  name TEXT NOT NULL,"
     "  action TEXT NOT NULL,"              // move, copy, playlist
     "  folder_path TEXT,"
     "  playlist_id INTEGER REFERENCES playlists(id) ON DELETE SET NULL,"
     "  category TEXT NOT NULL DEFAULT 'kept'," // kept, editing, rejected
     "  updated_at REAL NOT NULL"
     ");"
     "CREATE TABLE sort_sessions ("
     "  id INTEGER PRIMARY KEY,"
     "  source_path TEXT NOT NULL UNIQUE,"
     "  total_count INTEGER NOT NULL DEFAULT 0,"
     "  reviewed_count INTEGER NOT NULL DEFAULT 0,"
     "  kept_count INTEGER NOT NULL DEFAULT 0,"
     "  rejected_count INTEGER NOT NULL DEFAULT 0,"
     "  editing_count INTEGER NOT NULL DEFAULT 0,"
     "  reviewed_paths TEXT NOT NULL DEFAULT '[]',"
     "  last_song_path TEXT,"
     "  started_at REAL NOT NULL,"
     "  updated_at REAL NOT NULL"
     ");"
     "ALTER TABLE tracks ADD COLUMN favourite INTEGER NOT NULL DEFAULT 0;";

// 1.3 Sound: EQ presets (built-in + custom) and cached per-track loudness for normalisation.
static NSString *const kUpgrade4 =
    @"CREATE TABLE presets ("
     "  id INTEGER PRIMARY KEY,"
     "  name TEXT NOT NULL UNIQUE,"
     "  builtin INTEGER NOT NULL DEFAULT 0,"
     "  bands TEXT NOT NULL,"
     "  bass_boost REAL NOT NULL DEFAULT 0,"
     "  created_at REAL NOT NULL,"
     "  updated_at REAL NOT NULL"
     ");"
     "ALTER TABLE tracks ADD COLUMN loudness_db REAL;";


// 1.4-2.0: Metadata, analysis (BPM/key/fingerprint), ratings, bookmarks, smart playlists,
// per-device sound profiles, and configurable keyboard shortcuts.
static NSString *const kUpgrade5 =
    @"ALTER TABLE tracks ADD COLUMN genre TEXT;"
     "ALTER TABLE tracks ADD COLUMN year INTEGER;"
     "ALTER TABLE tracks ADD COLUMN track_number INTEGER;"
     "ALTER TABLE tracks ADD COLUMN comments TEXT;"
     "ALTER TABLE tracks ADD COLUMN bitrate INTEGER;"
     "ALTER TABLE tracks ADD COLUMN bpm REAL;"
     "ALTER TABLE tracks ADD COLUMN musical_key TEXT;"
     "ALTER TABLE tracks ADD COLUMN rating INTEGER NOT NULL DEFAULT 0;"
     "ALTER TABLE tracks ADD COLUMN fingerprint TEXT;"
     "ALTER TABLE tracks ADD COLUMN content_sha256 TEXT;"
     "ALTER TABLE tracks ADD COLUMN has_artwork INTEGER NOT NULL DEFAULT 0;"
     "ALTER TABLE tracks ADD COLUMN needs_editing INTEGER NOT NULL DEFAULT 0;"
     "CREATE TABLE bookmarks ("
     "  id INTEGER PRIMARY KEY,"
     "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
     "  timestamp REAL NOT NULL,"
     "  note TEXT NOT NULL,"
     "  created_at REAL NOT NULL"
     ");"
     "CREATE INDEX bookmarks_track ON bookmarks(track_id, timestamp);"
     "CREATE TABLE smart_playlists ("
     "  id INTEGER PRIMARY KEY,"
     "  name TEXT NOT NULL UNIQUE,"
     "  rules_json TEXT NOT NULL,"
     "  created_at REAL NOT NULL,"
     "  updated_at REAL NOT NULL"
     ");"
     "CREATE TABLE device_sound_profiles ("
     "  device_uid TEXT PRIMARY KEY,"
     "  device_name TEXT NOT NULL,"
     "  settings_json TEXT NOT NULL,"
     "  updated_at REAL NOT NULL"
     ");"
     "CREATE TABLE key_bindings ("
     "  action_id TEXT PRIMARY KEY,"
     "  key_equiv TEXT NOT NULL,"
     "  modifiers INTEGER NOT NULL DEFAULT 0"
     ");";

// Oldest first. The database remembers how many it has run.
static NSArray<NSString *> *Migrations(void) {
    return @[kUpgrade1, kUpgrade2, kUpgrade3, kUpgrade4, kUpgrade5];
}

// ---------------------------------------------------------------- connection

@interface DBConnection ()
@property sqlite3 *handle;
@property int lastCode;
@property (copy, readwrite) NSString *lastError;
@end

@implementation DBConnection

- (BOOL)openPath:(NSString *)path {
    sqlite3 *h = NULL;
    int rc = sqlite3_open_v2(path.fileSystemRepresentation, &h, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
    self.handle = h;
    if (rc != SQLITE_OK) {
        [self noteError:@"open"];
        [self closeHandle];
        return NO;
    }
    sqlite3_busy_timeout(h, 3000);
    return YES;
}

- (void)closeHandle {
    if (self.handle) sqlite3_close(self.handle);
    self.handle = NULL;
}

- (void)noteError:(NSString *)what {
    self.lastCode = self.handle ? (sqlite3_errcode(self.handle) & 0xff) : SQLITE_CANTOPEN;
    self.lastError = self.handle ? @(sqlite3_errmsg(self.handle)) : @"The database is not open";
    NSLog(@"Database error (%@): %@", what, self.lastError);
}

- (sqlite3_stmt *)prepare:(NSString *)sql args:(NSArray *)args {
    if (!self.handle) { [self noteError:sql]; return NULL; }
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(self.handle, sql.UTF8String, -1, &st, NULL) != SQLITE_OK) {
        [self noteError:sql];
        return NULL;
    }
    int i = 0;
    for (id a in args) {
        i++;
        int rc;
        if ([a isKindOfClass:NSString.class]) {
            rc = sqlite3_bind_text(st, i, [a UTF8String], -1, SQLITE_TRANSIENT);
        } else if ([a isKindOfClass:NSNumber.class]) {
            const char *t = [a objCType];
            BOOL real = (t[0] == 'd' || t[0] == 'f');
            rc = real ? sqlite3_bind_double(st, i, [a doubleValue]) : sqlite3_bind_int64(st, i, [a longLongValue]);
        } else {
            rc = sqlite3_bind_null(st, i);
        }
        if (rc != SQLITE_OK) {
            [self noteError:sql];
            sqlite3_finalize(st);
            return NULL;
        }
    }
    return st;
}

- (BOOL)execute:(NSString *)sql args:(NSArray *)args {
    return [self query:sql args:args] != nil;
}

- (NSArray<DBRow *> *)query:(NSString *)sql args:(NSArray *)args {
    sqlite3_stmt *st = [self prepare:sql args:args];
    if (!st) return nil;
    NSMutableArray<DBRow *> *rows = [NSMutableArray array];
    int rc;
    while ((rc = sqlite3_step(st)) == SQLITE_ROW) {
        NSMutableDictionary *row = [NSMutableDictionary dictionary];
        for (int c = 0; c < sqlite3_column_count(st); c++) {
            NSString *name = @(sqlite3_column_name(st, c));
            switch (sqlite3_column_type(st, c)) {
                case SQLITE_INTEGER: row[name] = @(sqlite3_column_int64(st, c)); break;
                case SQLITE_FLOAT:   row[name] = @(sqlite3_column_double(st, c)); break;
                case SQLITE_TEXT:    row[name] = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(st, c)]; break;
                default: break;
            }
        }
        [rows addObject:row];
    }
    if (rc != SQLITE_DONE) {
        [self noteError:sql];
        rows = nil;
    }
    sqlite3_finalize(st);
    return rows;
}

- (BOOL)runScript:(NSString *)script {
    if (sqlite3_exec(self.handle, script.UTF8String, NULL, NULL, NULL) == SQLITE_OK) return YES;
    [self noteError:@"upgrade"];
    return NO;
}

- (BOOL)transaction:(BOOL (^)(void))block {
    if (![self execute:@"BEGIN IMMEDIATE" args:nil]) return NO;
    if (block() && [self execute:@"COMMIT" args:nil]) return YES;
    NSString *reason = self.lastError;
    // Some errors (a full disk, for example) have already rolled back.
    if (self.handle && !sqlite3_get_autocommit(self.handle)) [self execute:@"ROLLBACK" args:nil];
    self.lastError = reason;
    return NO;
}

- (long long)lastInsertID { return self.handle ? sqlite3_last_insert_rowid(self.handle) : 0; }
- (int)changedRows { return self.handle ? sqlite3_changes(self.handle) : 0; }

@end

// ---------------------------------------------------------------- database

@interface Database ()
@property (strong) dispatch_queue_t queue;
@property (strong) DBConnection *connection;
@property (readwrite) BOOL available;
@property (copy, readwrite) NSString *problem;
@end

@implementation Database

+ (NSURL *)defaultURL {
    NSURL *support = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                            inDomains:NSUserDomainMask].firstObject;
    return [[support URLByAppendingPathComponent:@"Easy Player" isDirectory:YES]
            URLByAppendingPathComponent:@"library.sqlite"];
}

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;
    self.queue = dispatch_queue_create("local.easyplayer.database", DISPATCH_QUEUE_SERIAL);
    self.connection = [DBConnection new];
    [[NSFileManager defaultManager] createDirectoryAtURL:url.URLByDeletingLastPathComponent
                             withIntermediateDirectories:YES attributes:nil error:nil];
    dispatch_sync(self.queue, ^{ [self openAtPath:url.path]; });
    return self;
}

- (void)openAtPath:(NSString *)path {
    BOOL ok = [self tryOpen:path];
    int code = self.connection.lastCode;
    if (!ok && (code == SQLITE_NOTADB || code == SQLITE_CORRUPT)) {
        [self.connection closeHandle];
        NSString *kept = [self setAsideDamagedFile:path];
        if (kept) {
            ok = [self tryOpen:path];
            if (ok) self.problem = [NSString stringWithFormat:
                @"The library file was damaged, so a new one was started. The old one was kept as “%@”.", kept.lastPathComponent];
        }
    }
    if (!ok) {
        if (!self.problem) self.problem = self.connection.lastError ?: @"The library file could not be opened.";
        [self.connection closeHandle];
    }
    self.available = ok;
}

- (BOOL)tryOpen:(NSString *)path {
    DBConnection *c = self.connection;
    if (![c openPath:path]) return NO;
    NSArray<DBRow *> *v = [c query:@"PRAGMA user_version" args:nil];
    if (!v) return NO;
    NSArray<NSString *> *all = Migrations();
    NSUInteger have = [v.firstObject[@"user_version"] unsignedIntegerValue];
    if (have > all.count) {
        self.problem = @"The library file was made by a newer version of Pilnigs Mp3 Player.";
        return NO;
    }
    if (![c execute:@"PRAGMA journal_mode = WAL" args:nil]) return NO;
    if (![c execute:@"PRAGMA synchronous = NORMAL" args:nil]) return NO;
    if (![c execute:@"PRAGMA foreign_keys = ON" args:nil]) return NO;
    for (NSUInteger i = have; i < all.count; i++) {
        BOOL done = [c transaction:^BOOL{
            return [c runScript:all[i]] &&
                   [c runScript:[NSString stringWithFormat:@"PRAGMA user_version = %lu", (unsigned long)i + 1]];
        }];
        if (!done) return NO;
    }
    return YES;
}

// Renames the damaged file, so nothing is lost. Returns its new path, or nil.
- (NSString *)setAsideDamagedFile:(NSString *)path {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *kept = [NSString stringWithFormat:@"%@.damaged-%.0f", path, [NSDate date].timeIntervalSince1970];
    if (![fm moveItemAtPath:path toPath:kept error:nil]) return nil;
    for (NSString *suffix in @[@"-wal", @"-shm"]) {
        [fm moveItemAtPath:[path stringByAppendingString:suffix] toPath:[kept stringByAppendingString:suffix] error:nil];
    }
    return kept;
}

- (void)write:(void (^)(DBConnection *))block {
    if (!self.available) return;
    dispatch_async(self.queue, ^{ block(self.connection); });
}

- (id)sync:(id (^)(DBConnection *))block {
    if (!self.available) return nil;
    __block id result = nil;
    dispatch_sync(self.queue, ^{ result = block(self.connection); });
    return result;
}

- (void)close {
    self.available = NO;
    dispatch_sync(self.queue, ^{ [self.connection closeHandle]; });
}

@end
