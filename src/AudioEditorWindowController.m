#import "AudioEditorWindowController.h"
#import "AudioEngine.h"
#import "SongWriter.h"
#import "Controls.h"
#import "WaveformView.h"

static NSString *PreciseTime(double seconds) {
    long ms = lround(seconds * 1000);
    return [NSString stringWithFormat:@"%@.%03ld", FormatTime(ms / 1000), ms % 1000];
}

static const CGFloat kEdWidth = 860.0;
static const CGFloat kEdHeight = 560.0;

@interface AudioEditorWindowController () <WaveformViewDelegate, AudioEngineDelegate>
@property (strong) PlayerController *player;
@property (strong) HistoryManager *history;
@property (strong, readwrite) DockContent *panel;

@property (strong) NSURL *songURL;
@property (strong) WaveformData *sourceWaveform;
@property (strong) AudioEditState *editState;
@property (strong) NSMutableArray<AudioEditState *> *undoStack;

@property (strong) AudioEngine *previewEngine;
@property (strong) NSTimer *playTimer;
@property BOOL loopSelection;
@property (readwrite) BOOL writing;
@property (strong) NSSavePanel *exportPanel;
@property (strong) NSURL *updatingSong;
@property BOOL followsPlayer, loopingBack;
@property NSUInteger loadToken;
@property (strong) NSMutableDictionary<NSString *, AudioEditState *> *drafts;

// UI
@property (strong) NSTextField *titleLabel;
@property (strong) NSTextField *metaLabel;
@property (strong) NSTextField *statusLabel;
@property (strong) WaveformView *waveformView;
@property (strong) NSSlider *zoomSlider;
@property (strong) NSSlider *scrollSlider;
@property (strong) NSTextField *zoomLabel;
@property (strong) NSTextField *timeReadout, *positionLabel;

@property (strong) NSButton *playButton;
@property (strong) NSButton *loopCheck;
@property (strong) NSButton *undoButton;

@property (strong) NSSlider *fadeInSlider;
@property (strong) NSTextField *fadeInLabel;
@property (strong) NSSlider *fadeOutSlider;
@property (strong) NSTextField *fadeOutLabel;
@property (strong) NSSlider *volumeSlider;
@property (strong) NSTextField *volumeLabel;
@property (strong) NSPopUpButton *formatPopup;
@property (strong) NSButton *applyEQCheck;
@end

@implementation AudioEditorWindowController

- (instancetype)initWithPlayer:(PlayerController *)player history:(HistoryManager *)history {
    self = [super init];
    if (!self) return nil;
    _player = player;
    _history = history;
    _undoStack = [NSMutableArray array];
    _drafts = [NSMutableDictionary dictionary];
    _followsPlayer = YES;
    _previewEngine = [[AudioEngine alloc] init];
    _previewEngine.delegate = self;
    return self;
}

- (void)dealloc {
    [self.playTimer invalidate];
    [self.previewEngine unload];
}

- (void)show {
    if (!self.panel) [self buildPanel];
    if (self.onShow) self.onShow(self.panel);
    [self syncWithPlayer];
    [self startPlayTimer];
}

- (void)pausePreview {
    [self.previewEngine pause];
}

- (void)hidePanel {
    [self pausePreview];
    self.loopSelection = NO;
    self.loopCheck.state = NSControlStateValueOff;
    [self.playTimer invalidate];
    self.playTimer = nil;
}

