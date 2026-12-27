// Saves and loads the screen design.
#import <Foundation/Foundation.h>
#import "Database.h"
#import "ScreenLayout.h"

@interface ScreenStore : NSObject
- (instancetype)initWithDatabase:(Database *)db;
- (ScreenLayout *)load;                        // the original screen if nothing was saved
- (NSString *)save:(ScreenLayout *)layout;     // nil if saved, otherwise the reason it was not
@end
