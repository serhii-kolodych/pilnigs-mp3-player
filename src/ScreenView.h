// The live screen: builds the controls of a layout and keeps them up to date.
#import "Controls.h"
#import "ScreenLayout.h"

@interface ScreenView : FlippedView
- (instancetype)initWithScreen:(ScreenLayout *)screen target:(id)target;
- (void)refresh:(PlayerState *)state;
@end