- (void)buildPanel {
    DockContent *root = [[DockContent alloc] initWithFrame:NSMakeRect(0,0,kEdWidth,kEdHeight)];
    self.panel = root;
    [root installSongActionsWithTarget:self save:@selector(saveSong:) export:@selector(exportEditedAudio:)];
    root.minimumWidth = 474;
    __weak AudioEditorWindowController *weakSelf = self;
    root.onHide = ^{ [weakSelf hidePanel]; };

    // Header
    self.titleLabel = MakeLabel(NSMakeRect(16, 12, 560, 22), 15, YES, NSColor.labelColor, NSTextAlignmentLeft);
    self.titleLabel.stringValue = @"No song loaded";
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [root addSubview:self.titleLabel];

    self.metaLabel = MakeLabel(NSMakeRect(16, 35, 560, 16), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    self.metaLabel.stringValue = @"Choose a song in the player or click Load Current Song";
    [root addSubview:self.metaLabel];

    NSButton *loadCur = [NSButton buttonWithTitle:@"Load Current Song" target:self action:@selector(loadCurrentSong:)];
    loadCur.frame = NSMakeRect(592, 14, 140, 26);
    [root addSubview:loadCur];

    NSButton *openOther = [NSButton buttonWithTitle:@"Open File…" target:self action:@selector(openAudioFile:)];
    openOther.frame = NSMakeRect(740, 14, 104, 26);
    [root addSubview:openOther];

    // Waveform
    self.waveformView = [[WaveformView alloc] initWithFrame:NSMakeRect(16, 58, kEdWidth - 32, 186)];
    self.waveformView.delegate = self;
    [root addSubview:self.waveformView];

    // Zoom & Scroll bar
    NSTextField *zLbl = MakeLabel(NSMakeRect(16, 252, 46, 18), 11, YES, NSColor.labelColor, NSTextAlignmentLeft);
    zLbl.stringValue = @"Zoom:";
    [root addSubview:zLbl];

    NSButton *zOut = [NSButton buttonWithTitle:@"−" target:self action:@selector(zoomOut:)];
    zOut.frame = NSMakeRect(62, 248, 28, 24);
    [root addSubview:zOut];

    self.zoomSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(94, 250, 140, 20)];
    self.zoomSlider.minValue = 1.0;
    self.zoomSlider.maxValue = 32.0;
    self.zoomSlider.doubleValue = 1.0;
    self.zoomSlider.continuous = YES;
    self.zoomSlider.target = self;
    self.zoomSlider.action = @selector(zoomSliderChanged:);
    [root addSubview:self.zoomSlider];

    NSButton *zIn = [NSButton buttonWithTitle:@"+" target:self action:@selector(zoomIn:)];
    zIn.frame = NSMakeRect(238, 248, 28, 24);
    zIn.frame = NSMakeRect(198,248,38,24);
    zOut.frame = NSMakeRect(56,248,36,24);
    [root addSubview:zIn];

    self.zoomLabel = MakeLabel(NSMakeRect(272, 252, 46, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.zoomLabel.stringValue = @"1.0×";
    [root addSubview:self.zoomLabel];

    NSTextField *scLbl = MakeLabel(NSMakeRect(330, 252, 46, 18), 11, YES, NSColor.labelColor, NSTextAlignmentLeft);
    scLbl.stringValue = @"Pan:";
    [root addSubview:scLbl];

    self.scrollSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(378, 250, 180, 20)];
    self.scrollSlider.minValue = 0.0;
    self.scrollSlider.maxValue = 1.0;
    self.scrollSlider.continuous = YES;
    self.scrollSlider.target = self;
    self.scrollSlider.action = @selector(scrollSliderChanged:);
    [root addSubview:self.scrollSlider];

    self.timeReadout = MakeLabel(NSMakeRect(566, 252, 278, 18), 11, NO, NSColor.labelColor, NSTextAlignmentRight);
    self.timeReadout.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    self.timeReadout.stringValue = @"Sel: 0:00 – 0:00 (0:00)";
    [root addSubview:self.timeReadout];
    self.positionLabel = MakeLabel(NSZeroRect,12,YES,NSColor.systemRedColor,NSTextAlignmentLeft);
    self.positionLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold];
    [root addSubview:self.positionLabel];

    // Playback & Selection Row
    self.playButton = [NSButton buttonWithTitle:@"▶ Preview" target:self action:@selector(togglePreview:)];
    self.playButton.frame = NSMakeRect(16, 282, 102, 28);
    [root addSubview:self.playButton];

    NSButton *setStart = [NSButton buttonWithTitle:@"Set Start (0)" target:self action:@selector(setStartPoint:)];
    setStart.frame = NSMakeRect(126, 282, 98, 28);
    [root addSubview:setStart];

    NSButton *setEnd = [NSButton buttonWithTitle:@"Set End (1)" target:self action:@selector(setEndPoint:)];
    setEnd.frame = NSMakeRect(230, 282, 96, 28);
    [root addSubview:setEnd];

    self.loopCheck = [NSButton checkboxWithTitle:@"Loop Selection (L)" target:self action:@selector(toggleLoopSelection:)];
    self.loopCheck.frame = NSMakeRect(336, 285, 146, 22);
    [root addSubview:self.loopCheck];

    NSButton *addMarker = [NSButton buttonWithTitle:@"Add Marker" target:self action:@selector(addMarker:)];
    addMarker.frame = NSMakeRect(598, 282, 98, 28);
    [root addSubview:addMarker];

    NSButton *clrMarkers = [NSButton buttonWithTitle:@"Clear Markers" target:self action:@selector(clearMarkers:)];
    clrMarkers.frame = NSMakeRect(702, 282, 142, 28);
    [root addSubview:clrMarkers];

    // Non-destructive Edit Actions Box
    NSBox *editBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 318, kEdWidth - 32, 62)];
    editBox.title = @"Edit Operations (Non-Destructive Timeline)";
    FlippedView *ec = [[FlippedView alloc] initWithFrame:editBox.contentView.bounds];
    editBox.contentView = ec;
    [root addSubview:editBox];

    NSButton *trimBtn = [NSButton buttonWithTitle:@"Trim to Selection (⌘T)" target:self action:@selector(trimSelection:)];
    trimBtn.frame = NSMakeRect(10, 8, 162, 26);
    [ec addSubview:trimBtn];

    NSButton *cutBtn = [NSButton buttonWithTitle:@"Cut Middle" target:self action:@selector(cutMiddle:)];
    cutBtn.frame = NSMakeRect(180, 8, 96, 26);
    [ec addSubview:cutBtn];

    NSButton *silBtn = [NSButton buttonWithTitle:@"Remove Silence" target:self action:@selector(removeSilence:)];
    silBtn.frame = NSMakeRect(284, 8, 126, 26);
    [ec addSubview:silBtn];

    NSButton *revBtn = [NSButton buttonWithTitle:@"Reverse Selection" target:self action:@selector(reverseSelection:)];
    revBtn.frame = NSMakeRect(418, 8, 134, 26);
    [ec addSubview:revBtn];

    self.undoButton = [NSButton buttonWithTitle:@"Undo Edit (⌘Z)" target:self action:@selector(undoEdit:)];
    self.undoButton.frame = NSMakeRect(560, 8, 126, 26);
    [ec addSubview:self.undoButton];

    NSButton *resetBtn = [NSButton buttonWithTitle:@"Reset All" target:self action:@selector(resetEdits:)];
    resetBtn.frame = NSMakeRect(694, 8, 114, 26);
    [ec addSubview:resetBtn];

    // Fades, Volume & Export Box
    NSBox *expBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 386, kEdWidth - 32, 138)];
    expBox.title = @"Fades, Gain & Export";
    FlippedView *xc = [[FlippedView alloc] initWithFrame:expBox.contentView.bounds];
    expBox.contentView = xc;
    [root addSubview:expBox];

    NSTextField *fiLbl = MakeLabel(NSMakeRect(12, 10, 62, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    fiLbl.stringValue = @"Fade In:";
    [xc addSubview:fiLbl];

    self.fadeInSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(76, 9, 130, 20)];
    self.fadeInSlider.minValue = 0.0;
    self.fadeInSlider.maxValue = 10.0;
    self.fadeInSlider.continuous = YES;
    self.fadeInSlider.target = self;
    self.fadeInSlider.action = @selector(fadeChanged:);
    [xc addSubview:self.fadeInSlider];

    self.fadeInLabel = MakeLabel(NSMakeRect(212, 10, 48, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.fadeInLabel.stringValue = @"0.0 s";
    [xc addSubview:self.fadeInLabel];

    NSTextField *foLbl = MakeLabel(NSMakeRect(272, 10, 70, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    foLbl.stringValue = @"Fade Out:";
    [xc addSubview:foLbl];

    self.fadeOutSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(344, 9, 130, 20)];
    self.fadeOutSlider.minValue = 0.0;
    self.fadeOutSlider.maxValue = 10.0;
    self.fadeOutSlider.continuous = YES;
    self.fadeOutSlider.target = self;
    self.fadeOutSlider.action = @selector(fadeChanged:);
    [xc addSubview:self.fadeOutSlider];

    self.fadeOutLabel = MakeLabel(NSMakeRect(480, 10, 48, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.fadeOutLabel.stringValue = @"0.0 s";
    [xc addSubview:self.fadeOutLabel];

    NSTextField *vLbl = MakeLabel(NSMakeRect(540, 10, 64, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    vLbl.stringValue = @"Volume:";
    [xc addSubview:vLbl];

    self.volumeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(606, 9, 134, 20)];
    self.volumeSlider.minValue = -18.0;
    self.volumeSlider.maxValue = 18.0;
    self.volumeSlider.continuous = YES;
    self.volumeSlider.target = self;
    self.volumeSlider.action = @selector(volumeChanged:);
    [xc addSubview:self.volumeSlider];

    self.volumeLabel = MakeLabel(NSMakeRect(746, 10, 62, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.volumeLabel.stringValue = @"0.0 dB";
    [xc addSubview:self.volumeLabel];

    // Row 2: Format & EQ option
    NSTextField *fmtLbl = MakeLabel(NSMakeRect(12, 42, 62, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    fmtLbl.stringValue = @"Format:";
    [xc addSubview:fmtLbl];

    self.formatPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(76, 38, 196, 26) pullsDown:NO];
    for (NSString *n in [AudioEditor formatDisplayNames]) [self.formatPopup addItemWithTitle:n];
    [xc addSubview:self.formatPopup];

    self.applyEQCheck = [NSButton checkboxWithTitle:@"Include effects in selections and splits" target:self action:@selector(applyEQToggled:)];
    self.applyEQCheck.frame = NSMakeRect(288, 40, 290, 22);
    [xc addSubview:self.applyEQCheck];

    // Row 3: Export buttons
    NSButton *splitBtn = [NSButton buttonWithTitle:@"Split at Markers…" target:self action:@selector(splitAtMarkers:)];
    splitBtn.frame = NSMakeRect(12, 76, 136, 28);
    [xc addSubview:splitBtn];

    NSButton *combBtn = [NSButton buttonWithTitle:@"Combine Files…" target:self action:@selector(combineFiles:)];
    combBtn.frame = NSMakeRect(156, 76, 128, 28);
    [xc addSubview:combBtn];

    NSButton *expFrag = [NSButton buttonWithTitle:@"Export Selection…" target:self action:@selector(exportSelection:)];
    expFrag.frame = NSMakeRect(462, 76, 144, 28);
    [xc addSubview:expFrag];

    // Status bar
    self.statusLabel = MakeLabel(NSMakeRect(16, 532, kEdWidth - 32, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    self.statusLabel.stringValue = @"0 Start   ·   1 End   ·   ← → 3 seconds   ·   ↑ ↓ Volume   ·   Shift-drag to select   ·   +/− Zoom";
    [root addSubview:self.statusLabel];
    root.arrange = ^CGFloat(NSSize viewport) {
        AudioEditorWindowController *c = weakSelf;
        CGFloat w = viewport.width;
        BOOL narrow = w < kEdWidth;
        c.titleLabel.frame = NSMakeRect(12,9,w-292,22);
        c.metaLabel.frame = NSMakeRect(12,34,w-24,16);
        [loadCur setFrameOrigin:NSMakePoint(w-270,5)];
        [openOther setFrameOrigin:NSMakePoint(w-120,5)];
        CGFloat wave = MAX(108,MIN(290,viewport.height-(narrow ? 502 : 373)));
        c.waveformView.frame = NSMakeRect(12,56,w-24,wave);
        CGFloat y = 62+wave;
        [zLbl setFrameOrigin:NSMakePoint(12,y+4)];
        [zOut setFrameOrigin:NSMakePoint(56,y)];
        c.zoomSlider.frame = NSMakeRect(92,y+2,102,20);
        [zIn setFrameOrigin:NSMakePoint(198,y)];
        [c.zoomLabel setFrameOrigin:NSMakePoint(238,y+4)];
        [scLbl setFrameOrigin:NSMakePoint(284,y+4)];
        c.scrollSlider.frame = NSMakeRect(320,y+2,narrow ? w-336 : w-702,20);
        c.timeReadout.frame = NSMakeRect(w-294,y+(narrow ? 29 : 4),278,18);
        c.positionLabel.frame = NSMakeRect(narrow ? 14 : w-378,y+(narrow ? 29 : 4),84,18);
        y += narrow ? 54 : 31;
        [c.playButton setFrameOrigin:NSMakePoint(10,y)];
        [setStart setFrameOrigin:NSMakePoint(116,y)];
        [setEnd setFrameOrigin:NSMakePoint(218,y)];
        [c.loopCheck setFrameOrigin:NSMakePoint(320,y+3)];
        [addMarker setFrameOrigin:NSMakePoint(10+(narrow ? 0 : 476),y+(narrow ? 32 : 0))];
        [clrMarkers setFrameOrigin:NSMakePoint(114+(narrow ? 0 : 476),y+(narrow ? 32 : 0))];
        y += narrow ? 68 : 36;
        editBox.frame = NSMakeRect(10,y,w-20,narrow ? 96 : 64);
        [revBtn setFrameOrigin:narrow ? NSMakePoint(10,40) : NSMakePoint(418,8)];
        [c.undoButton setFrameOrigin:narrow ? NSMakePoint(148,40) : NSMakePoint(560,8)];
        [resetBtn setFrameOrigin:narrow ? NSMakePoint(278,40) : NSMakePoint(694,8)];
        y += narrow ? 102 : 70;
        expBox.frame = NSMakeRect(10,y,w-20,narrow ? 258 : 142);
        [foLbl setFrameOrigin:narrow ? NSMakePoint(12,40) : NSMakePoint(272,10)];
        [c.fadeOutSlider setFrameOrigin:narrow ? NSMakePoint(76,39) : NSMakePoint(344,9)];
        [c.fadeOutLabel setFrameOrigin:narrow ? NSMakePoint(212,40) : NSMakePoint(480,10)];
        [vLbl setFrameOrigin:narrow ? NSMakePoint(12,70) : NSMakePoint(540,10)];
        [c.volumeSlider setFrameOrigin:narrow ? NSMakePoint(76,69) : NSMakePoint(606,9)];
        [c.volumeLabel setFrameOrigin:narrow ? NSMakePoint(216,70) : NSMakePoint(746,10)];
        [fmtLbl setFrameOrigin:NSMakePoint(12,narrow ? 102 : 42)];
        [c.formatPopup setFrameOrigin:NSMakePoint(76,narrow ? 98 : 38)];
        [c.applyEQCheck setFrameOrigin:narrow ? NSMakePoint(12,130) : NSMakePoint(288,40)];
        [splitBtn setFrameOrigin:NSMakePoint(12,narrow ? 160 : 76)];
        [combBtn setFrameOrigin:NSMakePoint(156,narrow ? 160 : 76)];
        [expFrag setFrameOrigin:narrow ? NSMakePoint(12,194) : NSMakePoint(462,76)];
        y = NSMaxY(expBox.frame)+6;
        c.statusLabel.frame = NSMakeRect(12,y,w-24,20);
        return y+26;
    };
}

// ---------------------------------------------------------------- Loading

- (BOOL)isCurrentSong {
    return self.songURL && [self.songURL.path isEqualToString:self.player.currentSong.path];
}

- (void)syncWithPlayer {
    [self playerChanged];
}

- (void)refreshUpdateLock {
    self.panel.lockedForUpdate = [self.updatingSong.path isEqual:self.songURL.path];
    if (self.onUpdateLock) self.onUpdateLock(self.updatingSong);
}

- (void)playerChanged {
    [self refreshUpdateLock];
    if (!self.panel || self.panel.isHiddenOrHasHiddenAncestor) return;
    if (self.player.playing && self.previewEngine.playing) [self pausePreview];
    if (self.followsPlayer && self.songURL && !self.player.currentSong) {
        if (self.editState) self.drafts[self.songURL.path] = self.editState;
        self.loadToken++;
        self.songURL = nil;
        self.sourceWaveform = nil;
        [self.panel setSongActionsEnabled:NO];
        self.editState = nil;
        self.waveformView.waveform = nil;
        self.titleLabel.stringValue = @"No song loaded";
        self.metaLabel.stringValue = @"Choose a song in the player or open a file.";
        self.timeReadout.stringValue = @"";
        [self.previewEngine unload];
    } else if (self.followsPlayer && !self.isCurrentSong && self.player.currentSong) {
        [self loadSongURL:self.player.currentSong];
    } else if (self.isCurrentSong) {
        if (!self.followsPlayer) self.statusLabel.stringValue = @"Following the current song.";
        self.followsPlayer = YES;
        [self pausePreview];
    }
    if (self.previewEngine.loaded) self.previewEngine.volume = self.player.state.volume;
    [self updatePlayhead];
}

- (void)loadCurrentSong:(id)sender {
    if (self.player.currentSong && !self.isCurrentSong) [self loadSongURL:self.player.currentSong];
}

- (void)openAudioFile:(id)sender {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = YES;
    p.canChooseDirectories = NO;
    p.allowsMultipleSelection = NO;
    p.allowedFileTypes = @[@"mp3", @"m4a", @"m4b", @"aac", @"wav", @"aif", @"aiff", @"caf", @"flac"];
    [p beginWithCompletionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && p.URL) [self loadSongURL:p.URL];
    }];
}

- (void)loadSongURL:(NSURL *)url {
    if (!url) return;
    if (!self.panel) [self buildPanel];
    if (self.editState && self.songURL) self.drafts[self.songURL.path] = self.editState;
    [self.previewEngine unload];
    self.songURL = url;
    [self refreshUpdateLock];
    self.followsPlayer = self.isCurrentSong;
    [self.panel setSongActionsEnabled:NO];
    self.editState = nil;
    self.sourceWaveform = nil;
    self.loopSelection = NO;
    self.loopCheck.state = NSControlStateValueOff;
    self.undoButton.enabled = NO;
    [self.undoStack removeAllObjects];
    self.titleLabel.stringValue = url.lastPathComponent ?: @"Song";
    self.statusLabel.stringValue = self.followsPlayer
        ? @"0 Start   ·   1 End   ·   ← → 3 seconds   ·   ↑ ↓ Volume   ·   Shift-drag to select   ·   +/− Zoom"
        : @"Previewing a separate file. Click Load Current Song to follow the player.";
    self.metaLabel.stringValue = @"Loading waveform…";
    self.timeReadout.stringValue = @"";
    self.waveformView.waveform = nil;
    self.waveformView.playheadTime = 0;
    if (!self.followsPlayer) {
        [self.previewEngine load:url error:nil];
        self.previewEngine.volume = self.player.state.volume;
    }
    NSUInteger token = ++self.loadToken;
    NSURL *targetURL = url;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        WaveformData *wf = [AudioEditor loadWaveformForURL:targetURL bins:2400 error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.loadToken) return;
            if (!wf) {
                self.metaLabel.stringValue = err.localizedDescription ?: @"Could not decode audio file.";
                return;
            }
            self.sourceWaveform = wf;
            AudioEditState *draft = self.drafts[targetURL.path];
            self.editState = draft && fabs(draft.sourceDuration-wf.duration)<0.001 ? draft :
                [AudioEditState initialStateForDuration:wf.duration];
            self.waveformView.zoomLevel = 1.0;
            self.waveformView.scrollFraction = 0.0;
            self.zoomSlider.doubleValue = 1.0;
            self.scrollSlider.doubleValue = 0.0;
            [self refreshUI];
            [self updatePlayhead];
        });
    });
}

- (void)pushUndoState {
    if (!self.editState) return;
    [self.undoStack addObject:[self.editState copy]];
    if (self.undoStack.count > 40) [self.undoStack removeObjectAtIndex:0];
}

- (void)refreshUI {
    if (!self.editState || !self.sourceWaveform) return;
    [self.panel setSongActionsEnabled:YES];
    WaveformData *shown = [AudioEditor waveformForState:self.editState fromSource:self.sourceWaveform bins:2400];
    self.waveformView.waveform = shown;
    self.waveformView.selectionStart = self.editState.selectionStart;
    self.waveformView.selectionEnd = self.editState.selectionEnd;
    self.waveformView.fadeInSeconds = self.editState.fadeInSeconds;
    self.waveformView.fadeOutSeconds = self.editState.fadeOutSeconds;
    self.waveformView.markers = self.editState.markers;

    double dur = [self.editState editedDuration];
    self.metaLabel.stringValue = [NSString stringWithFormat:@"%@ · %.0f Hz · %lu ch · Original %@ → Edited %@ (%lu markers)",
                                  self.songURL.pathExtension.uppercaseString ?: @"AUDIO",
                                  self.sourceWaveform.sampleRate,
                                  (unsigned long)self.sourceWaveform.channels,
                                  FormatTime(self.sourceWaveform.duration),
                                  FormatTime(dur),
                                  (unsigned long)self.editState.markers.count];

    [self refreshSelectionReadout];

    self.fadeInSlider.doubleValue = self.editState.fadeInSeconds;
    self.fadeInLabel.stringValue = [NSString stringWithFormat:@"%.1f s", self.editState.fadeInSeconds];
    self.fadeOutSlider.doubleValue = self.editState.fadeOutSeconds;
    self.fadeOutLabel.stringValue = [NSString stringWithFormat:@"%.1f s", self.editState.fadeOutSeconds];
    self.volumeSlider.floatValue = self.editState.volumeGainDB;
    self.volumeLabel.stringValue = [NSString stringWithFormat:@"%+.1f dB", self.editState.volumeGainDB];
    self.applyEQCheck.state = self.editState.applyCurrentEQ ? NSControlStateValueOn : NSControlStateValueOff;
    self.undoButton.enabled = (self.undoStack.count > 0);
    self.zoomLabel.stringValue = [NSString stringWithFormat:@"%.1f×", self.waveformView.zoomLevel];
}

// ---------------------------------------------------------------- Preview Playback

// The player clock refers to the original file. The waveform may contain cuts or reversed spans.
- (double)sourceTime:(double)edited {
    double offset = 0;
    for (AudioEditSegment *seg in self.editState.segments) {
        if (edited < offset+seg.duration || seg == self.editState.segments.lastObject)
            return seg.reversed ? seg.end-(edited-offset) : seg.start+(edited-offset);
        offset += seg.duration;
    }
    return edited;
}

- (double)editedTime:(double)source {
    double offset = 0, nearest = 0, distance = DBL_MAX;
    for (AudioEditSegment *seg in self.editState.segments) {
        double local = seg.reversed ? seg.end-source : source-seg.start;
        double clamped = MAX(0, MIN(seg.duration,local));
        if (fabs(local-clamped) < distance) {
            nearest = offset+clamped;
            distance = fabs(local-clamped);
        }
        offset += seg.duration;
    }
    return nearest;
}

- (void)togglePreview:(id)sender {
    if (self.isCurrentSong) {
        [self.player togglePlay];
    } else if (self.previewEngine.playing) {
        [self pausePreview];
    } else if (self.previewEngine.loaded) {
        if (self.player.playing) [self.player togglePlay];
        self.previewEngine.effects = self.editState.applyCurrentEQ ? self.player.activeEffects : [AudioEffectSettings flatSettings];
        [self.previewEngine play];
    }
    [self updatePlayhead];
}

- (void)startPlayTimer {
    if (self.playTimer) return;
    __weak typeof(self) weakSelf = self;
    self.playTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) {
        [weakSelf updatePlayhead];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.playTimer forMode:NSRunLoopCommonModes];
}

- (void)updatePlayhead {
    BOOL live = self.isCurrentSong;
    BOOL playing = live ? self.player.playing : self.previewEngine.playing;
    NSString *title = playing ? @"⏸ Pause" : live ? @"▶ Play" : @"▶ Preview";
    if (![self.playButton.title isEqual:title]) self.playButton.title = title;
    if (!self.editState) { self.positionLabel.stringValue = @""; return; }
    double now = self.waveformView.scrubbing ? self.waveformView.playheadTime :
        [self editedTime:live ? self.player.playbackTime : self.previewEngine.currentTime];
    NSString *position = PreciseTime(now);
    if (![position isEqual:self.positionLabel.stringValue]) self.positionLabel.stringValue = position;
    if (self.waveformView.scrubbing) return;
    if (playing && self.loopSelection && !self.loopingBack && self.editState.selectionEnd > self.editState.selectionStart+.1 &&
        now >= self.editState.selectionEnd-.05) {
        self.loopingBack = YES;
        [self seekEditedTime:self.editState.selectionStart];
        self.loopingBack = NO;
        return;
    }
    if (self.waveformView.playheadTime != now) self.waveformView.playheadTime = now;
    self.scrollSlider.doubleValue = self.waveformView.scrollFraction;
}

- (void)audioEngineDidFinish:(AudioEngine *)engine ok:(BOOL)ok {
    if (ok && self.loopSelection && self.editState && !self.isCurrentSong) {
        self.previewEngine.currentTime = [self sourceTime:self.editState.selectionStart];
        [self.previewEngine play];
    }
    [self updatePlayhead];
}

- (void)seekSourceTime:(double)seconds {
    if (self.isCurrentSong) {
        double duration = self.player.playbackDuration;
        if (duration > 0) [self.player seekToFraction:MAX(0,MIN(seconds,duration-.1))/duration];
    } else if (self.previewEngine.loaded) {
        self.previewEngine.currentTime = MAX(0,MIN(seconds,self.previewEngine.duration-.1));
    }
}

- (void)seekEditedTime:(double)seconds {
    [self seekSourceTime:[self sourceTime:seconds]];
}

- (void)seekBy:(double)seconds {
    double time = self.isCurrentSong ? self.player.playbackTime : self.previewEngine.currentTime;
    [self seekSourceTime:time+seconds];
    [self updatePlayhead];
}

- (void)waveformView:(WaveformView *)view didSeekToTime:(double)seconds {
    [self seekEditedTime:seconds];
    [self updatePlayhead];
}

- (void)waveformView:(WaveformView *)view didChangeSelectionStart:(double)start end:(double)end {
    if (!self.editState) return;
    self.editState.selectionStart = start;
    self.editState.selectionEnd = end;
    [self refreshSelectionReadout];
}

- (void)refreshSelectionReadout {
    double start = self.editState.selectionStart, end = self.editState.selectionEnd;
    self.timeReadout.stringValue = [NSString stringWithFormat:@"Keep %@ – %@ (%@)",
                                    PreciseTime(start), PreciseTime(end), PreciseTime(MAX(0,end-start))];
    self.timeReadout.toolTip = @"Save and Export keep this range. Double-click the waveform to select the whole timeline.";
}

// ---------------------------------------------------------------- Edit Actions & Shortcuts

- (void)setStartPoint:(id)sender {
    if (self.panel.lockedForUpdate) return;
    if (!self.editState) return;
    double t = self.waveformView.playheadTime;
    self.editState.selectionStart = MIN(t, MAX(0.0, self.editState.selectionEnd - 0.05));
    [self refreshUI];
}

- (void)setEndPoint:(id)sender {
    if (self.panel.lockedForUpdate) return;
    if (!self.editState) return;
    double t = self.waveformView.playheadTime;
    self.editState.selectionEnd = MAX(t, MIN([self.editState editedDuration], self.editState.selectionStart + 0.05));
    [self refreshUI];
}

- (void)toggleLoopSelection:(id)sender {
    if (!self.editState) { self.loopCheck.state = NSControlStateValueOff; return; }
    self.loopSelection = !self.loopSelection;
    if (self.loopSelection) [self seekEditedTime:self.editState.selectionStart];
    self.loopCheck.state = self.loopSelection ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)zoomIn:(id)sender {
    double z = MIN(32.0, self.waveformView.zoomLevel * 1.5);
    self.waveformView.zoomLevel = z;
    self.zoomSlider.doubleValue = z;
    self.zoomLabel.stringValue = [NSString stringWithFormat:@"%.1f×", z];
}

- (void)zoomOut:(id)sender {
    double z = MAX(1.0, self.waveformView.zoomLevel / 1.5);
    self.waveformView.zoomLevel = z;
    self.zoomSlider.doubleValue = z;
    self.zoomLabel.stringValue = [NSString stringWithFormat:@"%.1f×", z];
}

- (void)zoomSliderChanged:(NSSlider *)sender {
    self.waveformView.zoomLevel = sender.doubleValue;
    self.zoomLabel.stringValue = [NSString stringWithFormat:@"%.1f×", self.waveformView.zoomLevel];
}

- (void)scrollSliderChanged:(NSSlider *)sender {
    self.waveformView.scrollFraction = sender.doubleValue;
}

- (void)trimSelection:(id)sender {
    if (self.panel.lockedForUpdate) return;
    if (!self.editState) return;
    [self pushUndoState];
    if ([self.editState trimToSelection]) {
        self.statusLabel.stringValue = [NSString stringWithFormat:@"Trimmed to %@. Save to update the song or export a copy.", FormatTime([self.editState editedDuration])];
        [self refreshUI];
    } else {
        [self.undoStack removeLastObject];
    }
}

- (void)cutMiddle:(id)sender {
    if (!self.editState) return;
    [self pushUndoState];
    if ([self.editState cutSelectionFromMiddle]) {
        self.statusLabel.stringValue = [NSString stringWithFormat:@"Removed middle section. New duration: %@", FormatTime([self.editState editedDuration])];
        [self refreshUI];
    } else {
        [self.undoStack removeLastObject];
        self.statusLabel.stringValue = @"Select an interior section to cut from the middle.";
    }
}

- (void)removeSilence:(id)sender {
    if (!self.songURL || !self.editState) return;
    NSError *err = nil;
    NSArray<AudioEditSegment *> *segs = nil;
    if (![AudioEditor detectNonSilentSegmentsInURL:self.songURL thresholdDB:-45.0f minSilenceSeconds:1.5 removeInternal:YES outSegments:&segs error:&err]) {
        self.statusLabel.stringValue = err.localizedDescription ?: @"Could not detect silence.";
        return;
    }
    [self pushUndoState];
    self.editState.segments = [segs mutableCopy];
    self.editState.selectionStart = 0.0;
    self.editState.selectionEnd = [self.editState editedDuration];
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Removed silence (%lu segment(s) kept, duration %@).",
                                    (unsigned long)segs.count, FormatTime([self.editState editedDuration])];
    [self refreshUI];
}

- (void)reverseSelection:(id)sender {
    if (!self.editState) return;
    [self pushUndoState];
    if ([self.editState reverseSelection]) {
        // The range was consumed by Reverse. Keep the surrounding audio on Save.
        self.editState.selectionStart = 0;
        self.editState.selectionEnd = self.editState.editedDuration;
        self.statusLabel.stringValue = @"Reversed selected audio region.";
        [self refreshUI];
    } else {
        [self.undoStack removeLastObject];
    }
}

- (void)addMarker:(id)sender {
    if (!self.editState) return;
    [self pushUndoState];
    [self.editState addMarkerAt:self.waveformView.playheadTime];
    self.statusLabel.stringValue = [NSString stringWithFormat:@"Added split marker at %@.", FormatTime(self.waveformView.playheadTime)];
    [self refreshUI];
}

- (void)clearMarkers:(id)sender {
    if (!self.editState || self.editState.markers.count == 0) return;
    [self pushUndoState];
    [self.editState clearMarkers];
    self.statusLabel.stringValue = @"Cleared all markers.";
    [self refreshUI];
}

- (void)undoEdit:(id)sender {
    if (self.panel.lockedForUpdate) return;
    if (self.undoStack.count == 0) return;
    self.editState = self.undoStack.lastObject;
    [self.undoStack removeLastObject];
    self.statusLabel.stringValue = @"Undid last edit.";
    [self refreshUI];
}

- (void)resetEdits:(id)sender {
    if (!self.sourceWaveform) return;
    [self pushUndoState];
    self.editState = [AudioEditState initialStateForDuration:self.sourceWaveform.duration];
    self.statusLabel.stringValue = @"Reset all edits to original audio.";
    [self refreshUI];
}

- (void)fadeChanged:(id)sender {
    if (!self.editState) return;
    self.editState.fadeInSeconds = round(self.fadeInSlider.doubleValue * 2.0) / 2.0;
    self.editState.fadeOutSeconds = round(self.fadeOutSlider.doubleValue * 2.0) / 2.0;
    [self refreshUI];
}

- (void)volumeChanged:(id)sender {
    if (!self.editState) return;
    self.editState.volumeGainDB = roundf(self.volumeSlider.floatValue * 2.0f) / 2.0f;
    [self refreshUI];
}

- (void)applyEQToggled:(id)sender {
    if (!self.editState) return;
    self.editState.applyCurrentEQ = (self.applyEQCheck.state == NSControlStateValueOn);
}

// ---------------------------------------------------------------- Exports

- (AudioExportFormat)selectedFormat {
    return (AudioExportFormat)MAX(0, self.formatPopup.indexOfSelectedItem);
}

- (void)saveSong:(id)sender {
    [self writeSong:self.songURL update:YES];
}

- (void)exportEditedAudio:(id)sender {
    [self writeSong:self.songURL update:NO];
}

- (BOOL)busy {
    return self.writing || self.updatingSong || self.exportPanel;
}

- (void)exportSelection:(id)sender {
    if (!self.editState || self.busy) return;
    [self writeSong:self.songURL timeline:self.editState update:NO fragment:YES];
}

- (void)message:(NSString *)message details:(NSString *)details {
    [self.workspace showNotice:NoticeMessage title:message detail:details actionTitle:nil action:nil dismissTitle:@"Close" dismiss:nil];
}

- (void)writeSong:(NSURL *)song update:(BOOL)update {
    if (!song || self.busy) return;
    // The effects tab can be used without opening the editor, or while the
    // editor is displaying a different file. Never borrow another song's cuts.
    AudioEditState *timeline = [song.path isEqual:self.songURL.path] ? self.editState : nil;
    if (!timeline) timeline = self.drafts[song.path];
    if (!timeline && [song.path isEqual:self.player.currentSong.path] && self.player.playbackDuration > 0)
        timeline = [AudioEditState initialStateForDuration:self.player.playbackDuration];
    if (!timeline) {
        [self message:@"Audio is unavailable." details:@"Load the song before saving."];
        return;
    }
    [self writeSong:song timeline:timeline update:update fragment:NO];
}

- (void)changeExportFormat:(NSPopUpButton *)popup {
    NSSavePanel *panel = self.exportPanel;
    NSString *ext = popup.indexOfSelectedItem == AudioExportFormatALAC+1 ? @"mp3" :
                    [AudioEditor fileExtensionForFormat:(AudioExportFormat)popup.indexOfSelectedItem];
    NSString *base = panel.nameFieldStringValue.stringByDeletingPathExtension;
    panel.allowedFileTypes = @[ext];
    panel.nameFieldStringValue = [base stringByAppendingPathExtension:ext];
}

- (void)writeSong:(NSURL *)song timeline:(AudioEditState *)timeline update:(BOOL)update fragment:(BOOL)fragment {
    if (self.busy) return;
    // The blue endpoints delimit the output. Seeking the red playhead has no effect on them.
    double start = timeline.selectionStart, end = timeline.selectionEnd;
    if (fragment || start > 0 || end < timeline.editedDuration) {
        timeline = [timeline copy];
        if (![timeline trimToSelection]) {
            [self message:@"Select a longer section." details:@"Leave at least 0.05 seconds between the blue Start and End markers."];
            return;
        }
    }
    BOOL current = [song.path isEqual:self.player.currentSong.path];
    AudioEffectSettings *settings = fragment && !timeline.applyCurrentEQ ?
        [AudioEffectSettings flatSettings] : self.player.activeEffects;
    SongWriter *job = [[SongWriter alloc] initWithURL:song timeline:timeline effects:settings
                                          loudness:current ? self.player.currentSongLoudnessDB : nil];
    NSString *summary = [NSString stringWithFormat:@"Keep %@ – %@   ·   Output %@   ·   %@",
                          PreciseTime(start), PreciseTime(end), PreciseTime(job.outputDuration), job.effects.shortSummary];
    if (update) {
        if (!job.hasAudioChanges) {
            [self message:@"No changes yet." details:@"Set Start (0) or End (1) at the red cursor, edit the timeline, or apply an effect."];
            return;
        }
        self.updatingSong = song;
        [self refreshUpdateLock];
        [self.workspace setSongActionsBusy:YES];
        __weak typeof(self) weakSelf = self;
        NSString *detail = [summary stringByAppendingString:
            @"\nBackup in .Easy Player Backups beside the song. Re-encoding may change quality or tags."];
        [self.workspace showNotice:NoticeConfirmUpdate title:[NSString stringWithFormat:@"Update “%@”?",song.lastPathComponent]
            detail:detail actionTitle:@"Save (Update)" action:^{
                [weakSelf runWriter:job destination:song update:YES lossless:NO fragment:NO];
            } dismissTitle:@"Cancel" dismiss:^{
                [weakSelf endWrite];
            }];
    } else {
        NSSavePanel *sp = [NSSavePanel savePanel];
        sp.title = fragment ? @"Export Selection" : @"Export as new file";
        sp.prompt = @"Export";
        sp.message = [NSString stringWithFormat:@"%@\n%@",song.lastPathComponent,summary];
        sp.directoryURL = song.URLByDeletingLastPathComponent;
        sp.canCreateDirectories = YES;
        sp.allowsOtherFileTypes = NO;
        sp.extensionHidden = NO;
        NSPopUpButton *format = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,240,28) pullsDown:NO];
        [format addItemsWithTitles:AudioEditor.formatDisplayNames];
        if (SongWriter.mp3Encoder) [format addItemWithTitle:@"MP3 (LAME V0)"];
        [format selectItemAtIndex:self.selectedFormat];
        format.target = self;
        format.action = @selector(changeExportFormat:);
        sp.accessoryView = format;
        NSString *ext = [AudioEditor fileExtensionForFormat:self.selectedFormat];
        sp.allowedFileTypes = @[ext];
        sp.nameFieldStringValue = [NSString stringWithFormat:@"%@ (%@).%@",
                                    song.lastPathComponent.stringByDeletingPathExtension,fragment ? @"fragment" : @"edited",ext];
        [self chooseOutput:sp accepted:^{
            [self runWriter:job destination:sp.URL update:NO
                   lossless:format.indexOfSelectedItem == AudioExportFormatALAC fragment:fragment];
        }];
    }
}

- (void)endWrite {
    self.updatingSong = nil;
    self.writing = NO;
    [self.workspace setSongActionsBusy:NO];
    [self refreshUpdateLock];
}

- (void)runWriter:(SongWriter *)job destination:(NSURL *)destination update:(BOOL)update
         lossless:(BOOL)lossless fragment:(BOOL)fragment {
    self.writing = YES;
    [self.workspace showNotice:NoticeProgress title:update ? @"Updating audio…" : @"Exporting audio…" detail:destination.lastPathComponent
                   actionTitle:nil action:nil dismissTitle:nil dismiss:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool {
            NSError *error = nil;
            BOOL ok = [job writeToURL:destination update:update losslessM4A:lossless error:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishWriter:job destination:destination update:update fragment:fragment success:ok error:error];
            });
        }
    });
}

