#import "Song.h"

@implementation Song

- (NSString *)format {
    return self.url.pathExtension.uppercaseString ?: @"";
}

- (NSString *)folder {
    return self.url.URLByDeletingLastPathComponent.lastPathComponent ?: @"";
}

- (NSString *)folderPath {
    return self.url.URLByDeletingLastPathComponent.path ?: @"";
}

@end
