// 1.5 + 2.0 Duplicate Finder: detects exact identical files (SHA-256), same recording in
// different formats or bitrates (acoustic fingerprint + duration), and duplicates across folders.
#import <Foundation/Foundation.h>
#import "LibraryManager.h"
#import "Song.h"

typedef NS_ENUM(NSInteger, DuplicateMatchType) {
    DuplicateMatchExact = 0,            // Identical bytes (SHA-256 match)
    DuplicateMatchAcoustic = 1,         // Same recording, different format/bitrate (fingerprint match)
    DuplicateMatchMetadataAcrossFolders = 2, // Same artist+title or filename in different folders
};

@interface DuplicatePair : NSObject
@property (strong) Song *songA;
@property (strong) Song *songB;
@property (nonatomic) DuplicateMatchType matchType;
@property (nonatomic) NSInteger fingerprintDistance; // 0..64 (lower = closer)
@property (readonly) NSString *reasonText;
@end

@interface DuplicateFinder : NSObject
+ (NSArray<DuplicatePair *> *)findDuplicatesInSongs:(NSArray<Song *> *)songs
                                            library:(LibraryManager *)library
                                           progress:(void (^)(NSUInteger done, NSUInteger total))progress;
@end