- (void)finishWriter:(SongWriter *)job destination:(NSURL *)destination update:(BOOL)update
            fragment:(BOOL)fragment success:(BOOL)ok error:(NSError *)error {
    [self endWrite];
    if (ok) error = nil;
    if (!ok && !error) error = [NSError errorWithDomain:@"EasyPlayerExport" code:1
                                              userInfo:@{NSLocalizedDescriptionKey:@"Audio could not be rendered."}];
    [self.history record:update ? HistoryUpdateAudio : HistoryExportEdited song:job.source
                    from:job.source destination:update ? job.backup : destination
                 details:@{@"editor":@YES,@"selectionOnly":@(fragment),@"format":destination.pathExtension,
                           @"effects":job.effects.toDictionary,@"seconds":@(job.outputDuration)}
                   error:error];
    if (!ok) {
        [self message:update ? @"Could not update the song." : @"Export failed." details:error.localizedDescription];
        return;
    }
    if (update) {
        [self.drafts removeObjectForKey:job.source.path];
        if ([self.songURL.path isEqual:job.source.path]) {
            self.editState = nil;
            [self loadSongURL:job.source];
        }
    }
    BOOL refreshed = [self.player reloadRenderedSong:destination effects:job.effects duration:job.outputDuration];
    NSURL *reveal = update ? job.backup : destination;
    NSString *info = update ? @"The original is in .Easy Player Backups beside the song." : destination.path;
    if (!refreshed) info = @"The file was written, but Pilnigs Mp3 Player could not refresh the library or playback.";
    NSString *title = [NSString stringWithFormat:@"%@ — %@",update ? @"Song updated" : @"Export complete",destination.lastPathComponent];
    [self.workspace showNotice:NoticeComplete title:title detail:info actionTitle:update ? @"Show Backup" : @"Show in Finder" action:^{
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[reveal]];
    } dismissTitle:@"Done" dismiss:nil];
}

