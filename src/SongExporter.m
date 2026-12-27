#import "SongExporter.h"

@interface SongExporter ()
@property (strong) LibraryManager *library;
@property (strong) HistoryManager *history;
@end

@implementation SongExporter

- (instancetype)initWithLibrary:(LibraryManager *)library history:(HistoryManager *)history {
    self = [super init];
    if (!self) return nil;
    self.library = library;
    self.history = history;
    return self;
}

static NSString *Prefix(NSUInteger position, NSUInteger count) {
    int digits = MAX(3, (int)@(count).stringValue.length);
    return [NSString stringWithFormat:@"%0*lu - ", digits, (unsigned long)position + 1];
}

static NSString *NumberedName(Song *s, NSUInteger position, NSUInteger count) {
    NSString *name = s.url.lastPathComponent;
    // Only a number that the app itself added is removed, so "311 - Down.mp3" keeps its name.
    if (s.numberPrefix.length && [name hasPrefix:s.numberPrefix]) name = [name substringFromIndex:s.numberPrefix.length];
    return [Prefix(position, count) stringByAppendingString:name];
}

+ (NSArray<NSString *> *)numberedNamesFor:(NSArray<Song *> *)songs {
    NSMutableArray *names = [NSMutableArray array];
    for (NSUInteger n = 0; n < songs.count; n++) [names addObject:NumberedName(songs[n], n, songs.count)];
    return names;
}

// The same URL, or with " 2", " 3" ... if something is already there.
static NSURL *FreeURL(NSURL *folder, NSString *name) {
    NSURL *u = [folder URLByAppendingPathComponent:name];
    NSString *base = name.stringByDeletingPathExtension, *ext = name.pathExtension;
    for (int n = 2; [[NSFileManager defaultManager] fileExistsAtPath:u.path]; n++) {
        NSString *next = [NSString stringWithFormat:@"%@ %d", base, n];
        u = [folder URLByAppendingPathComponent:ext.length ? [next stringByAppendingPathExtension:ext] : next];
    }
    return u;
}

static NSString *Problem(NSURL *song, NSError *e) {
    return [NSString stringWithFormat:@"%@: %@", song.lastPathComponent, e.localizedDescription ?: @"unknown error"];
}

// ---------------------------------------------------------------- copy

- (void)copy:(NSArray<Song *> *)songs intoNewFolder:(NSString *)name in:(NSURL *)parent
    progress:(void (^)(NSUInteger))progress done:(void (^)(NSURL *, NSUInteger, NSArray<NSString *> *))done {
    name = [[name stringByReplacingOccurrencesOfString:@"/" withString:@"-"] stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    if ([name hasPrefix:@"."] || name.length == 0) name = [@"Playlist " stringByAppendingString:name]; // a dot would hide the folder
    NSURL *folder = [FreeURL(parent, name) URLByStandardizingPath];
    NSError *e = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:&e]) {
        done(folder, 0, @[Problem(folder, e)]);
        return;
    }
    NSArray<NSString *> *names = [SongExporter numberedNamesFor:songs];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<NSString *> *problems = [NSMutableArray array];
        __block NSUInteger copied = 0;
        for (NSUInteger n = 0; n < songs.count; n++) {
            NSURL *from = songs[n].url, *to = [folder URLByAppendingPathComponent:names[n]];
            NSError *err = nil;
            BOOL ok = [[NSFileManager defaultManager] copyItemAtURL:from toURL:to error:&err];
            if (ok) copied++;
            else [problems addObject:Problem(from, err)];
            dispatch_async(dispatch_get_main_queue(), ^{
                NSError *reason = ok ? nil : (err ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil]);
                [self.history record:HistoryCopy song:from destination:ok ? to : nil error:reason];
                if (ok) [self.library noteNumbered:to prefix:Prefix(n, songs.count)];
                progress(n + 1);
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(folder, copied, problems); });
    });
}

// ---------------------------------------------------------------- rename

- (NSDictionary<NSString *, NSURL *> *)renameInPlace:(NSArray<Song *> *)songs problems:(NSArray<NSString *> **)problems {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary<NSString *, NSURL *> *moved = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *bad = [NSMutableArray array];

    // A song that is in the list twice gets its first number.
    NSMutableArray<Song *> *left = [NSMutableArray array];
    NSMutableArray<NSNumber *> *numbers = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSUInteger n = 0; n < songs.count; n++) {
        if ([seen containsObject:songs[n].url.path]) continue;
        [seen addObject:songs[n].url.path];
        [left addObject:songs[n]];
        [numbers addObject:@(n)];
    }

    // Two songs with the same name in one folder can swap numbers, so a name may be taken for a while:
    // rename what is possible first. Whatever is still blocked gets a free name.
    BOOL force = NO;
    while (left.count) {
        BOOL progress = NO;
        for (NSUInteger k = 0; k < left.count; ) {
            Song *s = left[k];
            NSUInteger n = numbers[k].unsignedIntegerValue;
            NSURL *from = s.url, *dir = from.URLByDeletingLastPathComponent;
            NSString *name = NumberedName(s, n, songs.count);
            NSURL *to = [dir URLByAppendingPathComponent:name];
            BOOL same = [to.path isEqualToString:from.path];
            if (!same && [fm fileExistsAtPath:to.path]) {
                if (!force) { k++; continue; }
                to = FreeURL(dir, name);
            }
            if (!same) {
                NSError *e = nil;
                BOOL ok = [fm moveItemAtURL:from toURL:to error:&e];
                if (!ok && !e) e = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
                if (ok) {
                    [self.library noteMoved:from to:to prefix:Prefix(n, songs.count)];
                    moved[from.path] = to;
                } else {
                    [bad addObject:Problem(from, e)];
                }
                [self.history record:HistoryRename song:ok ? to : from from:from destination:ok ? to : nil error:ok ? nil : e];
            }
            [left removeObjectAtIndex:k];
            [numbers removeObjectAtIndex:k];
            progress = YES;
            force = NO;
        }
        if (!progress) force = YES;
    }
    if (problems) *problems = bad;
    return moved;
}

@end
