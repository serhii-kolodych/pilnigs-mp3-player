#import "ScreenStore.h"

@interface ScreenStore ()
@property (strong) Database *db;
@end

@implementation ScreenStore

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    return self;
}

- (ScreenLayout *)load {
    NSString *json = [self.db sync:^id(DBConnection *db) {
        return [db query:@"SELECT layout FROM screens WHERE is_active = 1" args:nil].firstObject[@"layout"];
    }];
    ScreenLayout *saved = json ? [ScreenLayout layoutFromJSON:json] : nil;
    return saved ?: [ScreenLayout originalLayout];
}

- (NSString *)save:(ScreenLayout *)layout {
    if (!self.db.available) return self.db.problem ?: @"The library file is not available.";
    NSString *json = [layout JSON];
    NSNumber *now = @([NSDate date].timeIntervalSince1970);
    NSString *problem = [self.db sync:^id(DBConnection *db) {
        BOOL ok = [db transaction:^BOOL{
            if (![db execute:@"UPDATE screens SET layout = ?, updated_at = ? WHERE is_active = 1" args:@[json, now]]) return NO;
            if (db.changedRows > 0) return YES;
            return [db execute:@"INSERT INTO screens (name, layout, is_active, updated_at) VALUES ('My screen', ?, 1, ?)"
                          args:@[json, now]];
        }];
        return ok ? nil : (db.lastError ?: @"Unknown error");
    }];
    return problem;
}

@end
