// SQLite storage. All access runs on one background queue, in order.
#import <Foundation/Foundation.h>

// Column name -> NSString or NSNumber. NULL columns are left out.
typedef NSDictionary<NSString *, id> DBRow;

// Only valid inside a Database block.
@interface DBConnection : NSObject
@property (readonly) long long lastInsertID;
@property (readonly) int changedRows; // rows changed by the last INSERT, UPDATE or DELETE
@property (copy, readonly) NSString *lastError;
// args: NSString, NSNumber or NSNull, one for each "?".
- (BOOL)execute:(NSString *)sql args:(NSArray *)args;
- (NSArray<DBRow *> *)query:(NSString *)sql args:(NSArray *)args; // nil on error
// Saves everything the block did, or nothing if it returns NO.
- (BOOL)transaction:(BOOL (^)(void))block;
@end

@interface Database : NSObject
+ (NSURL *)defaultURL;
- (instancetype)initWithURL:(NSURL *)url;

@property (readonly) BOOL available;
// Something the user should know: why the database is unavailable, or that a damaged one was replaced.
@property (copy, readonly) NSString *problem;

// Runs later in the background. Does nothing if the database is unavailable.
- (void)write:(void (^)(DBConnection *db))block;
// Waits for the result. Returns nil if the database is unavailable.
// Never call this from inside another Database block: it would wait for itself.
- (id)sync:(id (^)(DBConnection *db))block;
// Finishes pending writes and closes the file.
- (void)close;
@end
