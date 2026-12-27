// Section 6 Configurable Keyboard Shortcuts persisted in SQLite key_bindings.
#import <Cocoa/Cocoa.h>
#import "Database.h"

@interface ShortcutBinding : NSObject
@property (copy) NSString *actionID;
@property (copy) NSString *displayName;
@property (copy) NSString *keyEquiv;
@property (nonatomic) NSEventModifierFlags modifiers;
@property (readonly) NSString *formattedShortcut;
@end

@interface ShortcutManager : NSObject
- (instancetype)initWithDatabase:(Database *)db;
- (NSArray<ShortcutBinding *> *)allBindings;
- (ShortcutBinding *)bindingForAction:(NSString *)actionID;
- (void)setKey:(NSString *)keyEquiv modifiers:(NSEventModifierFlags)mods forAction:(NSString *)actionID;
- (void)resetToDefaults;
@end
