#import "EffectsWindowController.h"
#import "Controls.h"

static const CGFloat kWindowWidth = 780.0;
static const CGFloat kEffectsHeight = 524.0;
static const CGFloat kHistoryHeight = 246.0;
static const CGFloat kHeaderBottomY = 48.0;

@interface EffectsWindowController () <NSTableViewDataSource, NSTableViewDelegate>
@property (strong) SoundManager *sound;
@property (strong) PlayerController *player;
@property (strong, readwrite) DockContent *panel;

// Header
@property (strong) NSButton *collapseButton;
@property (strong) NSTextField *songLabel;
@property (strong) NSTextField *scopeBadge;
@property (strong) NSButton *resetFlatButton;

// Collapsible Audio Effects container
@property (strong) NSView *effectsContainer;
@property (strong) NSPopUpButton *presetPopup;
@property (strong) NSButton *savePresetButton;
@property (strong) NSButton *deletePresetButton;
@property (strong) NSButton *eqEnabledCheck;

@property (strong) NSMutableArray<NSSlider *> *bandSliders;
@property (strong) NSMutableArray<NSTextField *> *bandValueLabels;

@property (strong) NSSlider *bassSlider;
@property (strong) NSTextField *bassValueLabel;
@property (strong) NSButton *normalizeCheck;
@property (strong) NSTextField *normalizeStatusLabel;
@property (strong) NSSlider *speedSlider;
@property (strong) NSTextField *speedValueLabel;
@property (strong) NSSlider *pitchSlider;
@property (strong) NSTextField *pitchValueLabel;

// Section 1 Sound Extras
@property (strong) NSSlider *balanceSlider;
@property (strong) NSTextField *balanceValueLabel;
@property (strong) NSButton *monoCheck;
@property (strong) NSPopUpButton *reverbPresetPopup;
@property (strong) NSSlider *reverbMixSlider;
@property (strong) NSTextField *reverbMixLabel;
@property (strong) NSSlider *highPassSlider;
@property (strong) NSTextField *highPassLabel;
@property (strong) NSSlider *lowPassSlider;
@property (strong) NSTextField *lowPassLabel;
@property (strong) NSButton *compressorCheck;
@property (strong) NSSlider *compThreshSlider;
@property (strong) NSTextField *compThreshLabel;
@property (strong) NSButton *limiterCheck;
@property (strong) NSSlider *crossfadeSlider;
@property (strong) NSTextField *crossfadeLabel;
@property (strong) NSButton *perDeviceCheck;
@property (strong) NSTextField *outputDeviceLabel;

// Per-song Checkbox History container
@property (strong) NSBox *historyBox;
@property (strong) NSButton *alwaysPlayCheck;
@property (strong) NSTableView *changesTable;
@property (strong) NSButton *allChanges;
@property (strong) NSPopUpButton *versionPopup;
@property (strong) NSButton *saveVersionButton;
@property (strong) NSButton *snapshotButton;

// Cached data
@property (copy) NSArray<EQPreset *> *cachedPresets;
@property (copy) NSArray<SongChange *> *cachedChanges;
@property (copy) NSArray<SongVersion *> *cachedVersions;
@property BOOL collapsed;
@property BOOL refreshing;
@end

@implementation EffectsWindowController

- (instancetype)initWithSound:(SoundManager *)sound player:(PlayerController *)player {
    self = [super init];
    if (!self) return nil;
    self.sound = sound;
    self.player = player;
    self.bandSliders = [NSMutableArray array];
    self.bandValueLabels = [NSMutableArray array];
    self.collapsed = sound.effectsPanelCollapsed;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refresh)
                                                 name:SoundSettingsDidChangeNotification
                                               object:nil];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)show {
    if (!self.panel) [self buildPanel];
    [self refresh];
    if (self.onShow) self.onShow(self.panel);
}

- (void)showHistorySection {
    [self show];
    [self.panel.window makeFirstResponder:self.changesTable];
    [self.panel scrollRectToVisible:self.historyBox.frame];
}

- (CGFloat)contentHeightForCollapsed:(BOOL)collapsed {
    return (collapsed ? kHeaderBottomY : (kHeaderBottomY + kEffectsHeight + 6.0)) + kHistoryHeight + 16.0;
}

