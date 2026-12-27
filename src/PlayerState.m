#import "PlayerState.h"

@implementation PlayerState

+ (instancetype)sample {
    PlayerState *s = [PlayerState new];
    s.hasSongs = YES;
    s.loaded = YES;
    s.canGoBack = YES;
    s.canGoForward = YES;
    s.title = @"Example Song";
    s.info = @"Song 3 of 24";
    s.folderText = @"Folder: /Volumes/USB";
    s.currentTime = 75;
    s.duration = 222;
    s.volume = 0.8f;
    s.undoText = @"↩  Undo move “Old Song”";
    s.currentIsFavourite = YES;
    s.sortProgressText = @"Sorting: 12 / 24 (50%)   ·   8 kept   ·   4 rejected";
    return s;
}

@end
