#import "ControlCatalog.h"
#import "Controls.h"

@interface ControlSpec ()
@property (copy, readwrite) NSString *identifier, *name, *icon;
@property (readwrite) ControlKind kind;
@property (readwrite) NSSize defaultSize, minSize;
@property (readwrite) CGFloat textSize;
@property (copy) NSString *symbol, *label;   // buttons
@property (strong) NSColor *color;
@property CGFloat symbolRatio;               // symbol size compared to the label size
@property SEL action;
@property BOOL bold;                         // texts
@property NSTextAlignment align;
@property NSLineBreakMode lineBreak;
@property (copy) void (^refresh)(id view, PlayerState *s);
@end
@implementation ControlSpec
@end

static void SetText(NSTextField *t, NSString *s) {
    if (![t.stringValue isEqualToString:s]) t.stringValue = s;
}
static void SetEnabled(NSButton *b, BOOL on) {
    if (b.enabled != on) b.enabled = on;
}

static ControlSpec *Base(NSString *identifier, NSString *name, NSString *icon, ControlKind kind, NSSize size, NSSize min) {
    ControlSpec *c = [ControlSpec new];
    c.identifier = identifier;
    c.name = name;
    c.icon = icon;
    c.kind = kind;
    c.defaultSize = size;
    c.minSize = min;
    return c;
}

static ControlSpec *Button(NSString *identifier, NSString *name, NSString *icon, NSSize size, NSString *symbol, NSString *label,
                           CGFloat symbolSize, CGFloat labelSize, NSColor *color, SEL action,
                           void (^refresh)(BigButton *b, PlayerState *s)) {
    ControlSpec *c = Base(identifier, name, icon, ControlKindButton, size, NSMakeSize(40, 24));
    c.symbol = symbol;
    c.label = label;
    c.textSize = labelSize;
    c.symbolRatio = symbolSize / labelSize;
    c.color = color;
    c.action = action;
    c.refresh = refresh;
    return c;
}

static ControlSpec *Text(NSString *identifier, NSString *name, NSString *icon, NSSize size, CGFloat textSize, BOOL bold,
                         NSTextAlignment align, NSLineBreakMode lineBreak, void (^refresh)(NSTextField *t, PlayerState *s)) {
    ControlSpec *c = Base(identifier, name, icon, ControlKindText, size, NSMakeSize(40, 20));
    c.textSize = textSize;
    c.bold = bold;
    c.color = bold ? NSColor.labelColor : NSColor.secondaryLabelColor;
    c.align = align;
    c.lineBreak = lineBreak;
    c.refresh = refresh;
    return c;
}

// The actions are methods of AppDelegate.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"

