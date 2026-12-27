// 2.0 Smart Playlists: rule-based dynamic playlists (BPM, rating, duration, key, genre, etc.).
#import <Foundation/Foundation.h>
#import "Database.h"
#import "Song.h"

@interface SmartPlaylistRule : NSObject
@property (copy) NSString *field; // bpm, rating, duration, plays, bitrate, year, genre, artist, title, format, key, favourite
@property (copy) NSString *op;    // is, contains, >, >=, <, <=, between
@property (copy) NSString *value;
@property (copy) NSString *value2; // used for "between"
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
- (BOOL)matchesSong:(Song *)song;
@end

@interface SmartPlaylist : NSObject
@property (strong) NSNumber *smartID;
@property (copy) NSString *name;
@property BOOL matchAll; // YES = AND, NO = OR
@property (copy) NSArray<SmartPlaylistRule *> *rules;
- (NSArray<Song *> *)filterSongs:(NSArray<Song *> *)songs;
- (NSString *)rulesSummary;
@end

@interface SmartPlaylistManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;
- (NSArray<SmartPlaylist *> *)all;
- (SmartPlaylist *)saveSmartPlaylist:(SmartPlaylist *)sp error:(NSError **)error;
- (BOOL)removeSmartPlaylist:(NSNumber *)smartID;
@end
