#import "LibraryManager.h"
#import <AVFoundation/AVFoundation.h>

NSNotificationName const LibraryDidChangeNotification = @"LibraryDidChange";

@interface TrackRef ()
@property (copy, readwrite) NSString *volumeID, *relPath, *path;
@end
@implementation TrackRef
@end

static NSCache<NSString *, id> *ArtworkCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 400;
    });
    return cache;
}

@interface LibraryManager ()
@property (strong) Database *db;
@property (strong) NSMutableDictionary<NSString *, NSString *> *volumeIDs;
@property BOOL readingTags, readTagsAgain; // main thread only
@end

@implementation LibraryManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    self.volumeIDs = [NSMutableDictionary dictionary];
    return self;
}

// ---------------------------------------------------------------- scanning

+ (NSArray<NSString *> *)audioExtensions {
    return @[@"mp3", @"m4a", @"m4b", @"aac", @"wav", @"aif", @"aiff", @"caf", @"flac"];
}

- (NSArray<NSURL *> *)scanFolder:(NSURL *)root {
    return [self scanFolder:root excludingFolders:nil];
}

static NSString *NormalizedFolderPath(NSURL *url) {
    NSString *p = url.URLByResolvingSymlinksInPath.URLByStandardizingPath.path ?: url.URLByStandardizingPath.path;
    while (p.length > 1 && [p hasSuffix:@"/"]) p = [p substringToIndex:p.length - 1];
    return p;
}

- (NSArray<NSURL *> *)scanFolder:(NSURL *)root excludingFolders:(NSArray<NSURL *> *)excluded {
    NSArray *exts = [LibraryManager audioExtensions];
    NSMutableSet<NSString *> *skipPaths = [NSMutableSet set];
    NSString *rootNorm = NormalizedFolderPath(root);
    for (NSURL *ex in excluded) {
        NSString *p = NormalizedFolderPath(ex);
        if (p.length && ![p isEqualToString:rootNorm]) [skipPaths addObject:p];
    }

    NSMutableArray<NSURL *> *found = [NSMutableArray array];
    NSDirectoryEnumerator *en = [[NSFileManager defaultManager]
        enumeratorAtURL:root
        includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLIsDirectoryKey]
        options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
        errorHandler:^BOOL(NSURL *u, NSError *e) { return YES; }];
    for (NSURL *u in en) {
        NSNumber *isDir = nil;
        [u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (isDir.boolValue) {
            if (skipPaths.count && [skipPaths containsObject:NormalizedFolderPath(u)]) {
                [en skipDescendants];
            }
            continue;
        }
        NSNumber *isFile = nil;
        [u getResourceValue:&isFile forKey:NSURLIsRegularFileKey error:nil];
        if (!isFile.boolValue) continue;
        if ([u.lastPathComponent hasPrefix:@"._"]) continue;
        if ([exts containsObject:u.pathExtension.lowercaseString]) [found addObject:u.URLByStandardizingPath];
    }
    NSString *base = root.URLByStandardizingPath.path;
    [found sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        NSArray *pa = [[a.path substringFromIndex:MIN(base.length, a.path.length)] pathComponents];
        NSArray *pb = [[b.path substringFromIndex:MIN(base.length, b.path.length)] pathComponents];
        NSUInteger n = MIN(pa.count, pb.count);
        for (NSUInteger i = 0; i < n; i++) {
            BOOL lastA = (i == pa.count - 1), lastB = (i == pb.count - 1);
            if (lastA != lastB) return lastA ? NSOrderedAscending : NSOrderedDescending;
            NSComparisonResult r = [pa[i] localizedStandardCompare:pb[i]];
            if (r != NSOrderedSame) return r;
        }
        return pa.count < pb.count ? NSOrderedAscending : (pa.count > pb.count ? NSOrderedDescending : NSOrderedSame);
    }];

    NSString *mount = [LibraryManager mountForPath:base];
    if (mount) [self.volumeIDs removeObjectForKey:mount];
    [self saveTracks:found];
    return found;
}

