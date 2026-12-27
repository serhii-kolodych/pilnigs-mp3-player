#import "MetadataManager.h"
#import <AVFoundation/AVFoundation.h>

@implementation SongMetadataEdit
@end

@implementation FilenamePreviewItem
- (BOOL)changed {
    return self.formattedName.length > 0 && ![self.oldName isEqualToString:self.formattedName];
}
@end

@interface MetadataManager ()
@property (strong) LibraryManager *library;
@property (strong) HistoryManager *history;
@end

@implementation MetadataManager

- (instancetype)initWithLibrary:(LibraryManager *)library history:(HistoryManager *)history {
    self = [super init];
    if (!self) return nil;
    _library = library;
    _history = history;
    return self;
}

// ---------------------------------------------------------------- Pure-ObjC ID3v2.3 Writer for MP3

static void AppendUInt32BE(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = { (v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF };
    [d appendBytes:b length:4];
}

static void AppendSyncSafe32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = { (v >> 21) & 0x7F, (v >> 14) & 0x7F, (v >> 7) & 0x7F, v & 0x7F };
    [d appendBytes:b length:4];
}

static void AppendTextFrame(NSMutableData *frames, const char *frameID, NSString *value) {
    if (!value.length) return;
    // Encoding 0x01 = UTF-16 with BOM (universal ID3v2.3 compatibility including Finder & AVFoundation)
    NSData *utf16 = [value dataUsingEncoding:NSUTF16StringEncoding];
    if (!utf16.length) return;
    NSMutableData *payload = [NSMutableData dataWithCapacity:1 + utf16.length];
    uint8_t enc = 0x01;
    [payload appendBytes:&enc length:1];
    [payload appendData:utf16];

    [frames appendBytes:frameID length:4];
    AppendUInt32BE(frames, (uint32_t)payload.length);
    uint8_t flags[2] = {0, 0};
    [frames appendBytes:flags length:2];
    [frames appendData:payload];
}

static void AppendCommentFrame(NSMutableData *frames, NSString *comment) {
    if (!comment.length) return;
    NSData *utf16 = [comment dataUsingEncoding:NSUTF16StringEncoding];
    if (!utf16.length) return;
    NSMutableData *payload = [NSMutableData data];
    uint8_t hdr[6] = { 0x01, 'e', 'n', 'g', 0x00, 0x00 }; // UTF-16, lang eng, empty short desc (UTF-16 null)
    [payload appendBytes:hdr length:6];
    [payload appendData:utf16];

    [frames appendBytes:"COMM" length:4];
    AppendUInt32BE(frames, (uint32_t)payload.length);
    uint8_t flags[2] = {0, 0};
    [frames appendBytes:flags length:2];
    [frames appendData:payload];
}

static void AppendArtworkFrame(NSMutableData *frames, NSData *jpegData) {
    if (!jpegData.length) return;
    NSMutableData *payload = [NSMutableData data];
    uint8_t enc = 0x00;
    [payload appendBytes:&enc length:1];
    const char *mime = "image/jpeg";
    [payload appendBytes:mime length:strlen(mime) + 1];
    uint8_t picType = 0x03; // Front cover
    [payload appendBytes:&picType length:1];
    uint8_t emptyDesc = 0x00;
    [payload appendBytes:&emptyDesc length:1];
    [payload appendData:jpegData];

    [frames appendBytes:"APIC" length:4];
    AppendUInt32BE(frames, (uint32_t)payload.length);
    uint8_t flags[2] = {0, 0};
    [frames appendBytes:flags length:2];
    [frames appendData:payload];
}