- (void)buildPanel {
    CGFloat h = [self contentHeightForCollapsed:self.collapsed];
    NSRect frame = NSMakeRect(0, 0, kWindowWidth, h);
    DockContent *root = [[DockContent alloc] initWithFrame:frame];
    self.panel = root;
    [root installSongActionsWithTarget:self save:@selector(saveSong:) export:@selector(exportEdited:)];
    root.minimumWidth = 454;

    // --- Header Bar ---
    self.collapseButton = [NSButton buttonWithTitle:@"▾ Audio Effects" target:self action:@selector(toggleCollapse:)];
    self.collapseButton.frame = NSMakeRect(16, 10, 148, 28);
    self.collapseButton.bezelStyle = NSBezelStyleRounded;
    [root addSubview:self.collapseButton];

    self.songLabel = MakeLabel(NSMakeRect(174, 14, 372, 20), 13, YES, NSColor.labelColor, NSTextAlignmentLeft);
    self.songLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [root addSubview:self.songLabel];

    self.scopeBadge = MakeLabel(NSMakeRect(552, 16, 118, 18), 11, YES, RGB(60, 110, 165), NSTextAlignmentRight);
    [root addSubview:self.scopeBadge];

    self.resetFlatButton = [NSButton buttonWithTitle:@"Reset Flat" target:self action:@selector(resetFlat:)];
    self.resetFlatButton.frame = NSMakeRect(kWindowWidth - 104, 11, 88, 26);
    [root addSubview:self.resetFlatButton];

    // --- Collapsible Audio Effects Container ---
    FlippedView *ec = [[FlippedView alloc] initWithFrame:NSMakeRect(0, kHeaderBottomY, kWindowWidth, kEffectsHeight)];
    self.effectsContainer = ec;
    [root addSubview:ec];

    // Presets Row
    [ec addSubview:MakeLabel(NSMakeRect(16, 8, 50, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft)];
    ((NSTextField *)ec.subviews.lastObject).stringValue = @"Preset:";

    self.presetPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(68, 3, 198, 26) pullsDown:NO];
    self.presetPopup.target = self;
    self.presetPopup.action = @selector(presetPicked:);
    [ec addSubview:self.presetPopup];

    self.savePresetButton = [NSButton buttonWithTitle:@"Save Preset…" target:self action:@selector(savePreset:)];
    self.savePresetButton.frame = NSMakeRect(274, 3, 114, 26);
    [ec addSubview:self.savePresetButton];

    self.deletePresetButton = [NSButton buttonWithTitle:@"Delete" target:self action:@selector(deletePreset:)];
    self.deletePresetButton.frame = NSMakeRect(394, 3, 72, 26);
    [ec addSubview:self.deletePresetButton];

    self.eqEnabledCheck = [NSButton checkboxWithTitle:@"Enable 10-Band Equaliser" target:self action:@selector(toggleEQEnabled:)];
    self.eqEnabledCheck.frame = NSMakeRect(486, 6, 200, 22);
    [ec addSubview:self.eqEnabledCheck];

    // 10-Band Equaliser Box
    NSBox *eqBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 36, kWindowWidth - 32, 168)];
    eqBox.title = @"10-Band Equaliser (-12 dB to +12 dB)";
    FlippedView *eqContent = [[FlippedView alloc] initWithFrame:eqBox.contentView.bounds];
    eqBox.contentView = eqContent;
    [ec addSubview:eqBox];

    NSArray<NSString *> *bandLabels = EQBandLabels();
    NSMutableArray<NSTextField *> *frequencies = [NSMutableArray array];
    CGFloat colW = 71.0;
    CGFloat startX = 14.0;
    for (NSUInteger i = 0; i < kEQBandCount; i++) {
        CGFloat x = startX + i * colW;
        NSTextField *val = MakeLabel(NSMakeRect(x, 4, colW - 6, 16), 10, NO, NSColor.labelColor, NSTextAlignmentCenter);
        val.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular];
        val.stringValue = @"0.0";
        [eqContent addSubview:val];
        [self.bandValueLabels addObject:val];

        NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(x + (colW - 6 - 24) / 2.0, 22, 24, 96)];
        sl.minValue = -12.0;
        sl.maxValue = 12.0;
        sl.doubleValue = 0.0;
        sl.continuous = YES;
        sl.tag = (NSInteger)i;
        sl.target = self;
        sl.action = @selector(bandSliderChanged:);
        [eqContent addSubview:sl];
        [self.bandSliders addObject:sl];

        NSTextField *hz = MakeLabel(NSMakeRect(x, 122, colW - 6, 16), 11, YES, NSColor.labelColor, NSTextAlignmentCenter);
        hz.stringValue = bandLabels[i];
        [eqContent addSubview:hz];
        [frequencies addObject:hz];
    }

    // Tone, Loudness & Speed Box
    NSBox *toneBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 212, kWindowWidth - 32, 138)];
    toneBox.title = @"Bass Boost, Loudness Normalisation, Speed & Pitch";
    FlippedView *tc = [[FlippedView alloc] initWithFrame:toneBox.contentView.bounds];
    toneBox.contentView = tc;
    [ec addSubview:toneBox];

    // Row 1: Bass Boost
    NSTextField *bassLbl = MakeLabel(NSMakeRect(12, 9, 118, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    bassLbl.stringValue = @"Bass Boost:";
    [tc addSubview:bassLbl];

    self.bassSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(132, 8, 200, 20)];
    self.bassSlider.minValue = 0.0;
    self.bassSlider.maxValue = 12.0;
    self.bassSlider.continuous = YES;
    self.bassSlider.target = self;
    self.bassSlider.action = @selector(bassSliderChanged:);
    [tc addSubview:self.bassSlider];

    self.bassValueLabel = MakeLabel(NSMakeRect(340, 9, 68, 18), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.bassValueLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    [tc addSubview:self.bassValueLabel];

    NSButton *bassReset = [NSButton buttonWithTitle:@"0" target:self action:@selector(resetBass:)];
    bassReset.frame = NSMakeRect(412, 5, 46, 24);
    [tc addSubview:bassReset];

    NSTextField *bassHint = MakeLabel(NSMakeRect(468, 9, 250, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    bassHint.stringValue = @"Low-shelf boost (85 Hz)";
    [tc addSubview:bassHint];

    // Row 2: Automatic Loudness Normalisation
    self.normalizeCheck = [NSButton checkboxWithTitle:@"Automatic loudness normalisation"
                                               target:self action:@selector(toggleNormalize:)];
    self.normalizeCheck.frame = NSMakeRect(12, 36, 332, 22);
    [tc addSubview:self.normalizeCheck];

    self.normalizeStatusLabel = MakeLabel(NSMakeRect(352, 38, 376, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    self.normalizeStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [tc addSubview:self.normalizeStatusLabel];

    // Row 3: Playback Speed
    NSTextField *spdLbl = MakeLabel(NSMakeRect(12, 66, 118, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    spdLbl.stringValue = @"Playback Speed:";
    [tc addSubview:spdLbl];

    self.speedSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(132, 65, 200, 20)];
    self.speedSlider.minValue = 0.5;
    self.speedSlider.maxValue = 2.0;
    self.speedSlider.continuous = YES;
    self.speedSlider.target = self;
    self.speedSlider.action = @selector(speedSliderChanged:);
    [tc addSubview:self.speedSlider];

    self.speedValueLabel = MakeLabel(NSMakeRect(340, 66, 68, 18), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.speedValueLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    [tc addSubview:self.speedValueLabel];

    NSButton *spdReset = [NSButton buttonWithTitle:@"1×" target:self action:@selector(resetSpeed:)];
    spdReset.frame = NSMakeRect(412, 62, 46, 24);
    [tc addSubview:spdReset];

    NSTextField *spdHint = MakeLabel(NSMakeRect(468, 66, 250, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    spdHint.stringValue = @"Pitch preserved (0.50× – 2.00×)";
    [tc addSubview:spdHint];

    // Row 4: Pitch Adjustment
    NSTextField *pitchLbl = MakeLabel(NSMakeRect(12, 94, 118, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    pitchLbl.stringValue = @"Pitch:";
    [tc addSubview:pitchLbl];

    self.pitchSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(132, 93, 200, 20)];
    self.pitchSlider.minValue = -12.0;
    self.pitchSlider.maxValue = 12.0;
    self.pitchSlider.continuous = YES;
    self.pitchSlider.target = self;
    self.pitchSlider.action = @selector(pitchSliderChanged:);
    [tc addSubview:self.pitchSlider];

    self.pitchValueLabel = MakeLabel(NSMakeRect(340, 94, 68, 18), 12, NO, NSColor.labelColor, NSTextAlignmentLeft);
    self.pitchValueLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    [tc addSubview:self.pitchValueLabel];

    NSButton *pitchReset = [NSButton buttonWithTitle:@"0" target:self action:@selector(resetPitch:)];
    pitchReset.frame = NSMakeRect(412, 90, 46, 24);
    [tc addSubview:pitchReset];

    NSTextField *pitchHint = MakeLabel(NSMakeRect(468, 94, 250, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    pitchHint.stringValue = @"Semitones (-12.0 to +12.0 st)";
    [tc addSubview:pitchHint];

    // --- Advanced Effects, Filters, Dynamics & Output Box ---
    NSBox *advBox = [[NSBox alloc] initWithFrame:NSMakeRect(16, 356, kWindowWidth - 32, 160)];
    advBox.title = @"Space, Filters, Dynamics & Output";
    FlippedView *ac = [[FlippedView alloc] initWithFrame:advBox.contentView.bounds];
    advBox.contentView = ac;
    [ec addSubview:advBox];

    // Row 1: Balance + Mono + Reverb
    NSTextField *balLbl = MakeLabel(NSMakeRect(12, 10, 62, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    balLbl.stringValue = @"Balance:";
    [ac addSubview:balLbl];

    self.balanceSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(76, 9, 130, 20)];
    self.balanceSlider.minValue = -1.0;
    self.balanceSlider.maxValue = 1.0;
    self.balanceSlider.continuous = YES;
    self.balanceSlider.target = self;
    self.balanceSlider.action = @selector(balanceChanged:);
    [ac addSubview:self.balanceSlider];

    self.balanceValueLabel = MakeLabel(NSMakeRect(210, 10, 52, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.balanceValueLabel];

    self.monoCheck = [NSButton checkboxWithTitle:@"Mono" target:self action:@selector(monoToggled:)];
    self.monoCheck.frame = NSMakeRect(268, 8, 66, 22);
    [ac addSubview:self.monoCheck];

    NSTextField *revLbl = MakeLabel(NSMakeRect(346, 10, 54, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    revLbl.stringValue = @"Reverb:";
    [ac addSubview:revLbl];

    self.reverbPresetPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(402, 6, 132, 24) pullsDown:NO];
    for (NSString *rn in ReverbPresetNames()) [self.reverbPresetPopup addItemWithTitle:rn];
    self.reverbPresetPopup.target = self;
    self.reverbPresetPopup.action = @selector(reverbChanged:);
    [ac addSubview:self.reverbPresetPopup];

    self.reverbMixSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(542, 9, 130, 20)];
    self.reverbMixSlider.minValue = 0.0;
    self.reverbMixSlider.maxValue = 100.0;
    self.reverbMixSlider.continuous = YES;
    self.reverbMixSlider.target = self;
    self.reverbMixSlider.action = @selector(reverbChanged:);
    [ac addSubview:self.reverbMixSlider];

    self.reverbMixLabel = MakeLabel(NSMakeRect(678, 10, 48, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.reverbMixLabel];

    // Row 2: High-pass & Low-pass filters
    NSTextField *hpLbl = MakeLabel(NSMakeRect(12, 42, 74, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    hpLbl.stringValue = @"High-Pass:";
    [ac addSubview:hpLbl];

    self.highPassSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(88, 41, 180, 20)];
    self.highPassSlider.minValue = 0.0;
    self.highPassSlider.maxValue = 2000.0;
    self.highPassSlider.continuous = YES;
    self.highPassSlider.target = self;
    self.highPassSlider.action = @selector(filtersChanged:);
    [ac addSubview:self.highPassSlider];

    self.highPassLabel = MakeLabel(NSMakeRect(274, 42, 74, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.highPassLabel];

    NSTextField *lpLbl = MakeLabel(NSMakeRect(360, 42, 72, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    lpLbl.stringValue = @"Low-Pass:";
    [ac addSubview:lpLbl];

    self.lowPassSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(434, 41, 194, 20)];
    self.lowPassSlider.minValue = 1000.0;
    self.lowPassSlider.maxValue = 20000.0;
    self.lowPassSlider.continuous = YES;
    self.lowPassSlider.target = self;
    self.lowPassSlider.action = @selector(filtersChanged:);
    [ac addSubview:self.lowPassSlider];

    self.lowPassLabel = MakeLabel(NSMakeRect(634, 42, 92, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.lowPassLabel];

    // Row 3: Compressor & Limiter
    self.compressorCheck = [NSButton checkboxWithTitle:@"Compressor" target:self action:@selector(dynamicsChanged:)];
    self.compressorCheck.frame = NSMakeRect(12, 72, 108, 22);
    [ac addSubview:self.compressorCheck];

    NSTextField *ctLbl = MakeLabel(NSMakeRect(124, 74, 68, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    ctLbl.stringValue = @"Threshold:";
    [ac addSubview:ctLbl];

    self.compThreshSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(194, 73, 150, 20)];
    self.compThreshSlider.minValue = -30.0;
    self.compThreshSlider.maxValue = 0.0;
    self.compThreshSlider.continuous = YES;
    self.compThreshSlider.target = self;
    self.compThreshSlider.action = @selector(dynamicsChanged:);
    [ac addSubview:self.compThreshSlider];

    self.compThreshLabel = MakeLabel(NSMakeRect(350, 74, 64, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.compThreshLabel];

    self.limiterCheck = [NSButton checkboxWithTitle:@"Peak Limiter (−1 dBFS)" target:self action:@selector(dynamicsChanged:)];
    self.limiterCheck.frame = NSMakeRect(434, 72, 190, 22);
    [ac addSubview:self.limiterCheck];

    // Row 4: Crossfade & Per-Output-Device settings
    NSTextField *xfLbl = MakeLabel(NSMakeRect(12, 106, 74, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    xfLbl.stringValue = @"Crossfade:";
    [ac addSubview:xfLbl];

    self.crossfadeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(88, 105, 130, 20)];
    self.crossfadeSlider.minValue = 0.0;
    self.crossfadeSlider.maxValue = 12.0;
    self.crossfadeSlider.continuous = YES;
    self.crossfadeSlider.target = self;
    self.crossfadeSlider.action = @selector(crossfadeChanged:);
    [ac addSubview:self.crossfadeSlider];

    self.crossfadeLabel = MakeLabel(NSMakeRect(224, 106, 56, 18), 11, NO, NSColor.labelColor, NSTextAlignmentLeft);
    [ac addSubview:self.crossfadeLabel];

    self.perDeviceCheck = [NSButton checkboxWithTitle:@"Remember per output device" target:self action:@selector(perDeviceToggled:)];
    self.perDeviceCheck.frame = NSMakeRect(292, 104, 210, 22);
    [ac addSubview:self.perDeviceCheck];

    self.outputDeviceLabel = MakeLabel(NSMakeRect(506, 106, 220, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentRight);
    self.outputDeviceLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [ac addSubview:self.outputDeviceLabel];

    // --- Per-Song Checkbox History Box ---
    CGFloat histY = self.collapsed ? kHeaderBottomY : (kHeaderBottomY + kEffectsHeight + 6.0);
    NSBox *hb = [[NSBox alloc] initWithFrame:NSMakeRect(16, histY, kWindowWidth - 32, kHistoryHeight)];
    hb.title = @"Per-Song Effects History (Checkbox Log)";
    FlippedView *hc = [[FlippedView alloc] initWithFrame:hb.contentView.bounds];
    hb.contentView = hc;
    self.historyBox = hb;
    [root addSubview:hb];

    NSTextField *histHint = MakeLabel(NSMakeRect(12, 8, 428, 18), 11, NO, NSColor.secondaryLabelColor, NSTextAlignmentLeft);
    histHint.stringValue = @"Tick or untick changes tried on this song (unticking disables, never deletes)";
    [hc addSubview:histHint];

    self.alwaysPlayCheck = [NSButton checkboxWithTitle:@"Always play this song with these settings"
                                                target:self action:@selector(toggleAlwaysPlay:)];
    self.alwaysPlayCheck.frame = NSMakeRect(444, 6, 286, 22);
    [hc addSubview:self.alwaysPlayCheck];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(12, 32, 716, 144)];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;

    NSTableView *tv = [[NSTableView alloc] initWithFrame:scroll.bounds];
    tv.dataSource = self;
    tv.delegate = self;
    tv.usesAlternatingRowBackgroundColors = YES;
    tv.rowHeight = 22;
    tv.allowsEmptySelection = YES;
    self.changesTable = tv;

    NSArray<NSArray *> *cols = @[
        @[@"enabled",  @"",         @36],
        @[@"pos",      @"#",        @32],
        @[@"kind",     @"Effect",   @108],
        @[@"label",    @"Settings", @344],
        @[@"time",     @"Tried",    @136],
    ];
    for (NSArray *c in cols) {
        NSTableColumn *tcCol = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        tcCol.title = c[1];
        tcCol.width = [c[2] doubleValue];
        tcCol.editable = NO;
        [tv addTableColumn:tcCol];
    }
    tv.allowsColumnReordering = NO;
    tv.tableColumns.firstObject.minWidth = 32;
    scroll.hasHorizontalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.documentView = tv;
    self.allChanges = [NSButton checkboxWithTitle:@"" target:self action:@selector(toggleAllChanges:)];
    self.allChanges.allowsMixedState = YES;
    self.allChanges.toolTip = @"Enable or disable every change for this song";
    self.allChanges.accessibilityLabel = self.allChanges.toolTip;
    self.allChanges.frame = NSMakeRect(7, 0, 22, 22);
    [tv.headerView addSubview:self.allChanges];
    [hc addSubview:scroll];

    // Bottom bar of Per-Song History
    NSTextField *verLbl = MakeLabel(NSMakeRect(12, 188, 56, 18), 12, YES, NSColor.labelColor, NSTextAlignmentLeft);
    verLbl.stringValue = @"Version:";
    [hc addSubview:verLbl];

    self.versionPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(70, 183, 192, 26) pullsDown:NO];
    self.versionPopup.target = self;
    self.versionPopup.action = @selector(versionPicked:);
    [hc addSubview:self.versionPopup];

    self.saveVersionButton = [NSButton buttonWithTitle:@"Save Version…" target:self action:@selector(saveVersion:)];
    self.saveVersionButton.frame = NSMakeRect(270, 183, 118, 26);
    [hc addSubview:self.saveVersionButton];

    self.snapshotButton = [NSButton buttonWithTitle:@"Snapshot" target:self action:@selector(recordSnapshot:)];
    self.snapshotButton.frame = NSMakeRect(396, 183, 88, 26);
    [hc addSubview:self.snapshotButton];

    __weak EffectsWindowController *weakSelf = self;
    root.arrange = ^CGFloat(NSSize viewport) {
        EffectsWindowController *c = weakSelf;
        CGFloat w = MIN(kWindowWidth,viewport.width);
        CGFloat x = floor((viewport.width-w)/2);
        BOOL narrow = w < kWindowWidth;
        c.collapseButton.frame = NSMakeRect(x+10,10,148,28);
        c.songLabel.frame = NSMakeRect(x+166,14,w-278-(narrow ? 0 : 125),20);
        c.scopeBadge.hidden = narrow;
        c.scopeBadge.frame = NSMakeRect(x+w-228,16,118,18);
        c.resetFlatButton.frame = NSMakeRect(x+w-104,11,88,26);
        CGFloat controlsHeight = narrow ? 740 : kEffectsHeight;
        ec.frame = NSMakeRect(x,kHeaderBottomY,w,controlsHeight);
        c.presetPopup.frame = NSMakeRect(68,3,MIN(198,w-275),26);
        c.savePresetButton.frame = NSMakeRect(MIN(274,w-201),3,114,26);
        c.deletePresetButton.frame = NSMakeRect(MIN(394,w-85),3,72,26);
        c.eqEnabledCheck.frame = narrow ? NSMakeRect(16,35,200,22) : NSMakeRect(486,6,200,22);
        eqBox.frame = NSMakeRect(10,narrow ? 64 : 36,w-20,168);
        CGFloat col = (w-46)/kEQBandCount;
        for (NSInteger i=0;i<kEQBandCount;i++) {
            CGFloat left = 8+i*col;
            c.bandValueLabels[i].frame = NSMakeRect(left,4,col,16);
            c.bandSliders[i].frame = NSMakeRect(left+col/2-12,22,24,96);
            frequencies[i].frame = NSMakeRect(left,122,col,16);
        }
        toneBox.frame = NSMakeRect(10,narrow ? 240 : 212,w-20,narrow ? 164 : 138);
        CGFloat shift = narrow ? 25 : 0;
        bassHint.hidden = spdHint.hidden = pitchHint.hidden = narrow;
        c.normalizeStatusLabel.frame = narrow ? NSMakeRect(14,60,w-64,18) : NSMakeRect(352,38,376,18);
        CGFloat sw = MIN(200,w-300);
        NSArray *rows = @[@[bassLbl,c.bassSlider,c.bassValueLabel,bassReset,@9],
                          @[spdLbl,c.speedSlider,c.speedValueLabel,spdReset,@(66+shift)],
                          @[pitchLbl,c.pitchSlider,c.pitchValueLabel,pitchReset,@(94+shift)]];
        for (NSArray *r in rows) {
            CGFloat y = [r[4] doubleValue];
            [r[0] setFrame:NSMakeRect(12,y,118,18)];
            [r[1] setFrame:NSMakeRect(132,y-1,sw,20)];
            [r[2] setFrame:NSMakeRect(140+sw,y,68,18)];
            [r[3] setFrame:NSMakeRect(212+sw,y-4,46,24)];
        }
        advBox.frame = NSMakeRect(10,narrow ? 412 : 356,w-20,narrow ? 316 : 160);
        // Stack the two columns when the panel is docked at a side.
        [revLbl setFrameOrigin:narrow ? NSMakePoint(12,42) : NSMakePoint(346,10)];
        [c.reverbPresetPopup setFrameOrigin:narrow ? NSMakePoint(76,38) : NSMakePoint(402,6)];
        [c.reverbMixSlider setFrameOrigin:narrow ? NSMakePoint(216,41) : NSMakePoint(542,9)];
        [c.reverbMixLabel setFrameOrigin:narrow ? NSMakePoint(352,42) : NSMakePoint(678,10)];
        [hpLbl setFrameOrigin:NSMakePoint(12,narrow ? 74 : 42)];
        [c.highPassSlider setFrameOrigin:NSMakePoint(88,narrow ? 73 : 41)];
        [c.highPassLabel setFrameOrigin:NSMakePoint(274,narrow ? 74 : 42)];
        [lpLbl setFrameOrigin:narrow ? NSMakePoint(12,106) : NSMakePoint(360,42)];
        [c.lowPassSlider setFrameOrigin:narrow ? NSMakePoint(88,105) : NSMakePoint(434,41)];
        [c.lowPassLabel setFrameOrigin:narrow ? NSMakePoint(290,106) : NSMakePoint(634,42)];
        [c.compressorCheck setFrameOrigin:NSMakePoint(12,narrow ? 136 : 72)];
        [ctLbl setFrameOrigin:NSMakePoint(124,narrow ? 138 : 74)];
        [c.compThreshSlider setFrameOrigin:NSMakePoint(194,narrow ? 137 : 73)];
        [c.compThreshLabel setFrameOrigin:NSMakePoint(350,narrow ? 138 : 74)];
        [c.limiterCheck setFrameOrigin:narrow ? NSMakePoint(12,168) : NSMakePoint(434,72)];
        [xfLbl setFrameOrigin:NSMakePoint(12,narrow ? 202 : 106)];
        [c.crossfadeSlider setFrameOrigin:NSMakePoint(88,narrow ? 201 : 105)];
        [c.crossfadeLabel setFrameOrigin:NSMakePoint(224,narrow ? 202 : 106)];
        [c.perDeviceCheck setFrameOrigin:narrow ? NSMakePoint(12,232) : NSMakePoint(292,104)];
        c.outputDeviceLabel.frame = narrow ? NSMakeRect(12,262,w-60,18) : NSMakeRect(506,106,220,18);
        CGFloat y = kHeaderBottomY + (c.collapsed ? 0 : controlsHeight + 6);
        CGFloat height = MAX(narrow ? 298 : kHistoryHeight,viewport.height-y-12);
        hb.frame = NSMakeRect(x+10,y,w-20,height);
        histHint.hidden = narrow;
        [c.alwaysPlayCheck setFrameOrigin:NSMakePoint(narrow ? 12 : 444,6)];
        scroll.frame = NSMakeRect(12,32,w-58,height-(narrow ? 138 : 102));
        CGFloat bottom = NSMaxY(scroll.frame)+8;
        [verLbl setFrameOrigin:NSMakePoint(12,bottom+4)];
        [c.versionPopup setFrameOrigin:NSMakePoint(70,bottom)];
        [c.saveVersionButton setFrameOrigin:NSMakePoint(270,bottom)];
        [c.snapshotButton setFrameOrigin:narrow ? NSMakePoint(12,bottom+34) : NSMakePoint(396,bottom)];
        return y+height+12;
    };
    [self applyCollapsedLayout];
}

// ---------------------------------------------------------------- Collapse / Expand

- (void)toggleCollapse:(id)sender {
    [self setEffectsCollapsed:!self.collapsed];
}

- (void)setEffectsCollapsed:(BOOL)collapsed {
    self.collapsed = collapsed;
    self.sound.effectsPanelCollapsed = collapsed;
    if (self.panel) [self applyCollapsedLayout];
}

- (void)applyCollapsedLayout {
    self.collapseButton.title = self.collapsed ? @"▸ Audio Effects" : @"▾ Audio Effects";
    self.effectsContainer.hidden = self.collapsed;

    [self.panel relayout];
}

// ---------------------------------------------------------------- Refresh UI

- (void)refresh {
    if (!self.panel || self.refreshing) return;
    self.refreshing = YES;

    NSURL *cur = self.player.currentSong;
    AudioEffectSettings *eff = self.player.activeEffects ?: [AudioEffectSettings flatSettings];

    self.songLabel.stringValue = cur
        ? [NSString stringWithFormat:@"Song: %@", cur.lastPathComponent.stringByDeletingPathExtension]
        : @"No song loaded";
    self.scopeBadge.stringValue = (cur && self.player.currentSongHasCustomEffects) ? @"Per-song settings" : @"Global settings";

    // Presets popup
    self.cachedPresets = [self.sound allPresets];
    [self.presetPopup removeAllItems];
    BOOL addedSep = NO;
    EQPreset *selectedPreset = nil;
    for (EQPreset *p in self.cachedPresets) {
        if (!p.builtin && !addedSep) {
            [self.presetPopup.menu addItem:[NSMenuItem separatorItem]];
            addedSep = YES;
        }
        [self.presetPopup addItemWithTitle:p.name];
        if ([p.name isEqualToString:eff.presetName]) selectedPreset = p;
    }
    if (selectedPreset) {
        [self.presetPopup selectItemWithTitle:selectedPreset.name];
    } else {
        [self.presetPopup.menu addItem:[NSMenuItem separatorItem]];
        [self.presetPopup addItemWithTitle:@"Custom"];
        [self.presetPopup selectItemWithTitle:@"Custom"];
    }
    self.deletePresetButton.enabled = (selectedPreset != nil && !selectedPreset.builtin);

    // EQ enabled & 10 bands
    self.eqEnabledCheck.state = eff.eqEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    for (NSUInteger i = 0; i < kEQBandCount && i < self.bandSliders.count; i++) {
        float g = (i < eff.eqBands.count) ? eff.eqBands[i].floatValue : 0.0f;
        self.bandSliders[i].doubleValue = g;
        self.bandSliders[i].enabled = eff.eqEnabled;
        self.bandValueLabels[i].stringValue = [NSString stringWithFormat:@"%+.1f", g];
    }

    // Bass, Normalize, Speed, Pitch
    self.bassSlider.doubleValue = eff.bassBoost;
    self.bassValueLabel.stringValue = [NSString stringWithFormat:@"+%.1f dB", eff.bassBoost];

    self.normalizeCheck.state = eff.normalizeEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (!eff.normalizeEnabled) {
        self.normalizeStatusLabel.stringValue = @"Off — original file dynamics unchanged";
    } else if (self.player.currentSongLoudnessDB) {
        self.normalizeStatusLabel.stringValue = [NSString stringWithFormat:@"Measured: %.1f dBFS  ·  Applied gain: %+.1f dB",
                                                 self.player.currentSongLoudnessDB.floatValue,
                                                 self.player.currentNormalizationGainDB];
    } else if (cur) {
        self.normalizeStatusLabel.stringValue = @"Measuring loudness…";
    } else {
        self.normalizeStatusLabel.stringValue = @"On — will measure when a song loads";
    }

    self.speedSlider.doubleValue = eff.playbackRate;
    self.speedValueLabel.stringValue = [NSString stringWithFormat:@"%.2f×", eff.playbackRate];

    float semitones = eff.pitchCents / 100.0f;
    self.pitchSlider.doubleValue = semitones;
    self.pitchValueLabel.stringValue = [NSString stringWithFormat:@"%+.1f st", semitones];

    self.balanceSlider.floatValue = eff.balance;
    self.balanceValueLabel.stringValue = fabsf(eff.balance) < 0.02f ? @"Center" :
        [NSString stringWithFormat:@"%@%.0f%%", eff.balance < 0 ? @"L " : @"R ", fabsf(eff.balance) * 100.0f];
    self.monoCheck.state = eff.monoMode ? NSControlStateValueOn : NSControlStateValueOff;
    if (eff.reverbPreset >= 0 && eff.reverbPreset < self.reverbPresetPopup.numberOfItems) {
        [self.reverbPresetPopup selectItemAtIndex:eff.reverbPreset];
    }
    self.reverbMixSlider.floatValue = eff.reverbMix;
    self.reverbMixLabel.stringValue = eff.reverbMix < 0.5f ? @"Off" : [NSString stringWithFormat:@"%.0f%%", eff.reverbMix];
    self.highPassSlider.floatValue = eff.highPassFreq;
    self.highPassLabel.stringValue = eff.highPassFreq < 20.0f ? @"Off" : [NSString stringWithFormat:@"%.0f Hz", eff.highPassFreq];
    self.lowPassSlider.floatValue = (eff.lowPassFreq < 1000.0f) ? 20000.0f : eff.lowPassFreq;
    self.lowPassLabel.stringValue = (eff.lowPassFreq < 1000.0f || eff.lowPassFreq >= 19950.0f) ? @"Off" : [NSString stringWithFormat:@"%.1f kHz", eff.lowPassFreq / 1000.0f];
    self.compressorCheck.state = eff.compressorEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.compThreshSlider.floatValue = eff.compressorThresholdDB;
    self.compThreshLabel.stringValue = [NSString stringWithFormat:@"%.0f dB", eff.compressorThresholdDB];
    self.limiterCheck.state = eff.limiterEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.crossfadeSlider.floatValue = eff.crossfadeSeconds;
    self.crossfadeLabel.stringValue = eff.crossfadeSeconds < 0.5f ? @"Off" : [NSString stringWithFormat:@"%.1f s", eff.crossfadeSeconds];
    self.perDeviceCheck.state = self.sound.rememberPerOutputDevice ? NSControlStateValueOn : NSControlStateValueOff;
    NSString *devName = nil;
    [AudioEngine currentOutputDeviceUID:nil name:&devName];
    self.outputDeviceLabel.stringValue = devName.length ? [NSString stringWithFormat:@"Output: %@", devName] : @"";

    // Per-song checkbox history & versions
    self.cachedChanges = cur ? [self.sound changesForURL:cur] : @[];
    self.cachedVersions = cur ? [self.sound versionsForURL:cur] : @[];
    NSNumber *defVer = cur ? [self.sound defaultVersionIDForURL:cur] : nil;

    self.alwaysPlayCheck.enabled = (cur != nil);
    self.alwaysPlayCheck.state = (defVer != nil) ? NSControlStateValueOn : NSControlStateValueOff;
    self.saveVersionButton.enabled = (cur != nil);
    self.snapshotButton.enabled = (cur != nil);
    [self.panel setSongActionsEnabled:cur != nil];

    [self.versionPopup removeAllItems];
    if (self.cachedVersions.count == 0) {
        [self.versionPopup addItemWithTitle:@"No saved versions"];
        self.versionPopup.enabled = NO;
    } else {
        self.versionPopup.enabled = YES;
        [self.versionPopup addItemWithTitle:@"Apply saved version…"];
        for (SongVersion *v in self.cachedVersions) {
            NSString *title = v.isDefault ? [NSString stringWithFormat:@"★ %@", v.name] : v.name;
            [self.versionPopup addItemWithTitle:title];
        }
    }

    NSUInteger enabled = 0;
    for (SongChange *change in self.cachedChanges) if (change.enabled) enabled++;
    self.allChanges.enabled = self.cachedChanges.count > 0;
    self.allChanges.state = !enabled ? NSControlStateValueOff :
        enabled == self.cachedChanges.count ? NSControlStateValueOn : NSControlStateValueMixed;
    [self.changesTable reloadData];
    self.refreshing = NO;
}

// ---------------------------------------------------------------- Control Actions

- (BOOL)isDraggingEvent {
    NSEvent *ev = NSApp.currentEvent;
    return ev != nil && ev.type == NSEventTypeLeftMouseDragged;
}

- (AudioEffectSettings *)settingsFromControls {
    AudioEffectSettings *s = [self.player.activeEffects copy] ?: [AudioEffectSettings flatSettings];
    s.eqEnabled = (self.eqEnabledCheck.state == NSControlStateValueOn);
    NSMutableArray<NSNumber *> *bands = [NSMutableArray arrayWithCapacity:kEQBandCount];
    for (NSSlider *sl in self.bandSliders) [bands addObject:@(roundf((float)sl.doubleValue * 2.0f) / 2.0f)];
    s.eqBands = bands;
    s.bassBoost = roundf((float)self.bassSlider.doubleValue * 2.0f) / 2.0f;
    s.normalizeEnabled = (self.normalizeCheck.state == NSControlStateValueOn);
    s.playbackRate = roundf((float)self.speedSlider.doubleValue * 20.0f) / 20.0f;
    s.pitchCents = roundf((float)self.pitchSlider.doubleValue * 2.0f) / 2.0f * 100.0f;
    return s;
}

- (void)presetPicked:(id)sender {
    NSString *title = self.presetPopup.titleOfSelectedItem;
    EQPreset *p = [self.sound presetNamed:title];
    if (!p) return;
    AudioEffectSettings *s = [self settingsFromControls];
    s.eqEnabled = YES;
    s.eqBands = p.bands;
    s.bassBoost = p.bassBoost;
    s.presetName = p.name;
    [self.player commitEffects:s
              recordChangeKind:@"preset"
                        params:@{@"name": p.name, @"bands": p.bands, @"bassBoost": @(p.bassBoost)}
                         label:[NSString stringWithFormat:@"Preset: %@", p.name]];
    [self refresh];
}

- (void)savePreset:(id)sender {
    NSAlert *a = [NSAlert new];
    NSURL *song = self.player.currentSong;
    AudioEffectSettings *s = [self settingsFromControls];
    a.messageText = @"Save Custom EQ Preset";
    a.informativeText = @"Enter a name for the current 10-band EQ and bass boost settings:";
    [a addButtonWithTitle:@"Save"];
    [a addButtonWithTitle:@"Cancel"];
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    input.placeholderString = @"e.g. Late Night Bass";
    a.accessoryView = input;
    [a.window setInitialFirstResponder:input];
    if ([a runModal] != NSAlertFirstButtonReturn) return;

    NSError *err = nil;
    if (![self.sound saveCustomPresetNamed:input.stringValue bands:s.eqBands bassBoost:s.bassBoost error:&err]) {
        NSAlert *e = [NSAlert new];
        e.messageText = @"Could not save preset.";
        e.informativeText = err.localizedDescription ?: @"";
        [e runModal];
        return;
    }
    if (song && ![self.player.currentSong.path isEqual:song.path]) {
        [self refresh];
        return;
    }
    s.presetName = [input.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [self.player commitEffects:s
              recordChangeKind:@"preset"
                        params:@{@"name": s.presetName, @"bands": s.eqBands, @"bassBoost": @(s.bassBoost)}
                         label:[NSString stringWithFormat:@"Preset: %@", s.presetName]];
    [self refresh];
}

- (void)deletePreset:(id)sender {
    EQPreset *p = [self.sound presetNamed:self.presetPopup.titleOfSelectedItem];
    if (!p || p.builtin) return;
    [self.sound deleteCustomPreset:p];
    [self refresh];
}

- (void)toggleEQEnabled:(id)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    [self.player commitEffects:s
              recordChangeKind:@"eq"
                        params:@{@"eqEnabled": @(s.eqEnabled), @"bands": s.eqBands, @"presetName": s.presetName ?: @"Custom"}
                         label:s.eqEnabled ? @"Equaliser: On" : @"Equaliser: Off"];
    [self refresh];
}

- (void)bandSliderChanged:(NSSlider *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    s.presetName = @"Custom";
    NSInteger idx = sender.tag;
    if (idx >= 0 && idx < (NSInteger)self.bandValueLabels.count) {
        self.bandValueLabels[idx].stringValue = [NSString stringWithFormat:@"%+.1f", s.eqBands[idx].floatValue];
    }
    if ([self isDraggingEvent]) {
        [self.player applyLiveEffects:s];
    } else {
        NSString *hz = (idx >= 0 && idx < (NSInteger)kEQBandCount) ? EQBandLabels()[idx] : @"EQ";
        [self.player commitEffects:s
                  recordChangeKind:@"eq"
                            params:@{@"eqEnabled": @(s.eqEnabled), @"bands": s.eqBands, @"presetName": @"Custom"}
                             label:[NSString stringWithFormat:@"EQ %@ Hz: %+.1f dB", hz, s.eqBands[idx].floatValue]];
        [self refresh];
    }
}

- (void)bassSliderChanged:(NSSlider *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    self.bassValueLabel.stringValue = [NSString stringWithFormat:@"+%.1f dB", s.bassBoost];
    if ([self isDraggingEvent]) {
        [self.player applyLiveEffects:s];
    } else {
        [self.player commitEffects:s
                  recordChangeKind:@"bass_boost"
                            params:@{@"bassBoost": @(s.bassBoost)}
                             label:[NSString stringWithFormat:@"Bass Boost: +%.1f dB", s.bassBoost]];
        [self refresh];
    }
}

- (void)resetBass:(id)sender {
    self.bassSlider.doubleValue = 0.0;
    AudioEffectSettings *s = [self settingsFromControls];
    s.bassBoost = 0.0f;
    [self.player commitEffects:s
              recordChangeKind:@"bass_boost"
                        params:@{@"bassBoost": @0.0}
                         label:@"Bass Boost: +0.0 dB"];
    [self refresh];
}

- (void)toggleNormalize:(id)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    [self.player commitEffects:s
              recordChangeKind:@"normalize"
                        params:@{@"normalizeEnabled": @(s.normalizeEnabled)}
                         label:s.normalizeEnabled ? @"Loudness normalisation: On" : @"Loudness normalisation: Off"];
    [self refresh];
}

- (void)speedSliderChanged:(NSSlider *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    self.speedValueLabel.stringValue = [NSString stringWithFormat:@"%.2f×", s.playbackRate];
    if ([self isDraggingEvent]) {
        [self.player applyLiveEffects:s];
    } else {
        [self.player commitEffects:s
                  recordChangeKind:@"speed"
                            params:@{@"playbackRate": @(s.playbackRate)}
                             label:[NSString stringWithFormat:@"Speed: %.2f× (pitch preserved)", s.playbackRate]];
        [self refresh];
    }
}

- (void)resetSpeed:(id)sender {
    self.speedSlider.doubleValue = 1.0;
    AudioEffectSettings *s = [self settingsFromControls];
    s.playbackRate = 1.0f;
    [self.player commitEffects:s
              recordChangeKind:@"speed"
                        params:@{@"playbackRate": @1.0}
                         label:@"Speed: 1.00×"];
    [self refresh];
}

- (void)pitchSliderChanged:(NSSlider *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    self.pitchValueLabel.stringValue = [NSString stringWithFormat:@"%+.1f st", s.pitchCents / 100.0f];
    if ([self isDraggingEvent]) {
        [self.player applyLiveEffects:s];
    } else {
        [self.player commitEffects:s
                  recordChangeKind:@"pitch"
                            params:@{@"pitchCents": @(s.pitchCents)}
                             label:[NSString stringWithFormat:@"Pitch: %+.1f semitones", s.pitchCents / 100.0f]];
        [self refresh];
    }
}

- (void)resetPitch:(id)sender {
    self.pitchSlider.doubleValue = 0.0;
    AudioEffectSettings *s = [self settingsFromControls];
    s.pitchCents = 0.0f;
    [self.player commitEffects:s
              recordChangeKind:@"pitch"
                        params:@{@"pitchCents": @0.0}
                         label:@"Pitch: +0.0 semitones"];
    [self refresh];
}

- (void)resetFlat:(id)sender {
    AudioEffectSettings *flat = [AudioEffectSettings flatSettings];
    [self.player commitEffects:flat
              recordChangeKind:@"snapshot"
                        params:[flat toDictionary]
                         label:@"Reset to Flat"];
    [self refresh];
}

// ---------------------------------------------------------------- Per-Song History Actions

- (void)toggleAlwaysPlay:(id)sender {
    NSURL *cur = self.player.currentSong;
    if (!cur) return;
    BOOL on = (self.alwaysPlayCheck.state == NSControlStateValueOn);
    [self.sound setAlwaysPlay:on forURL:cur currentSettings:self.player.activeEffects];
    [self refresh];
}

- (void)versionPicked:(id)sender {
    NSInteger idx = self.versionPopup.indexOfSelectedItem - 1; // item 0 is placeholder
    if (idx < 0 || idx >= (NSInteger)self.cachedVersions.count) return;
    NSURL *cur = self.player.currentSong;
    if (!cur) return;
    SongVersion *v = self.cachedVersions[idx];
    [self.sound applyVersion:v forURL:cur];
    [self.player reloadEffectsForCurrentSong:NO];
    [self refresh];
}

- (void)saveVersion:(id)sender {
    NSURL *cur = self.player.currentSong;
    if (!cur) return;
    NSAlert *a = [NSAlert new];
    AudioEffectSettings *snapshot = [self.player.activeEffects copy];
    a.messageText = [NSString stringWithFormat:@"Save Version for “%@”",cur.lastPathComponent];
    a.informativeText = @"Saves the currently ticked effects so you can recall them or always play this song with them:";
    [a addButtonWithTitle:@"Save"];
    [a addButtonWithTitle:@"Cancel"];
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    input.placeholderString = @"e.g. Car Mix, Workout Fast";
    a.accessoryView = input;
    [a.window setInitialFirstResponder:input];
    if ([a runModal] != NSAlertFirstButtonReturn) return;

    NSError *err = nil;
    if (![self.sound saveVersionNamed:input.stringValue forURL:cur fallbackSettings:snapshot error:&err]) {
        NSAlert *e = [NSAlert new];
        e.messageText = @"Could not save version.";
        e.informativeText = err.localizedDescription ?: @"";
        [e runModal];
        return;
    }
    [self refresh];
}

- (void)recordSnapshot:(id)sender {
    NSURL *cur = self.player.currentSong;
    if (!cur) return;
    AudioEffectSettings *s = self.player.activeEffects ?: [AudioEffectSettings flatSettings];
    [self.sound addChangeForURL:cur kind:@"snapshot" params:[s toDictionary] label:[s shortSummary]];
    [self.player reloadEffectsForCurrentSong:NO];
    [self refresh];
}

- (void)saveSong:(id)sender {
    if (self.onWriteSong && self.player.currentSong) self.onWriteSong(self.player.currentSong, YES);
}

- (void)exportEdited:(id)sender {
    if (self.onWriteSong && self.player.currentSong) self.onWriteSong(self.player.currentSong, NO);
}

- (void)toggleAllChanges:(NSButton *)sender {
    if (!self.cachedChanges.count) return;
    BOOL enable = NO;
    for (SongChange *change in self.cachedChanges) if (!change.enabled) { enable = YES; break; }
    if ([self.sound setAllChangesForTrackID:self.cachedChanges.firstObject.trackID enabled:enable])
        [self.player reloadEffectsForCurrentSong:NO];
    [self refresh];
}

- (void)changeCheckboxToggled:(NSButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.cachedChanges.count) return;
    SongChange *c = self.cachedChanges[row];
    BOOL on = (sender.state == NSControlStateValueOn);
    [self.sound setChangeID:c.changeID enabled:on];
    [self.player reloadEffectsForCurrentSong:NO];
    [self refresh];
}

// ---------------------------------------------------------------- NSTableViewDataSource / Delegate

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv {
    return (NSInteger)self.cachedChanges.count;
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)self.cachedChanges.count) return nil;
    SongChange *c = self.cachedChanges[row];
    NSString *cid = col.identifier;

    if ([cid isEqualToString:@"enabled"]) {
        NSButton *cb = [NSButton checkboxWithTitle:@"" target:self action:@selector(changeCheckboxToggled:)];
        cb.state = c.enabled ? NSControlStateValueOn : NSControlStateValueOff;
        cb.tag = row;
        return cb;
    }

    NSTextField *cell = MakeLabel(NSMakeRect(0, 0, col.width, 20), 12, NO,
                                  c.enabled ? NSColor.labelColor : NSColor.secondaryLabelColor,
                                  [cid isEqualToString:@"pos"] ? NSTextAlignmentCenter : NSTextAlignmentLeft);
    cell.lineBreakMode = NSLineBreakByTruncatingTail;
    if ([cid isEqualToString:@"pos"])        cell.stringValue = [NSString stringWithFormat:@"%ld", (long)c.position];
    else if ([cid isEqualToString:@"kind"])  cell.stringValue = c.kindDisplayName;
    else if ([cid isEqualToString:@"label"]) cell.stringValue = c.label ?: @"";
    else if ([cid isEqualToString:@"time"])  cell.stringValue = c.formattedTime;
    return cell;
}


// ---------------------------------------------------------------- Section 1 Sound Extras Actions

- (void)balanceChanged:(NSSlider *)sender {
    float v = fabsf(sender.floatValue) < 0.04f ? 0.0f : sender.floatValue;
    AudioEffectSettings *s = [self settingsFromControls];
    s.balance = v;
    self.balanceValueLabel.stringValue = fabsf(v) < 0.02f ? @"Center" :
        [NSString stringWithFormat:@"%@%.0f%%", v < 0 ? @"L " : @"R ", fabsf(v) * 100.0f];
    [self.player applyLiveEffects:s];
    if (![self isDraggingEvent]) {
        [self.player commitEffects:s recordChangeKind:@"balance"
                            params:@{@"balance": @(v)}
                             label:[NSString stringWithFormat:@"Balance %@", self.balanceValueLabel.stringValue]];
        [self refresh];
    }
}

- (void)monoToggled:(NSButton *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    s.monoMode = (sender.state == NSControlStateValueOn);
    [self.player commitEffects:s recordChangeKind:@"mono"
                        params:@{@"monoMode": @(s.monoMode)}
                         label:s.monoMode ? @"Mono Mode On" : @"Stereo Mode"];
    [self refresh];
}

- (void)reverbChanged:(id)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    s.reverbPreset = self.reverbPresetPopup.indexOfSelectedItem;
    s.reverbMix = self.reverbMixSlider.floatValue;
    self.reverbMixLabel.stringValue = s.reverbMix < 0.5f ? @"Off" : [NSString stringWithFormat:@"%.0f%%", s.reverbMix];
    [self.player applyLiveEffects:s];
    if (sender == self.reverbPresetPopup || ![self isDraggingEvent]) {
        NSString *pName = self.reverbPresetPopup.titleOfSelectedItem ?: @"Reverb";
        [self.player commitEffects:s recordChangeKind:@"reverb"
                            params:@{@"reverbMix": @(s.reverbMix), @"reverbPreset": @(s.reverbPreset)}
                             label:[NSString stringWithFormat:@"Reverb %@ (%.0f%%)", pName, s.reverbMix]];
        [self refresh];
    }
}

- (void)filtersChanged:(NSSlider *)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    float hp = self.highPassSlider.floatValue < 25.0f ? 0.0f : self.highPassSlider.floatValue;
    float lp = self.lowPassSlider.floatValue >= 19800.0f ? 0.0f : self.lowPassSlider.floatValue;
    s.highPassFreq = hp;
    s.lowPassFreq = lp;
    self.highPassLabel.stringValue = hp < 20.0f ? @"Off" : [NSString stringWithFormat:@"%.0f Hz", hp];
    self.lowPassLabel.stringValue = lp < 1000.0f ? @"Off" : [NSString stringWithFormat:@"%.1f kHz", lp / 1000.0f];
    [self.player applyLiveEffects:s];
    if (![self isDraggingEvent]) {
        [self.player commitEffects:s recordChangeKind:@"filters"
                            params:@{@"highPassFreq": @(hp), @"lowPassFreq": @(lp)}
                             label:[NSString stringWithFormat:@"Filters HP:%@ LP:%@", self.highPassLabel.stringValue, self.lowPassLabel.stringValue]];
        [self refresh];
    }
}

- (void)dynamicsChanged:(id)sender {
    AudioEffectSettings *s = [self settingsFromControls];
    s.compressorEnabled = (self.compressorCheck.state == NSControlStateValueOn);
    s.compressorThresholdDB = self.compThreshSlider.floatValue;
    s.limiterEnabled = (self.limiterCheck.state == NSControlStateValueOn);
    self.compThreshLabel.stringValue = [NSString stringWithFormat:@"%.0f dB", s.compressorThresholdDB];
    [self.player applyLiveEffects:s];
    if (sender != self.compThreshSlider || ![self isDraggingEvent]) {
        [self.player commitEffects:s recordChangeKind:@"dynamics"
                            params:@{@"compressorEnabled": @(s.compressorEnabled),
                                     @"compressorThresholdDB": @(s.compressorThresholdDB),
                                     @"limiterEnabled": @(s.limiterEnabled)}
                             label:[NSString stringWithFormat:@"Comp:%@ (%.0fdB) Lim:%@",
                                    s.compressorEnabled ? @"On" : @"Off", s.compressorThresholdDB,
                                    s.limiterEnabled ? @"On" : @"Off"]];
        [self refresh];
    }
}

- (void)crossfadeChanged:(NSSlider *)sender {
    float v = sender.floatValue < 0.5f ? 0.0f : roundf(sender.floatValue * 2.0f) / 2.0f;
    AudioEffectSettings *s = [self settingsFromControls];
    s.crossfadeSeconds = v;
    self.crossfadeLabel.stringValue = v < 0.5f ? @"Off" : [NSString stringWithFormat:@"%.1f s", v];
    [self.player applyLiveEffects:s];
    if (![self isDraggingEvent]) {
        [self.player commitEffects:s recordChangeKind:@"crossfade"
                            params:@{@"crossfadeSeconds": @(v)}
                             label:v < 0.5f ? @"Crossfade Off" : [NSString stringWithFormat:@"Crossfade %.1f s", v]];
        [self refresh];
    }
}

- (void)perDeviceToggled:(NSButton *)sender {
    self.sound.rememberPerOutputDevice = (sender.state == NSControlStateValueOn);
    [self refresh];
}

@end