static NSArray<ControlSpec *> *BuildCatalog(void) {
    NSColor *blue = RGB(70, 95, 130), *violet = RGB(110, 80, 190);

    ControlSpec *seek = Base(@"progress", @"Position bar", @"⏱", ControlKindSeekBar, NSMakeSize(710, 30), NSMakeSize(80, 20));
    seek.action = @selector(seek:);
    seek.refresh = ^(SeekBar *b, PlayerState *s) {
        b.active = s.loaded;
        b.position = s.duration > 0 ? s.currentTime / s.duration : 0;
    };
    ControlSpec *volume = Base(@"volumeBar", @"Volume bar", @"📶", ControlKindVolumeBar, NSMakeSize(180, 76), NSMakeSize(60, 20));
    volume.refresh = ^(VolumeBar *b, PlayerState *s) { b.level = s.volume; };

    return @[
        Button(@"playPause", @"Play / Pause", @"▶︎", NSMakeSize(290, 150), @"▶︎", @"Play", 46, 26, RGB(40, 160, 80), @selector(togglePlay:),
               ^(BigButton *b, PlayerState *s) {
            b.symbol = s.playing ? @"❚❚" : @"▶︎";
            b.label = s.playing ? @"Pause" : @"Play";
            b.fillColor = s.playing ? RGB(225, 140, 30) : RGB(40, 160, 80);
            SetEnabled(b, s.hasSongs);
        }),
        Button(@"previous", @"Previous", @"◀︎◀︎", NSMakeSize(290, 150), @"◀︎◀︎", @"Previous", 46, 26, blue, @selector(prev:),
               ^(BigButton *b, PlayerState *s) { SetEnabled(b, s.canGoBack); }),
        Button(@"next", @"Next", @"▶︎▶︎", NSMakeSize(290, 150), @"▶︎▶︎", @"Next", 46, 26, blue, @selector(next:),
               ^(BigButton *b, PlayerState *s) { SetEnabled(b, s.canGoForward); }),
        Button(@"quieter", @"Quieter", @"−", NSMakeSize(190, 130), @"−", @"Quieter", 46, 26, violet, @selector(volumeDown:), nil),
        Button(@"louder", @"Louder", @"+", NSMakeSize(190, 130), @"+", @"Louder", 46, 26, violet, @selector(volumeUp:), nil),
        Button(@"delete", @"Reject song", @"✕", NSMakeSize(285, 130), @"✕", @"Reject this song", 40, 24, RGB(205, 50, 45), @selector(deleteCurrent:),
               ^(BigButton *b, PlayerState *s) { SetEnabled(b, s.hasSongs); }),
        Button(@"undoDelete", @"Undo last action", @"↩", NSMakeSize(285, 30), @"", @"↩  Undo", 15, 15, RGB(110, 110, 110), @selector(undoDelete:),
               ^(BigButton *b, PlayerState *s) {
            b.singleLine = YES;
            b.hidden = s.undoText == nil;
            if (s.undoText) b.label = s.undoText;
        }),
        Button(@"chooseFolder", @"Choose folder", @"📂", NSMakeSize(300, 64), @"", @"📂  Choose Folder", 26, 26, RGB(45, 120, 210), @selector(chooseFolder:), nil),
        Button(@"library", @"Library", @"☰", NSMakeSize(200, 64), @"", @"☰  Library", 26, 26, RGB(45, 120, 210), @selector(showLibrary:), nil),
        Button(@"shuffle", @"Shuffle", @"🔀", NSMakeSize(200, 64), @"", @"Shuffle: off", 22, 22, RGB(110, 110, 110), @selector(toggleShuffle:),
               ^(BigButton *b, PlayerState *s) {
            b.label = s.shuffle ? @"Shuffle: on" : @"Shuffle: off";
            b.fillColor = s.shuffle ? RGB(40, 160, 80) : RGB(110, 110, 110);
        }),
        Button(@"repeat", @"Repeat", @"🔁", NSMakeSize(200, 64), @"", @"Repeat: off", 22, 22, RGB(110, 110, 110), @selector(toggleRepeat:),
               ^(BigButton *b, PlayerState *s) {
            b.label = s.repeatMode == RepeatOne ? @"Repeat: one" : s.repeatMode == RepeatAll ? @"Repeat: all" : @"Repeat: off";
            b.fillColor = s.repeatMode == RepeatOff ? RGB(110, 110, 110) : RGB(40, 160, 80);
        }),
        Button(@"organiser", @"Quick sort", @"🗂", NSMakeSize(200, 64), @"", @"🗂  Quick Sort", 22, 22, RGB(45, 120, 210), @selector(showOrganiser:), nil),
        Button(@"history", @"History", @"🕘", NSMakeSize(200, 64), @"", @"🕘  History", 22, 22, RGB(45, 120, 210), @selector(showHistory:), nil),
        Button(@"audioEditor", @"Audio Editor", @"✂", NSMakeSize(200, 64), @"", @"✂  Audio Editor", 22, 22, RGB(45, 120, 210), @selector(showEditor:), nil),
        Button(@"bookmarks", @"Bookmarks", @"🔖", NSMakeSize(190, 64), @"", @"🔖  Bookmarks", 22, 22, RGB(70, 120, 160), @selector(showBookmarks:), nil),
        Button(@"quickPreview", @"Quick Preview", @"⏩", NSMakeSize(200, 64), @"", @"⏩  Quick Preview", 20, 20, RGB(70, 120, 160), @selector(toggleQuickPreview:), nil),
        Button(@"duplicates", @"Duplicates", @"⧉", NSMakeSize(190, 64), @"", @"⧉  Duplicates", 22, 22, RGB(70, 120, 160), @selector(showDuplicates:), nil),
        Button(@"metadataEditor", @"Metadata", @"🏷", NSMakeSize(190, 64), @"", @"🏷  Metadata", 22, 22, RGB(70, 120, 160), @selector(showMetadataEditor:), nil),
        Button(@"qualityInspector", @"Quality Check", @"✓", NSMakeSize(200, 64), @"", @"✓  Quality Check", 20, 20, RGB(70, 120, 160), @selector(showQualityInspector:), nil),
        Button(@"miniPlayer", @"Mini Player", @"▭", NSMakeSize(180, 56), @"", @"▭  Mini Player", 20, 20, RGB(110, 110, 110), @selector(showMiniPlayer:), nil),
        Button(@"favourite", @"Favourite", @"♥", NSMakeSize(190, 64), @"", @"♥  Favourite", 22, 22, RGB(110, 110, 110), @selector(toggleFavourite:),
               ^(BigButton *b, PlayerState *s) {
            b.label = s.currentIsFavourite ? @"♥  Favourited" : @"♡  Favourite";
            b.fillColor = s.currentIsFavourite ? RGB(205, 55, 95) : RGB(110, 110, 110);
            SetEnabled(b, s.hasSongs);
        }),
        Button(@"editScreen", @"Edit screen", @"✎", NSMakeSize(200, 50), @"", @"✎  Edit screen", 20, 20, RGB(110, 110, 110), @selector(editScreen:), nil),

        Text(@"songTitle", @"Song title", @"♫", NSMakeSize(920, 96), 34, YES, NSTextAlignmentCenter, NSLineBreakByWordWrapping,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.title); }),
        Text(@"songInfo", @"Song number", @"#", NSMakeSize(920, 30), 21, NO, NSTextAlignmentCenter, NSLineBreakByTruncatingMiddle,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.info); }),
        Text(@"folderPath", @"Folder name", @"📁", NSMakeSize(600, 30), 18, NO, NSTextAlignmentLeft, NSLineBreakByTruncatingMiddle,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.folderText); }),
        Button(@"effects", @"Audio Effects", @"🎚", NSMakeSize(160, 44), @"🎚", @"Audio Effects", 16, 15, RGB(70, 120, 160), @selector(showEffects:),
               ^(BigButton *b, PlayerState *s) { b.singleLine = YES; }),
        Text(@"effectsStatus", @"Effects status", @"🎛", NSMakeSize(300, 26), 13, NO, NSTextAlignmentLeft, NSLineBreakByTruncatingTail,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.effectsSummary ?: @""); }),
        Text(@"sortProgress", @"Sorting progress", @"📊", NSMakeSize(600, 28), 16, NO, NSTextAlignmentCenter, NSLineBreakByTruncatingTail,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.sortProgressText ?: @""); }),
        seek,
        Text(@"timeElapsed", @"Time played", @"0:00", NSMakeSize(90, 26), 18, NO, NSTextAlignmentRight, NSLineBreakByClipping,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.loaded ? FormatTime(s.currentTime) : @""); }),
        Text(@"timeTotal", @"Song length", @"3:42", NSMakeSize(90, 26), 18, NO, NSTextAlignmentLeft, NSLineBreakByClipping,
             ^(NSTextField *t, PlayerState *s) { SetText(t, s.loaded ? FormatTime(s.duration) : @""); }),
        Text(@"volumeText", @"Volume number", @"%", NSMakeSize(200, 30), 20, YES, NSTextAlignmentCenter, NSLineBreakByClipping,
             ^(NSTextField *t, PlayerState *s) { SetText(t, [NSString stringWithFormat:@"Volume %d%%", (int)lroundf(s.volume * 100)]); }),
        volume,
    ];
}