static BOOL WriteID3v23ToMP3(NSURL *url, Song *song, SongMetadataEdit *edit, NSError **error) {
    NSData *raw = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!raw) return NO;

    NSUInteger audioOffset = 0;
    const uint8_t *bytes = raw.bytes;
    if (raw.length >= 10 && bytes[0] == 'I' && bytes[1] == 'D' && bytes[2] == '3') {
        uint32_t tagSize = ((uint32_t)(bytes[6] & 0x7F) << 21) |
                           ((uint32_t)(bytes[7] & 0x7F) << 14) |
                           ((uint32_t)(bytes[8] & 0x7F) << 7)  |
                           ((uint32_t)(bytes[9] & 0x7F));
        NSUInteger totalHeader = 10 + tagSize + ((bytes[5] & 0x10) ? 10 : 0);
        if (totalHeader <= raw.length) audioOffset = totalHeader;
    }

    NSString *title  = edit.title ?: song.title;
    NSString *artist = edit.artist ?: song.artist;
    NSString *album  = edit.album ?: song.album;
    NSString *genre  = edit.genre ?: song.genre;
    NSInteger year   = edit.year ? edit.year.integerValue : song.year;
    NSInteger trk    = edit.trackNumber ? edit.trackNumber.integerValue : song.trackNumber;
    NSString *comm   = edit.comments ?: song.comments;
    float bpm        = edit.bpm ? edit.bpm.floatValue : song.bpm;

    NSMutableData *frames = [NSMutableData data];
    AppendTextFrame(frames, "TIT2", title);
    AppendTextFrame(frames, "TPE1", artist);
    AppendTextFrame(frames, "TALB", album);
    AppendTextFrame(frames, "TCON", genre);
    if (year > 0) AppendTextFrame(frames, "TYER", [NSString stringWithFormat:@"%ld", (long)year]);
    if (trk > 0)  AppendTextFrame(frames, "TRCK", [NSString stringWithFormat:@"%ld", (long)trk]);
    if (bpm > 0)  AppendTextFrame(frames, "TBPM", [NSString stringWithFormat:@"%.0f", bpm]);
    AppendCommentFrame(frames, comm);
    if (edit.artworkJPEG.length > 0) AppendArtworkFrame(frames, edit.artworkJPEG);

    NSMutableData *out = [NSMutableData dataWithCapacity:10 + frames.length + (raw.length - audioOffset)];
    uint8_t id3Header[6] = { 'I', 'D', '3', 0x03, 0x00, 0x00 }; // ID3v2.3.0
    [out appendBytes:id3Header length:6];
    AppendSyncSafe32(out, (uint32_t)frames.length);
    [out appendData:frames];
    [out appendBytes:bytes + audioOffset length:raw.length - audioOffset];

    return [out writeToURL:url options:NSDataWritingAtomic error:error];
}

static BOOL WriteM4AMetadata(NSURL *url, Song *song, SongMetadataEdit *edit, NSError **error) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetExportSession *exp = [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetPassthrough];
    if (!exp) return NO;

    NSURL *tmp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                         [NSString stringWithFormat:@"easyplayer_meta_%@.m4a", NSUUID.UUID.UUIDString]]];
    [[NSFileManager defaultManager] removeItemAtURL:tmp error:nil];
    exp.outputURL = tmp;
    exp.outputFileType = AVFileTypeAppleM4A;

    NSMutableArray<AVMetadataItem *> *items = [NSMutableArray array];
    void (^addItem)(AVMetadataKeySpace, id, id) = ^(AVMetadataKeySpace ks, id key, id val) {
        if (!val) return;
        AVMutableMetadataItem *m = [AVMutableMetadataItem metadataItem];
        m.keySpace = ks;
        m.key = key;
        m.value = val;
        [items addObject:m];
    };

    NSString *title  = edit.title ?: song.title;
    NSString *artist = edit.artist ?: song.artist;
    NSString *album  = edit.album ?: song.album;
    NSString *genre  = edit.genre ?: song.genre;
    NSString *comm   = edit.comments ?: song.comments;
    NSInteger year   = edit.year ? edit.year.integerValue : song.year;

    if (title.length)  addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyTitle, title);
    if (artist.length) addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyArtist, artist);
    if (album.length)  addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyAlbumName, album);
    if (genre.length)  addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyType, genre);
    if (year > 0)      addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyCreationDate, [NSString stringWithFormat:@"%ld", (long)year]);
    if (comm.length)   addItem(AVMetadataKeySpaceiTunes, AVMetadataiTunesMetadataKeyUserComment, comm);
    if (edit.artworkJPEG.length > 0) addItem(AVMetadataKeySpaceCommon, AVMetadataCommonKeyArtwork, edit.artworkJPEG);

    exp.metadata = items;

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [exp exportAsynchronouslyWithCompletionHandler:^{
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)));

    if (exp.status == AVAssetExportSessionStatusCompleted) {
        BOOL replaced = [[NSFileManager defaultManager] replaceItemAtURL:url withItemAtURL:tmp backupItemName:nil options:0 resultingItemURL:nil error:error];
        [[NSFileManager defaultManager] removeItemAtURL:tmp error:nil];
        return replaced;
    }
    if (error) *error = exp.error;
    [[NSFileManager defaultManager] removeItemAtURL:tmp error:nil];
    return NO;
}

