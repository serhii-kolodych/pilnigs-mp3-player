#import "DestinationManager.h"

NSNotificationName const DestinationsDidChangeNotification = @"DestinationsDidChange";
static NSString *const kAutoPlayNextKey = @"sortAutoPlayNext";

@implementation SortDestination

- (id)copyWithZone:(NSZone *)zone {
    SortDestination *d = [SortDestination new];
    d.slot = self.slot;
    d.name = self.name;
    d.action = self.action;
    d.folderPath = self.folderPath;
    d.playlistID = self.playlistID;
    d.category = self.category;
    return d;
}

- (NSString *)keyLabel { return [NSString stringWithFormat:@"%ld", (long)self.slot]; }

- (NSString *)actionString {
    switch (self.action) {
        case DestinationActionCopy:     return @"copy";
        case DestinationActionPlaylist: return @"playlist";
        default:                        return @"move";
    }
}

- (NSString *)categoryString {
    switch (self.category) {
        case DestinationCategoryEditing:  return @"editing";
        case DestinationCategoryRejected: return @"rejected";
        default:                          return @"kept";
    }
}

+ (DestinationAction)actionFromString:(NSString *)s {
    if ([s isEqualToString:@"copy"]) return DestinationActionCopy;
    if ([s isEqualToString:@"playlist"]) return DestinationActionPlaylist;
    return DestinationActionMove;
}

+ (DestinationCategory)categoryFromString:(NSString *)s {
    if ([s isEqualToString:@"editing"]) return DestinationCategoryEditing;
    if ([s isEqualToString:@"rejected"]) return DestinationCategoryRejected;
    return DestinationCategoryKept;
}

@end

@interface DestinationManager ()
@property (strong) Database *db;
@property (strong) NSMutableDictionary<NSNumber *, SortDestination *> *cache;
@end

@implementation DestinationManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    self.cache = [NSMutableDictionary dictionary];
    _autoPlayNext = [[NSUserDefaults standardUserDefaults] boolForKey:kAutoPlayNextKey];
    [self loadOrSeed];
    return self;
}

+ (NSArray<SortDestination *> *)defaultDestinations {
    NSArray *defs = @[
        @[@1, @"Favourites",    @(DestinationCategoryKept)],
        @[@2, @"Gym",           @(DestinationCategoryKept)],
        @[@3, @"Car",           @(DestinationCategoryKept)],
        @[@4, @"Relax",         @(DestinationCategoryKept)],
        @[@5, @"Party",         @(DestinationCategoryKept)],
        @[@6, @"Needs Editing", @(DestinationCategoryEditing)],
        @[@7, @"Custom 7",      @(DestinationCategoryKept)],
        @[@8, @"Custom 8",      @(DestinationCategoryKept)],
        @[@9, @"Custom 9",      @(DestinationCategoryKept)],
        @[@0, @"Rejected",      @(DestinationCategoryRejected)],
    ];
    NSMutableArray<SortDestination *> *list = [NSMutableArray arrayWithCapacity:defs.count];
    for (NSArray *row in defs) {
        SortDestination *d = [SortDestination new];
        d.slot = [row[0] integerValue];
        d.name = row[1];
        d.action = DestinationActionMove;
        d.category = [row[2] integerValue];
        [list addObject:d];
    }
    return list;
}

