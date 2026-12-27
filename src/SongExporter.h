// Puts 001, 002 ... in front of file names, in the order of a list.
#import <Foundation/Foundation.h>
#import "HistoryManager.h"
#import "Song.h"

@interface SongExporter : NSObject
- (instancetype)initWithLibrary:(LibraryManager *)library history:(HistoryManager *)history;

// The new file name for each song. A number the app added earlier is replaced, not repeated.
+ (NSArray<NSString *> *)numberedNamesFor:(NSArray<Song *> *)songs;

// Copies the songs into a new folder inside parent. The originals are not touched.
// Works in the background. Both blocks run on the main thread.
- (void)copy:(NSArray<Song *> *)songs intoNewFolder:(NSString *)name in:(NSURL *)parent
    progress:(void (^)(NSUInteger done))progress
        done:(void (^)(NSURL *folder, NSUInteger copied, NSArray<NSString *> *problems))done;

// Renames the files where they are. Returns old path -> new URL for every renamed file.
- (NSDictionary<NSString *, NSURL *> *)renameInPlace:(NSArray<Song *> *)songs problems:(NSArray<NSString *> **)problems;
@end