// Split and Combine also use modeless panels. Capture the user's inputs before
// returning to the event loop so advancing the queue cannot retarget the work.
- (void)chooseOutput:(NSSavePanel *)panel accepted:(void (^)(void))accepted {
    self.exportPanel = panel;
    [self.workspace setSongActionsBusy:YES];
    [panel beginWithCompletionHandler:^(NSModalResponse result) {
        self.exportPanel = nil;
        BOOL multiple = [panel isKindOfClass:NSOpenPanel.class] && ((NSOpenPanel *)panel).allowsMultipleSelection;
        if (result == NSModalResponseOK && (multiple ? ((NSOpenPanel *)panel).URLs.count > 0 : panel.URL != nil)) accepted();
        else [self.workspace setSongActionsBusy:NO];
    }];
}

- (void)renderFiles:(NSString *)title work:(NSString *(^)(NSError **))work {
    self.writing = YES;
    [self.workspace showNotice:NoticeProgress title:title detail:@"" actionTitle:nil action:nil dismissTitle:nil dismiss:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *err = nil;
        NSString *result = work(&err);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self endWrite];
            [self message:result ? @"Export complete" : @"Export failed"
                  details:result ?: err.localizedDescription ?: @"Could not render audio."];
        });
    });
}

- (void)splitAtMarkers:(id)sender {
    if (self.busy) return;
    if (!self.songURL || !self.editState || self.editState.markers.count == 0) {
        self.statusLabel.stringValue = @"Add at least one marker before splitting.";
        return;
    }
    NSURL *source = self.songURL;
    AudioEditState *timeline = [self.editState copy];
    AudioEffectSettings *effects = [self.player.activeEffects copy];
    NSNumber *loudness = self.isCurrentSong ? self.player.currentSongLoudnessDB : nil;
    AudioExportFormat format = self.selectedFormat;
    NSOpenPanel *op = [NSOpenPanel openPanel];
    op.canChooseFiles = NO;
    op.canChooseDirectories = YES;
    op.canCreateDirectories = YES;
    op.prompt = @"Export Split Files Here";
    op.directoryURL = source.URLByDeletingLastPathComponent;
    [self chooseOutput:op accepted:^{
        NSURL *folder = op.URL;
        [self renderFiles:@"Splitting audio…" work:^NSString *(NSError **err) {
            NSArray *files = [AudioEditor splitURL:source state:timeline effects:effects loudnessDB:loudness
                                         intoFolder:folder format:format error:err];
            return files.count ? [NSString stringWithFormat:@"Exported %lu files to %@.",(unsigned long)files.count,folder.path] : nil;
        }];
    }];
}

