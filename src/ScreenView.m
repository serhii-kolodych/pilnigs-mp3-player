#import "ScreenView.h"

@interface ScreenView ()
@property (copy) NSArray<ControlSpec *> *specs;
@property (copy) NSArray<NSView *> *controls; // same order as specs
@end

@implementation ScreenView

- (instancetype)initWithScreen:(ScreenLayout *)screen target:(id)target {
    NSSize page = screen.pageSize;
    self = [super initWithFrame:NSMakeRect(0, 0, page.width, page.height)];
    if (!self) return nil;
    NSMutableArray *specs = [NSMutableArray array], *controls = [NSMutableArray array];
    for (ScreenItem *i in screen.items) {
        NSView *v = [ControlCatalog viewFor:i.spec frame:i.frame textSize:i.textSize target:target];
        [self addSubview:v];
        [specs addObject:i.spec];
        [controls addObject:v];
    }
    self.specs = specs;
    self.controls = controls;

    if (controls.count == 0) {
        NSTextField *hint = MakeLabel(NSMakeRect(10, page.height / 2 - 30, page.width - 20, 60), 16, NO, NSColor.secondaryLabelColor, NSTextAlignmentCenter);
        hint.cell.wraps = YES;
        hint.stringValue = @"This screen is empty.\nChoose Screen > Edit Screen in the menu to add buttons.";
        [self addSubview:hint];
    }
    return self;
}

- (void)refresh:(PlayerState *)state {
    for (NSUInteger i = 0; i < self.controls.count; i++) {
        [ControlCatalog update:self.controls[i] spec:self.specs[i] state:state];
    }
}

@end