- (NSUInteger)applyEdit:(SongMetadataEdit *)edit toSongs:(NSArray<Song *> *)songs errors:(NSArray<NSString *> **)outErrors {
    NSMutableArray<NSString *> *errs = [NSMutableArray array];
    NSUInteger updated = 0;

    for (Song *s in songs) {
        NSString *ext = s.url.pathExtension.lowercaseString;
        NSError *fileErr = nil;
        if ([ext isEqualToString:@"mp3"]) {
            if (!WriteID3v23ToMP3(s.url, s, edit, &fileErr) && fileErr) {
                [errs addObject:[NSString stringWithFormat:@"%@: %@", s.url.lastPathComponent, fileErr.localizedDescription]];
            }
        } else if ([ext isEqualToString:@"m4a"] || [ext isEqualToString:@"m4b"]) {
            if (!WriteM4AMetadata(s.url, s, edit, &fileErr) && fileErr) {
                [errs addObject:[NSString stringWithFormat:@"%@: %@", s.url.lastPathComponent, fileErr.localizedDescription]];
            }
        }
        if (edit.artworkJPEG.length > 0) [LibraryManager invalidateArtworkCacheForURL:s.url];

        BOOL dbOK = [self.library updateMetadataForTrackID:s.trackID
                                                     title:edit.title
                                                    artist:edit.artist
                                                     album:edit.album
                                                     genre:edit.genre
                                                      year:edit.year
                                               trackNumber:edit.trackNumber
                                                  comments:edit.comments
                                                       bpm:edit.bpm
                                                    rating:edit.rating
                                                hasArtwork:edit.artworkJPEG.length > 0 ? @1 : nil];
        if (dbOK) updated++;
    }
    if (outErrors) *outErrors = errs;
    return updated;
}

// ---------------------------------------------------------------- Filename Formatting