- (void)combineFiles:(id)sender {
    if (self.busy) return;
    NSOpenPanel *op = [NSOpenPanel openPanel];
    op.title = @"Choose Audio Files to Combine (2 or more)";
    op.canChooseFiles = YES;
    op.canChooseDirectories = NO;
    op.allowsMultipleSelection = YES;
    op.allowedFileTypes = @[@"mp3", @"m4a", @"m4b", @"aac", @"wav", @"aif", @"aiff", @"caf", @"flac"];
    AudioExportFormat fmt = self.selectedFormat;
    [self chooseOutput:op accepted:^{
        NSArray<NSURL *> *urls = op.URLs;
        if (urls.count < 2) {
            [self endWrite];
            [self message:@"Select at least two files." details:@"Use Command-click to select multiple songs."];
            return;
        }
        NSSavePanel *sp = [NSSavePanel savePanel];
        sp.title = @"Save Combined Audio File";
        sp.nameFieldStringValue = [@"Combined" stringByAppendingPathExtension:[AudioEditor fileExtensionForFormat:fmt]];
        sp.directoryURL = urls.firstObject.URLByDeletingLastPathComponent;
        [self chooseOutput:sp accepted:^{
            NSURL *destination = sp.URL;
            [self renderFiles:@"Combining audio…" work:^NSString *(NSError **err) {
                if (![AudioEditor combineURLs:urls toURL:destination format:fmt error:err]) return nil;
                return [NSString stringWithFormat:@"Combined %lu files into %@.",(unsigned long)urls.count,destination.path];
            }];
        }];
    }];
}

@end