- (void)saveTracks:(NSArray<NSURL *> *)urls {
    if (!self.db.available || urls.count == 0) return;
    NSMutableArray<TrackRef *> *refs = [NSMutableArray arrayWithCapacity:urls.count];
    for (NSURL *u in urls) [refs addObject:[self refForURL:u]];
    Database *database = self.db;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableArray<NSArray *> *rows = [NSMutableArray arrayWithCapacity:refs.count];
        for (TrackRef *r in refs) {
            NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:r.path error:nil];
            NSDate *modified = a.fileModificationDate;
            [rows addObject:@[a ? @(a.fileSize) : NSNull.null,
                              modified ? @(modified.timeIntervalSince1970) : NSNull.null,
                              r.path, r.volumeID, r.relPath]];
        }
        [database write:^(DBConnection *db) {
            [db transaction:^BOOL{
                NSNumber *now = @([NSDate date].timeIntervalSince1970);
                for (NSArray *r in rows) {
                    if (![db execute:@"INSERT OR IGNORE INTO tracks (volume_id, rel_path, last_path, added_at) VALUES (?, ?, ?, ?)"
                                args:@[r[3], r[4], r[2], now]]) return NO;
                    if (![db execute:@"UPDATE tracks SET file_size = ?, modified_at = ?, last_path = ? WHERE volume_id = ? AND rel_path = ?"
                                args:r]) return NO;
                }
                return YES;
            }];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self changed];
                [self readNewTags];
            });
        }];
    });
}

- (void)changed {
    [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:self];
}

- (void)refreshLibrary {
    [self.volumeIDs removeAllObjects];
    [self readNewTags];
    [self changed];
}

- (NSArray<NSNumber *> *)trackIDsForFiles:(NSArray<NSURL *> *)urls {
    NSMutableArray<NSURL *> *files = [NSMutableArray array], *single = [NSMutableArray array];
    for (NSURL *given in urls) {
        NSURL *u = given.filePathURL.URLByStandardizingPath;
        BOOL isDir = NO;
        if (!u || ![[NSFileManager defaultManager] fileExistsAtPath:u.path isDirectory:&isDir]) continue;
        if (isDir) {
            [files addObjectsFromArray:[self scanFolder:u]];
        } else if ([[LibraryManager audioExtensions] containsObject:u.pathExtension.lowercaseString]) {
            [files addObject:u];
            [single addObject:u];
        }
    }
    NSMutableArray<TrackRef *> *refs = [NSMutableArray array];
    for (NSURL *u in files) [refs addObject:[self refForURL:u]];
    __block NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    [self.db sync:^id(DBConnection *db) {
        [db transaction:^BOOL{
            for (TrackRef *r in refs) {
                NSNumber *tid = [LibraryManager trackIDForRef:r in:db];
                if (!tid) { [ids removeAllObjects]; return NO; }
                [ids addObject:tid];
            }
            return YES;
        }];
        return nil;
    }];
    [self saveTracks:single];
    return ids;
}

// ---------------------------------------------------------------- reading songs

static Song *SongFromRow(DBRow *r) {
    Song *s = [Song new];
    s.trackID = r[@"id"];
    s.url = [NSURL fileURLWithPath:r[@"last_path"] ?: @"/" isDirectory:NO];
    s.title = [r[@"title"] length] ? r[@"title"] : s.url.lastPathComponent.stringByDeletingPathExtension;
    s.artist = r[@"artist"] ?: @"";
    s.album = r[@"album"] ?: @"";
    s.genre = r[@"genre"] ?: @"";
    s.year = [r[@"year"] integerValue];
    s.trackNumber = [r[@"track_number"] integerValue];
    s.comments = r[@"comments"] ?: @"";
    s.duration = [r[@"duration"] doubleValue];
    s.bitrate = [r[@"bitrate"] integerValue];
    s.bpm = [r[@"bpm"] floatValue];
    s.musicalKey = r[@"musical_key"] ?: @"";
    s.rating = [r[@"rating"] integerValue];
    s.favourite = [r[@"favourite"] boolValue];
    s.needsEditing = [r[@"needs_editing"] boolValue];
    s.hasArtwork = [r[@"has_artwork"] boolValue];
    s.fingerprint = r[@"fingerprint"] ?: @"";
    s.sha256 = r[@"content_sha256"] ?: @"";
    s.size = [r[@"file_size"] longLongValue];
    s.fileDate = [r[@"modified_at"] doubleValue];
    s.addedAt = [r[@"added_at"] doubleValue];
    s.lastPlayedAt = [r[@"last_played_at"] doubleValue];
    s.plays = [r[@"play_count"] integerValue];
    s.numberPrefix = r[@"number_prefix"];
    s.exists = [[NSFileManager defaultManager] fileExistsAtPath:s.url.path];
    return s;
}