static NSString *SanitizeFilenameComponent(NSString *raw) {
    if (!raw.length) return @"";
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/:\\*?\"<>|"];
    NSArray *parts = [raw componentsSeparatedByCharactersInSet:bad];
    NSString *joined = [parts componentsJoinedByString:@" "];
    while ([joined containsString:@"  "]) joined = [joined stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    return [joined stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *SmartCleanString(NSString *raw) {
    if (!raw.length) return @"";
    NSString *s = [raw stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    NSArray<NSString *> *noise = @[@"FINAL", @"final", @"320kbps", @"128kbps", @"256kbps", @"192kbps", @"(Official Audio)", @"[Official Audio]", @"(Official Video)"];
    for (NSString *n in noise) {
        s = [s stringByReplacingOccurrencesOfString:n withString:@"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    }
    while ([s containsString:@"  "]) s = [s stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -_."]];
    return s;
}

+ (NSArray<FilenamePreviewItem *> *)previewFilenamesForSongs:(NSArray<Song *> *)songs
                                                    template:(NSString *)pattern
                                                smartCleanup:(BOOL)smartCleanup {
    NSString *tmpl = pattern.length ? pattern : @"{artist} - {title}";
    NSMutableArray<FilenamePreviewItem *> *out = [NSMutableArray arrayWithCapacity:songs.count];

    for (Song *s in songs) {
        FilenamePreviewItem *item = [FilenamePreviewItem new];
        item.song = s;
        item.oldName = s.url.lastPathComponent ?: @"";
        NSString *ext = s.url.pathExtension ?: @"";

        NSString *artist = s.artist.length ? s.artist : @"";
        NSString *title = s.title.length ? s.title : s.url.URLByDeletingPathExtension.lastPathComponent;
        NSString *album = s.album.length ? s.album : @"";
        NSString *track = s.trackNumber > 0 ? [NSString stringWithFormat:@"%02ld", (long)s.trackNumber] : @"";
        NSString *year = s.year > 0 ? [NSString stringWithFormat:@"%ld", (long)s.year] : @"";
        NSString *bpm = s.bpm > 0 ? [NSString stringWithFormat:@"%.0f", s.bpm] : @"";

        if (smartCleanup) {
            artist = SmartCleanString(artist);
            title = SmartCleanString(title);
            album = SmartCleanString(album);
        }

        NSString *built = tmpl;
        built = [built stringByReplacingOccurrencesOfString:@"{artist}" withString:artist];
        built = [built stringByReplacingOccurrencesOfString:@"{title}" withString:title];
        built = [built stringByReplacingOccurrencesOfString:@"{album}" withString:album];
        built = [built stringByReplacingOccurrencesOfString:@"{track}" withString:track];
        built = [built stringByReplacingOccurrencesOfString:@"{year}" withString:year];
        built = [built stringByReplacingOccurrencesOfString:@"{bpm}" withString:bpm];

        // Clean empty leading/trailing separators (e.g. " - Song Title" when artist is empty)
        built = SanitizeFilenameComponent(built);
        built = [built stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -"]];
        while ([built containsString:@"- -"]) built = [built stringByReplacingOccurrencesOfString:@"- -" withString:@"-"];
        built = [built stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -"]];

        if (built.length == 0) built = s.url.URLByDeletingPathExtension.lastPathComponent;
        item.formattedName = ext.length ? [NSString stringWithFormat:@"%@.%@", built, ext] : built;
        [out addObject:item];
    }
    return out;
}

- (NSDictionary<NSString *, NSURL *> *)applyFilenamePreviews:(NSArray<FilenamePreviewItem *> *)items
                                                      errors:(NSArray<NSString *> **)outErrors {
    NSMutableDictionary<NSString *, NSURL *> *moved = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *errs = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (FilenamePreviewItem *it in items) {
        if (!it.changed || !it.song.url) continue;
        NSURL *src = it.song.url;
        NSURL *dir = src.URLByDeletingLastPathComponent;
        NSURL *dst = [dir URLByAppendingPathComponent:it.formattedName];

        // Avoid clobbering a different existing file
        if (![src.path isEqualToString:dst.path] && [fm fileExistsAtPath:dst.path]) {
            NSString *base = dst.URLByDeletingPathExtension.lastPathComponent;
            NSString *ext = dst.pathExtension;
            for (NSInteger n = 2; n < 1000; n++) {
                NSString *cand = ext.length ? [NSString stringWithFormat:@"%@ (%ld).%@", base, (long)n, ext]
                                            : [NSString stringWithFormat:@"%@ (%ld)", base, (long)n];
                NSURL *u = [dir URLByAppendingPathComponent:cand];
                if (![fm fileExistsAtPath:u.path]) { dst = u; break; }
            }
        }

        NSError *err = nil;
        if ([fm moveItemAtURL:src toURL:dst error:&err]) {
            [self.library noteMoved:src to:dst];
            [self.history record:HistoryRename song:dst from:src destination:dst
                         details:@{@"metadataFormatter": @YES} error:nil];
            moved[src.path] = dst;
        } else {
            [errs addObject:[NSString stringWithFormat:@"%@: %@", it.oldName, err.localizedDescription ?: @"Rename failed"]];
        }
    }
    if (outErrors) *outErrors = errs;
    return moved;
}

@end
