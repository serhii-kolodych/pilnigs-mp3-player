#import "ScreenLayout.h"

@interface ScreenItem ()
@property (strong, readwrite) ControlSpec *spec;
@end

@implementation ScreenItem
+ (instancetype)itemWithSpec:(ControlSpec *)spec frame:(NSRect)frame {
    ScreenItem *i = [self new];
    i.spec = spec;
    i.frame = frame;
    return i;
}
- (id)copyWithZone:(NSZone *)zone {
    ScreenItem *i = [ScreenItem itemWithSpec:self.spec frame:self.frame];
    i.textSize = self.textSize;
    return i;
}
@end

@interface ScreenLayout ()
@property (strong, readwrite) NSMutableArray<ScreenItem *> *items;
@end

@implementation ScreenLayout

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    self.pageSize = NSMakeSize(980, 670);
    self.items = [NSMutableArray array];
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    ScreenLayout *l = [ScreenLayout new];
    l.pageSize = self.pageSize;
    for (ScreenItem *i in self.items) [l.items addObject:[i copy]];
    return l;
}

+ (NSSize)minPageSize { return NSMakeSize(300, 160); }

- (void)add:(NSString *)control x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h {
    [self.items addObject:[ScreenItem itemWithSpec:[ControlCatalog specFor:control] frame:NSMakeRect(x, y, w, h)]];
}

+ (instancetype)originalLayout {
    ScreenLayout *l = [self new];
    [l add:@"chooseFolder" x:30  y:24  w:300 h:64];
    [l add:@"folderPath"   x:350 y:42  w:600 h:30];
    [l add:@"songTitle"    x:30  y:112 w:920 h:96];
    [l add:@"songInfo"     x:30  y:214 w:920 h:30];
    [l add:@"timeElapsed"  x:30  y:266 w:90  h:26];
    [l add:@"timeTotal"    x:860 y:266 w:90  h:26];
    [l add:@"progress"     x:135 y:262 w:710 h:30];
    [l add:@"previous"     x:30  y:318 w:290 h:150];
    [l add:@"playPause"    x:345 y:318 w:290 h:150];
    [l add:@"next"         x:660 y:318 w:290 h:150];
    [l add:@"quieter"      x:30  y:494 w:190 h:130];
    [l add:@"louder"       x:450 y:494 w:190 h:130];
    [l add:@"volumeText"   x:235 y:500 w:200 h:30];
    [l add:@"volumeBar"    x:245 y:540 w:180 h:76];
    [l add:@"delete"       x:665 y:494 w:285 h:130];
    [l add:@"undoDelete"   x:665 y:630 w:285 h:30];
    return l;
}

- (void)fitItem:(ScreenItem *)item {
    NSRect f = item.frame;
    NSSize min = item.spec.minSize, page = self.pageSize;
    f.size.width = MAX(min.width, MIN(round(f.size.width), page.width));
    f.size.height = MAX(min.height, MIN(round(f.size.height), page.height));
    f.origin.x = MAX(0, MIN(round(f.origin.x), page.width - f.size.width));
    f.origin.y = MAX(0, MIN(round(f.origin.y), page.height - f.size.height));
    item.frame = f;
}

- (BOOL)isEqualToLayout:(ScreenLayout *)other {
    if (!other || !NSEqualSizes(self.pageSize, other.pageSize) || self.items.count != other.items.count) return NO;
    for (NSUInteger i = 0; i < self.items.count; i++) {
        ScreenItem *a = self.items[i], *b = other.items[i];
        if (a.spec != b.spec || !NSEqualRects(a.frame, b.frame) || a.textSize != b.textSize) return NO;
    }
    return YES;
}

// ---------------------------------------------------------------- JSON

- (NSString *)JSON {
    NSMutableArray *list = [NSMutableArray array];
    for (ScreenItem *i in self.items) {
        NSRect f = i.frame;
        [list addObject:@{@"control": i.spec.identifier,
                          @"frame": @[@(f.origin.x), @(f.origin.y), @(f.size.width), @(f.size.height)],
                          @"text": @(i.textSize)}];
    }
    NSDictionary *root = @{@"format": @1, @"page": @[@(self.pageSize.width), @(self.pageSize.height)], @"items": list};
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

// The numbers in the list, or nil if it is not a list of exactly that many numbers.
static NSArray<NSNumber *> *Numbers(id value, NSUInteger count) {
    if (![value isKindOfClass:NSArray.class] || [value count] != count) return nil;
    for (id n in value) if (![n isKindOfClass:NSNumber.class]) return nil;
    return value;
}

+ (instancetype)layoutFromJSON:(NSString *)json {
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class]) return nil;
    NSArray<NSNumber *> *page = Numbers(root[@"page"], 2);
    NSArray *list = root[@"items"];
    if (!page || ![list isKindOfClass:NSArray.class]) return nil;

    ScreenLayout *l = [self new];
    NSSize min = [self minPageSize];
    l.pageSize = NSMakeSize(MAX(min.width, page[0].doubleValue), MAX(min.height, page[1].doubleValue));
    for (NSDictionary *d in list) {
        if (![d isKindOfClass:NSDictionary.class] || ![d[@"control"] isKindOfClass:NSString.class]) continue;
        ControlSpec *spec = [ControlCatalog specFor:d[@"control"]];
        NSArray<NSNumber *> *f = Numbers(d[@"frame"], 4);
        if (!spec || !f) continue; // a function this version does not have
        ScreenItem *i = [ScreenItem itemWithSpec:spec frame:NSMakeRect(f[0].doubleValue, f[1].doubleValue, f[2].doubleValue, f[3].doubleValue)];
        if ([d[@"text"] isKindOfClass:NSNumber.class]) i.textSize = MAX(0, [d[@"text"] doubleValue]);
        [l fitItem:i];
        [l.items addObject:i];
    }
    return l;
}

@end
