#import "FileOrganizer.h"

@interface FileOrganizer ()
@property (strong) HistoryManager *history;
@end

@implementation FileOrganizer

- (instancetype)initWithHistory:(HistoryManager *)history {
    self = [super init];
    if (!self) return nil;
    self.history = history;
    return self;
}

// Returns a free URL in folder, adding " (2)", " (3)" ... when a file with that name already exists.
+ (NSURL *)uniqueURLForName:(NSString *)name inFolder:(NSURL *)folder renamed:(BOOL *)renamed {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *candidate = [folder URLByAppendingPathComponent:name];
    if (![fm fileExistsAtPath:candidate.path]) {
        if (renamed) *renamed = NO;
        return candidate;
    }
    NSString *base = name.stringByDeletingPathExtension;
    NSString *ext = name.pathExtension;
    for (NSInteger n = 2; n < 10000; n++) {
        NSString *next = [NSString stringWithFormat:@"%@ (%ld)", base, (long)n];
        NSString *full = ext.length ? [next stringByAppendingPathExtension:ext] : next;
        candidate = [folder URLByAppendingPathComponent:full];
        if (![fm fileExistsAtPath:candidate.path]) {
            if (renamed) *renamed = YES;
            return candidate;
        }
    }
    if (renamed) *renamed = YES;
    return candidate;
}

// Logs the result and passes the error on. Failures without a reason still count as failures.
- (BOOL)finish:(NSString *)action song:(NSURL *)song from:(NSURL *)source destination:(NSURL *)destination
       details:(NSDictionary *)details ok:(BOOL)ok reason:(NSError *)reason error:(NSError **)error {
    if (!ok && !reason) reason = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
    [self.history record:action song:song from:source destination:ok ? destination : nil details:details error:ok ? nil : reason];
    if (!ok && error) *error = reason;
    return ok;
}

- (BOOL)moveAction:(NSString *)action song:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
      resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *e = nil;
    NSURL *stdSong = song.URLByStandardizingPath;
    NSURL *stdFolder = folder.URLByStandardizingPath;

    if (![fm createDirectoryAtURL:stdFolder withIntermediateDirectories:YES attributes:nil error:&e]) {
        return [self finish:action song:stdSong from:stdSong destination:nil details:details ok:NO reason:e error:error];
    }

    // Check if the file is already in this exact folder.
    if ([stdSong.URLByDeletingLastPathComponent.path isEqualToString:stdFolder.path]) {
        e = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteFileExistsError
                            userInfo:@{NSLocalizedDescriptionKey: @"The song is already in that folder."}];
        return [self finish:action song:stdSong from:stdSong destination:nil details:details ok:NO reason:e error:error];
    }

    BOOL didRename = NO;
    NSURL *target = [FileOrganizer uniqueURLForName:stdSong.lastPathComponent inFolder:stdFolder renamed:&didRename];
    BOOL ok = [fm moveItemAtURL:stdSong toURL:target error:&e];

    NSMutableDictionary *d = details ? [details mutableCopy] : [NSMutableDictionary dictionary];
    if (ok && didRename) d[@"renamed"] = @YES;
    if (destURL) *destURL = ok ? target : nil;
    if (renamed) *renamed = ok && didRename;
    return [self finish:action song:ok ? target : stdSong from:stdSong destination:target details:d ok:ok reason:e error:error];
}

- (BOOL)move:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error {
    return [self moveAction:HistoryMove song:song toFolder:folder details:details resultingURL:destURL renamed:renamed error:error];
}

- (BOOL)reject:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
  resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error {
    return [self moveAction:HistoryReject song:song toFolder:folder details:details resultingURL:destURL renamed:renamed error:error];
}

- (BOOL)copy:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *e = nil;
    NSURL *stdSong = song.URLByStandardizingPath;
    NSURL *stdFolder = folder.URLByStandardizingPath;

    if (![fm createDirectoryAtURL:stdFolder withIntermediateDirectories:YES attributes:nil error:&e]) {
        return [self finish:HistoryCopy song:stdSong from:stdSong destination:nil details:details ok:NO reason:e error:error];
    }

    BOOL didRename = NO;
    NSURL *target = [FileOrganizer uniqueURLForName:stdSong.lastPathComponent inFolder:stdFolder renamed:&didRename];
    BOOL ok = [fm copyItemAtURL:stdSong toURL:target error:&e];

    NSMutableDictionary *d = details ? [details mutableCopy] : [NSMutableDictionary dictionary];
    if (ok && didRename) d[@"renamed"] = @YES;
    if (destURL) *destURL = ok ? target : nil;
    if (renamed) *renamed = ok && didRename;
    return [self finish:HistoryCopy song:stdSong from:stdSong destination:target details:d ok:ok reason:e error:error];
}

- (BOOL)removeCopy:(NSURL *)copiedFile original:(NSURL *)original details:(NSDictionary *)details error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *e = nil;
    NSURL *stdCopy = copiedFile.URLByStandardizingPath;
    NSURL *stdOrig = original.URLByStandardizingPath;
    if (stdOrig && [stdCopy.path isEqualToString:stdOrig.path]) {
        e = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteNoPermissionError
                            userInfo:@{NSLocalizedDescriptionKey: @"Refusing to remove the original file."}];
        return [self finish:HistoryUndoCopy song:stdOrig from:stdCopy destination:nil details:details ok:NO reason:e error:error];
    }
    BOOL ok = [fm removeItemAtURL:stdCopy error:&e];
    return [self finish:HistoryUndoCopy song:stdOrig ?: stdCopy from:stdCopy destination:nil details:details ok:ok reason:e error:error];
}

- (BOOL)trash:(NSURL *)song trashedURL:(NSURL **)trashed error:(NSError **)error {
    NSURL *result = nil;
    NSError *e = nil;
    BOOL ok = [[NSFileManager defaultManager] trashItemAtURL:song resultingItemURL:&result error:&e];
    if (trashed) *trashed = ok ? result : nil;
    return [self finish:HistoryTrash song:song from:song destination:result details:nil ok:ok reason:e error:error];
}

- (BOOL)restore:(NSURL *)current to:(NSURL *)original error:(NSError **)error {
    return [self restore:current to:original details:nil resultingURL:nil renamed:nil error:error];
}

- (BOOL)restore:(NSURL *)current to:(NSURL *)original details:(NSDictionary *)details
   resultingURL:(NSURL **)restoredURL renamed:(BOOL *)renamed error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *e = nil;
    NSURL *stdCurrent = current.URLByStandardizingPath;
    NSURL *stdOriginal = original.URLByStandardizingPath;
    NSURL *parent = stdOriginal.URLByDeletingLastPathComponent;

    if (![fm createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:&e]) {
        return [self finish:HistoryRestore song:stdOriginal from:stdCurrent destination:nil details:details ok:NO reason:e error:error];
    }

    BOOL didRename = NO;
    NSURL *target = [FileOrganizer uniqueURLForName:stdOriginal.lastPathComponent inFolder:parent renamed:&didRename];
    BOOL ok = [fm moveItemAtURL:stdCurrent toURL:target error:&e];

    NSMutableDictionary *d = details ? [details mutableCopy] : [NSMutableDictionary dictionary];
    if (ok && didRename) d[@"renamed"] = @YES;
    if (restoredURL) *restoredURL = ok ? target : nil;
    if (renamed) *renamed = ok && didRename;
    return [self finish:HistoryRestore song:ok ? target : stdOriginal from:stdCurrent destination:target details:d ok:ok reason:e error:error];
}

@end
