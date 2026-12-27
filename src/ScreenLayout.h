// The design of the main screen: the page size, and which function is where.
#import <Cocoa/Cocoa.h>
#import "ControlCatalog.h"

@interface ScreenItem : NSObject <NSCopying>
@property (strong, readonly) ControlSpec *spec;
@property NSRect frame;      // in page points, from the top left corner
@property CGFloat textSize;  // 0 = automatic
+ (instancetype)itemWithSpec:(ControlSpec *)spec frame:(NSRect)frame;
@end

@interface ScreenLayout : NSObject <NSCopying>
@property NSSize pageSize;
@property (strong, readonly) NSMutableArray<ScreenItem *> *items; // later items are on top

+ (NSSize)minPageSize;
+ (instancetype)originalLayout;                     // the screen the app came with
+ (instancetype)layoutFromJSON:(NSString *)json;    // nil if it cannot be read
- (NSString *)JSON;
- (BOOL)isEqualToLayout:(ScreenLayout *)other;

// Makes the item no smaller than its minimum and moves it fully onto the page.
- (void)fitItem:(ScreenItem *)item;
@end