- (void)loadSongs:(NSNumber *)playlistID done:(void (^)(NSArray<Song *> *))done {
    if (!self.db.available) { done(@[]); return; }
    [self.db write:^(DBConnection *db) {
        NSArray<DBRow *> *rows = playlistID
            ? [db query:@"SELECT t.* FROM playlist_items p JOIN tracks t ON t.id = p.track_id WHERE p.playlist_id = ? ORDER BY p.position" args:@[playlistID]]
            : [db query:@"SELECT * FROM tracks WHERE modified_at IS NOT NULL ORDER BY last_path" args:nil];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<Song *> *songs = [NSMutableArray arrayWithCapacity:rows.count];
            for (DBRow *r in rows) {
                Song *s = SongFromRow(r);
                if (s.exists || playlistID) [songs addObject:s];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ done(songs); });
        });
    }];
}

- (NSArray<Song *> *)allExistingSongsSync {
    if (!self.db.available) return @[];
    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT * FROM tracks WHERE modified_at IS NOT NULL ORDER BY last_path" args:nil];
    }];
    NSMutableArray<Song *> *songs = [NSMutableArray arrayWithCapacity:rows.count];
    for (DBRow *r in rows) {
        Song *s = SongFromRow(r);
        if (s.exists) [songs addObject:s];
    }
    return songs;
}

// ---------------------------------------------------------------- tags & artwork

static id OrNull(id value) { return value ?: NSNull.null; }

+ (NSImage *)artworkForURL:(NSURL *)url {
    if (!url.path.length) return nil;
    id cached = [ArtworkCache() objectForKey:url.path];
    if (cached == NSNull.null) return nil;
    if ([cached isKindOfClass:[NSImage class]]) return (NSImage *)cached;

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    NSImage *img = nil;
    for (AVMetadataItem *m in asset.commonMetadata) {
        if ([m.commonKey isEqualToString:AVMetadataCommonKeyArtwork]) {
            NSData *data = m.dataValue;
            if (!data && [m.value isKindOfClass:[NSDictionary class]]) {
                data = ((NSDictionary *)m.value)[@"data"];
            }
            if (data.length > 0) {
                img = [[NSImage alloc] initWithData:data];
                if (img) break;
            }
        }
    }
    [ArtworkCache() setObject:(img ?: (id)NSNull.null) forKey:url.path];
    return img;
}

+ (void)invalidateArtworkCacheForURL:(NSURL *)url {
    if (url.path.length) [ArtworkCache() removeObjectForKey:url.path];
}

