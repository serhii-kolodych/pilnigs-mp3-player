#import "ShortcutManager.h"

@implementation ShortcutBinding

- (NSString *)formattedShortcut {
    if (!self.keyEquiv.length) return @"None";
    NSMutableString *s = [NSMutableString string];
    if (self.modifiers & NSEventModifierFlagControl) [s appendString:@"⌃"];
    if (self.modifiers & NSEventModifierFlagOption)  [s appendString:@"⌥"];
    if (self.modifiers & NSEventModifierFlagShift)   [s appendString:@"⇧"];
    if (self.modifiers & NSEventModifierFlagCommand) [s appendString:@"⌘"];
    if ([self.keyEquiv isEqualToString:@" "]) [s appendString:@"Space"];
    else [s appendString:self.keyEquiv.uppercaseString];
    return s;
}

@end

@interface ShortcutManager ()
@property (strong) Database *db;
@end

@implementation ShortcutManager

- (instancetype)initWithDatabase:(Database *)db {
    self = [super init];
    if (!self) return nil;
    _db = db;
    return self;
}

+ (NSArray<NSDictionary *> *)defaultSpecs {
    return @[
        @{@"id": @"showLibrary",   @"name": @"Show Library",              @"key": @"l", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"showOrganiser", @"name": @"Quick Sort & Destinations", @"key": @"k", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"showHistory",   @"name": @"Show History",              @"key": @"y", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"showEffects",   @"name": @"Audio Effects",             @"key": @"e", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagOption)},
        @{@"id": @"showEditor",    @"name": @"Audio Editor",              @"key": @"a", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
        @{@"id": @"exportEditor",  @"name": @"Export Edited Audio",       @"key": @"e", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"showBookmarks", @"name": @"Bookmarks & Notes",         @"key": @"b", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"quickPreview",  @"name": @"Toggle Quick Preview",      @"key": @"p", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
        @{@"id": @"miniPlayer",    @"name": @"Mini Player",               @"key": @"m", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
        @{@"id": @"alwaysOnTop",   @"name": @"Always on Top",             @"key": @"t", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
        @{@"id": @"findDuplicates",@"name": @"Duplicate Finder",          @"key": @"d", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
        @{@"id": @"editMetadata",  @"name": @"Metadata & Filename Editor",@"key": @"i", @"mod": @(NSEventModifierFlagCommand)},
        @{@"id": @"inspectQuality",@"name": @"Music Quality Inspector",   @"key": @"q", @"mod": @(NSEventModifierFlagCommand | NSEventModifierFlagShift)},
    ];
}

- (NSArray<ShortcutBinding *> *)allBindings {
    NSMutableDictionary<NSString *, DBRow *> *custom = [NSMutableDictionary dictionary];
    if (self.db.available) {
        NSArray<DBRow *> *rows = [self.db sync:^id(DBConnection *db) {
            return [db query:@"SELECT * FROM key_bindings" args:nil];
        }];
        for (DBRow *r in rows) {
            if (r[@"action_id"]) custom[r[@"action_id"]] = r;
        }
    }
    NSMutableArray<ShortcutBinding *> *out = [NSMutableArray array];
    for (NSDictionary *sp in [ShortcutManager defaultSpecs]) {
        ShortcutBinding *b = [ShortcutBinding new];
        b.actionID = sp[@"id"];
        b.displayName = sp[@"name"];
        DBRow *ov = custom[b.actionID];
        if (ov) {
            b.keyEquiv = ov[@"key_equiv"] ?: @"";
            b.modifiers = (NSEventModifierFlags)[ov[@"modifiers"] unsignedIntegerValue];
        } else {
            b.keyEquiv = sp[@"key"];
            b.modifiers = (NSEventModifierFlags)[sp[@"mod"] unsignedIntegerValue];
        }
        [out addObject:b];
    }
    return out;
}

- (ShortcutBinding *)bindingForAction:(NSString *)actionID {
    for (ShortcutBinding *b in [self allBindings]) {
        if ([b.actionID isEqualToString:actionID]) return b;
    }
    return nil;
}

- (void)setKey:(NSString *)keyEquiv modifiers:(NSEventModifierFlags)mods forAction:(NSString *)actionID {
    if (!actionID.length || !self.db.available) return;
    [self.db sync:^id(DBConnection *db) {
        [db execute:@"INSERT OR REPLACE INTO key_bindings (action_id, key_equiv, modifiers) VALUES (?, ?, ?)"
               args:@[actionID, keyEquiv ?: @"", @((unsigned long long)mods)]];
        return nil;
    }];
}

- (void)resetToDefaults {
    if (!self.db.available) return;
    [self.db sync:^id(DBConnection *db) {
        [db execute:@"DELETE FROM key_bindings" args:nil];
        return nil;
    }];
}

@end