#pragma clang diagnostic pop

@implementation ControlCatalog

+ (NSArray<ControlSpec *> *)all {
    static NSArray<ControlSpec *> *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = BuildCatalog(); });
    return all;
}

+ (ControlSpec *)specFor:(NSString *)identifier {
    for (ControlSpec *c in [self all]) if ([c.identifier isEqualToString:identifier]) return c;
    return nil;
}

+ (CGFloat)textSizeFor:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize {
    if (textSize > 0) return textSize;
    CGFloat scale = frame.size.height / spec.defaultSize.height;
    // A button must fit its words in the width too. A text is cut with "…" instead.
    if (spec.kind == ControlKindButton) scale = MIN(scale, frame.size.width / spec.defaultSize.width);
    return MAX(6, round(spec.textSize * scale * 2) / 2);
}

+ (NSView *)viewFor:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize target:(id)target {
    NSView *view = nil;
    switch (spec.kind) {
        case ControlKindButton: {
            BigButton *b = [[BigButton alloc] initWithFrame:frame];
            b.symbol = spec.symbol;
            b.label = spec.label;
            b.fillColor = spec.color;
            b.target = target;
            b.action = target ? spec.action : NULL;
            view = b;
            break;
        }
        case ControlKindText: {
            NSTextField *t = MakeLabel(frame, spec.textSize, spec.bold, spec.color, spec.align);
            t.lineBreakMode = spec.lineBreak;
            if (spec.lineBreak == NSLineBreakByWordWrapping) {
                t.cell.wraps = YES;
                t.cell.truncatesLastVisibleLine = YES;
            }
            view = t;
            break;
        }
        case ControlKindSeekBar: {
            SeekBar *b = [[SeekBar alloc] initWithFrame:frame];
            b.target = target;
            b.action = target ? spec.action : NULL;
            view = b;
            break;
        }
        case ControlKindVolumeBar:
            view = [[VolumeBar alloc] initWithFrame:frame];
            break;
    }
    [self place:view spec:spec frame:frame textSize:textSize];
    return view;
}

+ (void)place:(NSView *)view spec:(ControlSpec *)spec frame:(NSRect)frame textSize:(CGFloat)textSize {
    view.frame = frame;
    view.needsDisplay = YES;
    CGFloat size = [self textSizeFor:spec frame:frame textSize:textSize];
    if (spec.kind == ControlKindButton) {
        BigButton *b = (BigButton *)view;
        b.labelSize = size;
        b.symbolSize = size * spec.symbolRatio;
    } else if (spec.kind == ControlKindText) {
        ((NSTextField *)view).font = spec.bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    }
}

+ (void)update:(NSView *)view spec:(ControlSpec *)spec state:(PlayerState *)state {
    if (spec.refresh && state) spec.refresh(view, state);
}

@end