- (void)readNewTags {
    if (!self.db.available) return;
    if (self.readingTags) { self.readTagsAgain = YES; return; }
    self.readingTags = YES;
    Database *database = self.db;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSNumber *last = @0;
        NSDate *told = [NSDate date];
        BOOL news = NO;
        while (YES) {
            NSArray<DBRow *> *rows = [database sync:^id(DBConnection *db) {
                return [db query:@"SELECT id, last_path, modified_at, file_size FROM tracks WHERE id > ? AND tags_modified IS NOT modified_at ORDER BY id LIMIT 40" args:@[last]];
            }];
            if (rows.count == 0) break;
            last = rows.lastObject[@"id"];
            NSMutableArray<NSArray *> *found = [NSMutableArray array];
            for (DBRow *r in rows) {
                @autoreleasepool {
                    NSString *path = r[@"last_path"];
                    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
                    NSURL *url = [NSURL fileURLWithPath:path];
                    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
                    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
                    BOOL hasArt = NO;
                    for (AVMetadataItem *m in asset.commonMetadata) {
                        if ([m.commonKey isEqualToString:AVMetadataCommonKeyArtwork]) {
                            NSData *data = m.dataValue;
                            if (!data && [m.value isKindOfClass:[NSDictionary class]]) data = ((NSDictionary *)m.value)[@"data"];
                            if (data.length > 0) hasArt = YES;
                            continue;
                        }
                        NSString *text = [m.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                        if (m.commonKey && text.length && !tags[m.commonKey]) tags[m.commonKey] = text;
                    }
                    // Extract year, genre, track number, comments from format-specific metadata if needed
                    NSNumber *yearNum = nil;
                    NSNumber *trackNum = nil;
                    NSString *commentStr = nil;
                    if (tags[AVMetadataCommonKeyCreationDate]) {
                        NSString *ds = tags[AVMetadataCommonKeyCreationDate];
                        if (ds.length >= 4) {
                            NSInteger y = [[ds substringToIndex:4] integerValue];
                            if (y >= 1900 && y <= 2100) yearNum = @(y);
                        }
                    }
                    for (AVMetadataItem *m in asset.metadata) {
                        NSString *keyStr = [m.key isKindOfClass:[NSString class]] ? (NSString *)m.key : [m.key description];
                        if (!commentStr && ([keyStr isEqualToString:@"COMM"] || [keyStr containsString:@"cmt"])) {
                            NSString *t = [m.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                            if (t.length) commentStr = t;
                        }
                        if (!trackNum && ([keyStr isEqualToString:@"TRCK"] || [keyStr containsString:@"trkn"])) {
                            NSString *t = m.stringValue;
                            if (t.length) {
                                NSInteger tn = [t integerValue];
                                if (tn > 0) trackNum = @(tn);
                            }
                        }
                        if (!yearNum && ([keyStr isEqualToString:@"TYER"] || [keyStr isEqualToString:@"TDRC"] || [keyStr containsString:@"day"])) {
                            NSString *t = m.stringValue;
                            if (t.length >= 4) {
                                NSInteger y = [[t substringToIndex:4] integerValue];
                                if (y >= 1900 && y <= 2100) yearNum = @(y);
                            }
                        }
                    }

                    double seconds = CMTimeGetSeconds(asset.duration);
                    NSInteger bitrateKbps = 0;
                    AVAssetTrack *audioTrack = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
                    if (audioTrack && audioTrack.estimatedDataRate > 0) {
                        bitrateKbps = (NSInteger)llround(audioTrack.estimatedDataRate / 1000.0);
                    } else if (isfinite(seconds) && seconds > 0.5 && [r[@"file_size"] longLongValue] > 0) {
                        bitrateKbps = (NSInteger)llround(([r[@"file_size"] doubleValue] * 8.0) / (seconds * 1000.0));
                    }

                    [found addObject:@[
                        OrNull(tags[AVMetadataCommonKeyTitle]),
                        OrNull(tags[AVMetadataCommonKeyArtist]),
                        OrNull(tags[AVMetadataCommonKeyAlbumName]),
                        OrNull(tags[AVMetadataCommonKeyType]),
                        OrNull(yearNum),
                        OrNull(trackNum),
                        OrNull(commentStr),
                        bitrateKbps > 0 ? @(bitrateKbps) : NSNull.null,
                        @(hasArt ? 1 : 0),
                        isfinite(seconds) && seconds > 0 ? @(seconds) : NSNull.null,
                        OrNull(r[@"modified_at"]),
                        r[@"id"]
                    ]];
                }
            }
            if (found.count == 0) continue;
            news = YES;
            [database sync:^id(DBConnection *db) {
                [db transaction:^BOOL{
                    for (NSArray *f in found) {
                        if (![db execute:@"UPDATE tracks SET title = COALESCE(?, title), artist = COALESCE(?, artist), album = COALESCE(?, album), genre = COALESCE(?, genre), year = COALESCE(?, year), track_number = COALESCE(?, track_number), comments = COALESCE(?, comments), bitrate = ?, has_artwork = ?, duration = ?, tags_modified = ? WHERE id = ?" args:f]) return NO;
                    }
                    return YES;
                }];
                return nil;
            }];
            if (-told.timeIntervalSinceNow > 3) {
                told = [NSDate date];
                news = NO;
                dispatch_async(dispatch_get_main_queue(), ^{ [self changed]; });
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.readingTags = NO;
            if (news) [self changed];
            if (self.readTagsAgain) { self.readTagsAgain = NO; [self readNewTags]; }
        });
    });
}

// ---------------------------------------------------------------- renamed files & updates