- (void)loadOrSeed {
    for (SortDestination *d in [DestinationManager defaultDestinations]) {
        self.cache[@(d.slot)] = d;
    }
    if (!self.db.available) return;

    NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT slot, name, action, folder_path, playlist_id, category FROM destinations" args:nil];
    }];

    if (rows.count == 0) {
        NSNumber *now = @([NSDate date].timeIntervalSince1970);
        NSArray<SortDestination *> *defaults = [DestinationManager defaultDestinations];
        [self.db sync:^id(DBConnection *db) {
            [db transaction:^BOOL{
                for (SortDestination *d in defaults) {
                    if (![db execute:@"INSERT OR IGNORE INTO destinations (slot, name, action, folder_path, playlist_id, category, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
                                args:@[@(d.slot), d.name, d.actionString, NSNull.null, NSNull.null, d.categoryString, now]]) return NO;
                }
                return YES;
            }];
            return nil;
        }];
        return;
    }

    for (DBRow *r in rows) {
        NSInteger slot = [r[@"slot"] integerValue];
        if (slot < 0 || slot > 9) continue;
        SortDestination *d = [SortDestination new];
        d.slot = slot;
        d.name = [r[@"name"] length] ? r[@"name"] : self.cache[@(slot)].name;
        d.action = [SortDestination actionFromString:r[@"action"]];
        d.folderPath = [r[@"folder_path"] length] ? r[@"folder_path"] : nil;
        d.playlistID = r[@"playlist_id"];
        d.category = [SortDestination categoryFromString:r[@"category"]];
        self.cache[@(slot)] = d;
    }
}

- (NSArray<SortDestination *> *)allDestinations {
    NSMutableArray<SortDestination *> *out = [NSMutableArray arrayWithCapacity:10];
    for (NSInteger s = 1; s <= 9; s++) {
        SortDestination *d = self.cache[@(s)];
        if (d) [out addObject:[d copy]];
    }
    if (self.cache[@0]) [out addObject:[self.cache[@0] copy]];
    return out;
}

- (SortDestination *)destinationForSlot:(NSInteger)slot {
    return [self.cache[@(slot)] copy];
}

- (BOOL)saveDestination:(SortDestination *)destination {
    if (!destination || destination.slot < 0 || destination.slot > 9) return NO;
    SortDestination *copy = [destination copy];
    NSString *trimmed = [copy.name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    copy.name = trimmed.length ? trimmed : (copy.slot == 0 ? @"Rejected" : [NSString stringWithFormat:@"Slot %ld", (long)copy.slot]);
    if (copy.folderPath.length == 0) copy.folderPath = nil;
    self.cache[@(copy.slot)] = copy;

    BOOL ok = YES;
    if (self.db.available) {
        NSNumber *now = @([NSDate date].timeIntervalSince1970);
        ok = [[self.db sync:^id(DBConnection *db) {
            return @([db execute:@"INSERT OR REPLACE INTO destinations (slot, name, action, folder_path, playlist_id, category, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
                            args:@[@(copy.slot), copy.name, copy.actionString,
                                   copy.folderPath ?: NSNull.null,
                                   copy.playlistID ?: NSNull.null,
                                   copy.categoryString, now]]);
        }] boolValue];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:DestinationsDidChangeNotification object:self];
    return ok;
}

- (NSURL *)resolvedFolderFor:(SortDestination *)destination sourceFolder:(NSURL *)sourceFolder {
    if (!destination) return nil;
    if (destination.folderPath.length > 0) {
        return [NSURL fileURLWithPath:destination.folderPath isDirectory:YES].URLByStandardizingPath;
    }
    if (destination.slot == 0) {
        if (sourceFolder) {
            return [sourceFolder URLByAppendingPathComponent:@"Rejected" isDirectory:YES].URLByStandardizingPath;
        }
        NSString *fallback = [NSHomeDirectory() stringByAppendingPathComponent:@"Music/Easy Player Rejected"];
        return [NSURL fileURLWithPath:fallback isDirectory:YES].URLByStandardizingPath;
    }
    return nil;
}

- (NSArray<NSURL *> *)excludedFoldersForSource:(NSURL *)sourceFolder {
    NSMutableArray<NSURL *> *folders = [NSMutableArray array];
    for (NSNumber *key in self.cache) {
        SortDestination *d = self.cache[key];
        if (d.action == DestinationActionPlaylist) continue;
        NSURL *u = [self resolvedFolderFor:d sourceFolder:sourceFolder];
        if (u) [folders addObject:u];
    }
    return folders;
}

- (void)setAutoPlayNext:(BOOL)autoPlayNext {
    _autoPlayNext = autoPlayNext;
    [[NSUserDefaults standardUserDefaults] setBool:autoPlayNext forKey:kAutoPlayNextKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:DestinationsDidChangeNotification object:self];
}

@end
