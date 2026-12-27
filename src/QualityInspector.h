// 2.0 Music Quality Inspector: identifies corrupted, empty, low-bitrate, excessively silent,
// clipping, unusually quiet, missing-metadata, and missing-artwork songs.
#import <Foundation/Foundation.h>
#import "Song.h"

typedef NS_ENUM(NSInteger, QualityIssueKind) {
    QualityIssueCorrupted = 0,
    QualityIssueEmpty = 1,
    QualityIssueLowBitrate = 2,
    QualityIssueExcessiveSilence = 3,
    QualityIssueClipping = 4,
    QualityIssueUnusuallyQuiet = 5,
    QualityIssueMissingMetadata = 6,
    QualityIssueMissingArtwork = 7,
};

@interface QualityIssue : NSObject
@property (strong) Song *song;
@property (nonatomic) QualityIssueKind kind;
@property (copy) NSString *detail;
@property (readonly) NSString *kindDisplayName;
@property (readonly) NSString *severity; // "Error", "Warning", "Info"
@end

@interface QualityInspector : NSObject
+ (NSArray<QualityIssue *> *)inspectSongs:(NSArray<Song *> *)songs
                                 progress:(void (^)(NSUInteger done, NSUInteger total))progress;
+ (NSArray<QualityIssue *> *)inspectSong:(Song *)song;
@end