- (void)noteMoved:(NSURL *)from to:(NSURL *)to prefix:(NSString *)prefix {
    TrackRef *old = [self refForURL:from], *new = [self refForURL:to];
    [self.db write:^(DBConnection *db) {
        [db transaction:^BOOL{
            NSNumber *tid = [LibraryManager trackIDForRef:old in:db];
            if (!tid) return NO;
            return [db execute:@"UPDATE tracks SET rel_path = rel_path || '#gone-' || id, last_path = last_path || '#gone-' || id WHERE volume_id = ? AND rel_path = ? AND id <> ?"
                          args:@[new.volumeID, new.relPath, tid]] &&
                   [db execute:@"UPDATE tracks SET volume_id = ?, rel_path = ?, last_path = ?, number_prefix = ? WHERE id = ?"
                          args:@[new.volumeID, new.relPath, new.path, OrNull(prefix), tid]];
        }];
    }];
}

- (void)noteMoved:(NSURL *)from to:(NSURL *)to {
    TrackRef *old = [self refForURL:from], *new = [self refForURL:to];
    [self.db write:^(DBConnection *db) {
        [db transaction:^BOOL{
            NSNumber *tid = [LibraryManager trackIDForRef:old in:db];
            if (!tid) return NO;
            return [db execute:@"UPDATE tracks SET rel_path = rel_path || '#gone-' || id, last_path = last_path || '#gone-' || id WHERE volume_id = ? AND rel_path = ? AND id <> ?"
                          args:@[new.volumeID, new.relPath, tid]] &&
                   [db execute:@"UPDATE tracks SET volume_id = ?, rel_path = ?, last_path = ? WHERE id = ?"
                          args:@[new.volumeID, new.relPath, new.path, tid]];
        }];
    }];
}

- (void)noteNumbered:(NSURL *)url prefix:(NSString *)prefix {
    TrackRef *ref = [self refForURL:url];
    [self.db write:^(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (tid) [db execute:@"UPDATE tracks SET number_prefix = ? WHERE id = ?" args:@[prefix, tid]];
    }];
}

- (BOOL)isFavourite:(NSURL *)url {
    if (!url || !self.db.available) return NO;
    TrackRef *ref = [self refForURL:url];
    NSNumber *val = [self.db sync:^id(DBConnection *db) {
        DBRow *row = [db query:@"SELECT favourite FROM tracks WHERE volume_id = ? AND rel_path = ?"
                          args:@[ref.volumeID, ref.relPath]].firstObject;
        return row[@"favourite"];
    }];
    return val.boolValue;
}

- (BOOL)setFavourite:(BOOL)favourite forURL:(NSURL *)url {
    if (!url || !self.db.available) return NO;
    TrackRef *ref = [self refForURL:url];
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return @NO;
        return @([db execute:@"UPDATE tracks SET favourite = ? WHERE id = ?" args:@[favourite ? @1 : @0, tid]]);
    }] boolValue];
    if (ok) [self changed];
    return ok;
}

- (BOOL)setRating:(NSInteger)rating forTrackID:(NSNumber *)trackID {
    if (!trackID || !self.db.available) return NO;
    NSInteger clamped = MAX(0, MIN(5, rating));
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        return @([db execute:@"UPDATE tracks SET rating = ? WHERE id = ?" args:@[@(clamped), trackID]]);
    }] boolValue];
    if (ok) [self changed];
    return ok;
}

- (BOOL)setNeedsEditing:(BOOL)needsEditing forURL:(NSURL *)url {
    if (!url || !self.db.available) return NO;
    TrackRef *ref = [self refForURL:url];
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return @NO;
        return @([db execute:@"UPDATE tracks SET needs_editing = ? WHERE id = ?" args:@[needsEditing ? @1 : @0, tid]]);
    }] boolValue];
    if (ok) [self changed];
    return ok;
}

