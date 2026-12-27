// One song as the library shows it.
#import <Cocoa/Cocoa.h>

@interface Song : NSObject
@property (strong) NSNumber *trackID;     // tracks.id
@property (strong) NSURL *url;
@property (copy) NSString *title;         // from the tags, or the file name
@property (copy) NSString *artist, *album; // "" if unknown
@property (copy) NSString *genre;         // "" if unknown
@property NSInteger year;                 // 0 if unknown
@property NSInteger trackNumber;          // 0 if unknown
@property (copy) NSString *comments;      // "" if unknown
@property NSTimeInterval duration;        // 0 if unknown
@property NSInteger bitrate;              // kbps, 0 if unknown
@property float bpm;                      // 0 if unknown
@property (copy) NSString *musicalKey;    // "" if unknown
@property NSInteger rating;               // 0..5
@property BOOL favourite;
@property BOOL needsEditing;
@property BOOL hasArtwork;
@property (copy) NSString *fingerprint;
@property (copy) NSString *sha256;
@property long long size;
@property double fileDate;                // seconds since 1970, 0 if unknown
@property double addedAt;                 // seconds since 1970
@property double lastPlayedAt;            // seconds since 1970, 0 if never
@property NSInteger plays;
@property BOOL exists;                    // NO if the file is gone or its drive is not connected
@property (copy) NSString *numberPrefix;  // "001 - " if the app put it in the file name, otherwise nil
@property (readonly) NSString *format;    // MP3
@property (readonly) NSString *folder;    // name of the folder it is in
@property (readonly) NSString *folderPath; // full parent folder path
@end