- (BOOL)updateMetadataForTrackID:(NSNumber *)trackID
                           title:(NSString *)title
                          artist:(NSString *)artist
                           album:(NSString *)album
                           genre:(NSString *)genre
                            year:(NSNumber *)year
                     trackNumber:(NSNumber *)trackNumber
                        comments:(NSString *)comments
                             bpm:(NSNumber *)bpm
                          rating:(NSNumber *)rating
                      hasArtwork:(NSNumber *)hasArtwork {
    if (!trackID || !self.db.available) return NO;
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        NSMutableArray<NSString *> *sets = [NSMutableArray array];
        NSMutableArray *args = [NSMutableArray array];
        if (title)       { [sets addObject:@"title = ?"];        [args addObject:title]; }
        if (artist)      { [sets addObject:@"artist = ?"];       [args addObject:artist]; }
        if (album)       { [sets addObject:@"album = ?"];        [args addObject:album]; }
        if (genre)       { [sets addObject:@"genre = ?"];        [args addObject:genre]; }
        if (year)        { [sets addObject:@"year = ?"];         [args addObject:year]; }
        if (trackNumber) { [sets addObject:@"track_number = ?"]; [args addObject:trackNumber]; }
        if (comments)    { [sets addObject:@"comments = ?"];     [args addObject:comments]; }
        if (bpm)         { [sets addObject:@"bpm = ?"];          [args addObject:bpm]; }
        if (rating)      { [sets addObject:@"rating = ?"];       [args addObject:@(MAX(0, MIN(5, rating.integerValue)))]; }
        if (hasArtwork)  { [sets addObject:@"has_artwork = ?"];  [args addObject:hasArtwork]; }
        if (sets.count == 0) return @YES;
        [args addObject:trackID];
        NSString *sql = [NSString stringWithFormat:@"UPDATE tracks SET %@ WHERE id = ?", [sets componentsJoinedByString:@", "]];
        return @([db execute:sql args:args]);
    }] boolValue];
    if (ok) [self changed];
    return ok;
}

- (BOOL)saveAnalysis:(AudioAnalysisResult *)result forURL:(NSURL *)url {
    if (!result || !url || !self.db.available) return NO;
    TrackRef *ref = [self refForURL:url];
    BOOL ok = [[self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return @NO;
        return @([db execute:@"UPDATE tracks SET bpm = ?, musical_key = ?, fingerprint = ?, content_sha256 = ?, loudness_db = COALESCE(loudness_db, ?) WHERE id = ?"
                        args:@[result.bpm > 0 ? @(result.bpm) : NSNull.null,
                               result.musicalKey.length ? result.musicalKey : NSNull.null,
                               result.fingerprint.length ? result.fingerprint : NSNull.null,
                               result.sha256.length ? result.sha256 : NSNull.null,
                               @(result.rmsDB),
                               tid]]);
    }] boolValue];
    if (ok) dispatch_async(dispatch_get_main_queue(), ^{ [self changed]; });
    return ok;
}

// ---------------------------------------------------------------- recognising songs

+ (NSString *)mountForPath:(NSString *)path {
    NSArray<NSString *> *parts = path.pathComponents;
    if (parts.count < 3 || ![parts[1] isEqualToString:@"Volumes"]) return nil;
    return [@"/Volumes" stringByAppendingPathComponent:parts[2]];
}

- (TrackRef *)refForURL:(NSURL *)url {
    TrackRef *r = [TrackRef new];
    r.path = url.path;
    r.volumeID = @"";
    r.relPath = r.path;
    NSString *mount = [LibraryManager mountForPath:r.path];
    if (!mount) return r;

    NSString *vid = self.volumeIDs[mount];
    if (!vid) {
        [[NSURL fileURLWithPath:mount isDirectory:YES] getResourceValue:&vid forKey:NSURLVolumeUUIDStringKey error:nil];
        if (!vid) vid = [@"name:" stringByAppendingString:mount.lastPathComponent];
        self.volumeIDs[mount] = vid;
    }
    r.volumeID = vid;
    r.relPath = [r.path substringFromIndex:mount.length];
    return r;
}

+ (NSNumber *)trackIDForRef:(TrackRef *)ref in:(DBConnection *)db {
    [db execute:@"INSERT OR IGNORE INTO tracks (volume_id, rel_path, last_path, added_at) VALUES (?, ?, ?, ?)"
           args:@[ref.volumeID, ref.relPath, ref.path, @([NSDate date].timeIntervalSince1970)]];
    return [db query:@"SELECT id FROM tracks WHERE volume_id = ? AND rel_path = ?"
                args:@[ref.volumeID, ref.relPath]].firstObject[@"id"];
}

- (void)notePlayed:(NSURL *)url {
    TrackRef *ref = [self refForURL:url];
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    [self.db write:^(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (tid) [db execute:@"UPDATE tracks SET play_count = play_count + 1, last_played_at = ? WHERE id = ?" args:@[now, tid]];
    }];
}

@end
