#import "SoundManager.h"
#import "AudioEngine.h"

static NSString *const kRememberPerDeviceKey = @"soundRememberPerOutputDevice";

NSNotificationName const SoundSettingsDidChangeNotification = @"SoundSettingsDidChange";

static NSString *const kGlobalSettingsKey = @"soundEffectsSettings";
static NSString *const kPanelCollapsedKey = @"soundEffectsPanelCollapsed";

static NSString *ToJSONString(id obj) {
    if (!obj) return @"{}";
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"{}";
}

static id FromJSONString(NSString *s) {
    if (![s isKindOfClass:NSString.class] || s.length == 0) return nil;
    return [NSJSONSerialization JSONObjectWithData:[s dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

@interface SoundManager ()
@property (strong) Database *db;
@property (strong) LibraryManager *library;
@end

@implementation SoundManager

- (instancetype)initWithDatabase:(Database *)db library:(LibraryManager *)library {
    self = [super init];
    if (!self) return nil;
    self.db = db;
    self.library = library;
    [self loadGlobalSettings];
    [self seedBuiltInPresets];
    return self;
}

- (void)notifyChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:SoundSettingsDidChangeNotification object:self];
    });
}

// ---------------------------------------------------------------- Global settings

- (void)loadGlobalSettings {
    NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kGlobalSettingsKey];
    _globalSettings = saved ? [AudioEffectSettings fromDictionary:saved] : [AudioEffectSettings flatSettings];
}

- (void)setGlobalSettings:(AudioEffectSettings *)globalSettings {
    _globalSettings = globalSettings ? [globalSettings copy] : [AudioEffectSettings flatSettings];
    [[NSUserDefaults standardUserDefaults] setObject:[_globalSettings toDictionary] forKey:kGlobalSettingsKey];
    [self notifyChanged];
}

- (BOOL)effectsPanelCollapsed {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPanelCollapsedKey];
}

- (void)setEffectsPanelCollapsed:(BOOL)collapsed {
    [[NSUserDefaults standardUserDefaults] setBool:collapsed forKey:kPanelCollapsedKey];
}

// ---------------------------------------------------------------- Presets

- (void)seedBuiltInPresets {
    NSArray<EQPreset *> *builtins = [EQPreset builtInPresets];
    double now = [NSDate date].timeIntervalSince1970;
    [self.db sync:^id(DBConnection *db) {
        [db transaction:^BOOL {
            for (EQPreset *p in builtins) {
                [db execute:@"INSERT OR IGNORE INTO presets(name, builtin, bands, bass_boost, created_at, updated_at) "
                             "VALUES(?, 1, ?, ?, ?, ?)"
                       args:@[p.name, ToJSONString(p.bands), @(p.bassBoost), @(now), @(now)]];
            }
            return YES;
        }];
        return nil;
    }];
}

- (EQPreset *)presetFromRow:(DBRow *)r {
    EQPreset *p = [EQPreset new];
    p.presetID = r[@"id"];
    p.name = r[@"name"];
    p.builtin = [r[@"builtin"] boolValue];
    id parsed = FromJSONString(r[@"bands"]);
    p.bands = [parsed isKindOfClass:NSArray.class] ? parsed : @[@0,@0,@0,@0,@0,@0,@0,@0,@0,@0];
    p.bassBoost = [r[@"bass_boost"] floatValue];
    return p;
}

- (NSArray<EQPreset *> *)allPresets {
    NSArray<EQPreset *> *res = [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *rows = [db query:@"SELECT id, name, builtin, bands, bass_boost FROM presets ORDER BY builtin DESC, id ASC" args:@[]];
        NSMutableArray<EQPreset *> *out = [NSMutableArray arrayWithCapacity:rows.count];
        for (DBRow *r in rows) [out addObject:[self presetFromRow:r]];
        return out;
    }];
    return res.count ? res : [EQPreset builtInPresets];
}

- (EQPreset *)presetNamed:(NSString *)name {
    if (!name.length) return nil;
    for (EQPreset *p in [self allPresets]) {
        if ([p.name isEqualToString:name]) return p;
    }
    return nil;
}

- (BOOL)saveCustomPresetNamed:(NSString *)name
                        bands:(NSArray<NSNumber *> *)bands
                    bassBoost:(float)bassBoost
                        error:(NSError **)error {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (error) *error = [NSError errorWithDomain:@"EasyPlayerSound" code:10
                                            userInfo:@{NSLocalizedDescriptionKey: @"Preset name cannot be empty."}];
        return NO;
    }
    double now = [NSDate date].timeIntervalSince1970;
    NSString *bandsJSON = ToJSONString(bands);
    __block NSError *dbErr = nil;
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *existing = [db query:@"SELECT id, builtin FROM presets WHERE name = ?" args:@[trimmed]];
        if (existing.count > 0) {
            if ([existing[0][@"builtin"] boolValue]) {
                dbErr = [NSError errorWithDomain:@"EasyPlayerSound" code:11
                                        userInfo:@{NSLocalizedDescriptionKey: @"Built-in presets cannot be overwritten. Please choose a different name."}];
                return @NO;
            }
            BOOL u = [db execute:@"UPDATE presets SET bands = ?, bass_boost = ?, updated_at = ? WHERE id = ?"
                            args:@[bandsJSON, @(bassBoost), @(now), existing[0][@"id"]]];
            return @(u);
        }
        BOOL ins = [db execute:@"INSERT INTO presets(name, builtin, bands, bass_boost, created_at, updated_at) VALUES(?, 0, ?, ?, ?, ?)"
                          args:@[trimmed, bandsJSON, @(bassBoost), @(now), @(now)]];
        return @(ins);
    }];
    if (dbErr && error) *error = dbErr;
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

- (BOOL)deleteCustomPreset:(EQPreset *)preset {
    if (!preset || preset.builtin || !preset.presetID) return NO;
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        BOOL d = [db execute:@"DELETE FROM presets WHERE id = ? AND builtin = 0" args:@[preset.presetID]];
        return @(d && db.changedRows > 0);
    }];
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

// ---------------------------------------------------------------- Loudness cache

- (NSNumber *)trackIDForURL:(NSURL *)url {
    if (!url) return nil;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return nil;
    return [self.db sync:^id(DBConnection *db) {
        return [LibraryManager trackIDForRef:ref in:db];
    }];
}

- (NSNumber *)cachedLoudnessDBForURL:(NSURL *)url {
    if (!url) return nil;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return nil;
    return [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *rows = [db query:@"SELECT loudness_db FROM tracks WHERE volume_id = ? AND rel_path = ?"
                                      args:@[ref.volumeID, ref.relPath]];
        return rows.count ? rows[0][@"loudness_db"] : nil;
    }];
}

- (void)saveLoudnessDB:(float)dbValue forURL:(NSURL *)url {
    if (!url || !isfinite(dbValue)) return;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return;
    [self.db write:^(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return;
        [db execute:@"UPDATE tracks SET loudness_db = ? WHERE id = ?" args:@[@(dbValue), tid]];
    }];
}

// ---------------------------------------------------------------- Per-song checkbox history

- (NSArray<SongChange *> *)changesForTrackID:(NSNumber *)tid in:(DBConnection *)db {
    if (!tid) return @[];
    NSArray<DBRow *> *rows = [db query:@"SELECT id, track_id, kind, params, label, enabled, position, created_at "
                                        "FROM changes WHERE track_id = ? ORDER BY position ASC, id ASC"
                                  args:@[tid]];
    NSMutableArray<SongChange *> *out = [NSMutableArray arrayWithCapacity:rows.count];
    for (DBRow *r in rows) {
        SongChange *c = [SongChange new];
        c.changeID = [r[@"id"] longLongValue];
        c.trackID = [r[@"track_id"] longLongValue];
        c.kind = r[@"kind"];
        id parsed = FromJSONString(r[@"params"]);
        c.params = [parsed isKindOfClass:NSDictionary.class] ? parsed : @{};
        c.label = r[@"label"] ?: @"";
        c.enabled = [r[@"enabled"] boolValue];
        c.position = [r[@"position"] integerValue];
        c.createdAt = [r[@"created_at"] doubleValue];
        [out addObject:c];
    }
    return out;
}

- (NSArray<SongChange *> *)changesForURL:(NSURL *)url {
    if (!url) return @[];
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return @[];
    NSArray<SongChange *> *res = [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *tr = [db query:@"SELECT id FROM tracks WHERE volume_id = ? AND rel_path = ?"
                                    args:@[ref.volumeID, ref.relPath]];
        if (tr.count == 0) return @[];
        return [self changesForTrackID:tr[0][@"id"] in:db];
    }];
    return res ?: @[];
}

- (SongChange *)addChangeForURL:(NSURL *)url
                           kind:(NSString *)kind
                         params:(NSDictionary *)params
                          label:(NSString *)label {
    if (!url || !kind.length) return nil;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return nil;
    double now = [NSDate date].timeIntervalSince1970;
    NSString *json = ToJSONString(params ?: @{});
    SongChange *created = [self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return nil;
        NSArray<DBRow *> *mx = [db query:@"SELECT COALESCE(MAX(position), 0) AS m FROM changes WHERE track_id = ?" args:@[tid]];
        NSInteger nextPos = mx.count ? ([mx[0][@"m"] integerValue] + 1) : 1;
        BOOL ok = [db execute:@"INSERT INTO changes(track_id, kind, params, label, enabled, position, created_at) "
                               "VALUES(?, ?, ?, ?, 1, ?, ?)"
                         args:@[tid, kind, json, label ?: @"", @(nextPos), @(now)]];
        if (!ok) return nil;
        SongChange *c = [SongChange new];
        c.changeID = db.lastInsertID;
        c.trackID = tid.longLongValue;
        c.kind = kind;
        c.params = params ?: @{};
        c.label = label ?: @"";
        c.enabled = YES;
        c.position = nextPos;
        c.createdAt = now;
        return c;
    }];
    if (created) [self notifyChanged];
    return created;
}

- (BOOL)setAllChangesForTrackID:(long long)trackID enabled:(BOOL)enabled {
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        return @([db execute:@"UPDATE changes SET enabled = ? WHERE track_id = ?" args:@[@(enabled), @(trackID)]]);
    }];
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

- (BOOL)setChangeID:(long long)changeID enabled:(BOOL)enabled {
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        BOOL u = [db execute:@"UPDATE changes SET enabled = ? WHERE id = ?" args:@[@(enabled ? 1 : 0), @(changeID)]];
        return @(u && db.changedRows > 0);
    }];
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

- (AudioEffectSettings *)foldedSettingsFromChanges:(NSArray<SongChange *> *)changes {
    AudioEffectSettings *s = [AudioEffectSettings flatSettings];
    for (SongChange *c in changes) {
        if (!c.enabled) continue;
        NSDictionary *p = c.params;
        if ([c.kind isEqualToString:@"preset"]) {
            s.eqEnabled = YES;
            if ([p[@"bands"] isKindOfClass:NSArray.class]) s.eqBands = p[@"bands"];
            if (p[@"bassBoost"] != nil) s.bassBoost = [p[@"bassBoost"] floatValue];
            if ([p[@"name"] isKindOfClass:NSString.class]) s.presetName = p[@"name"];
        } else if ([c.kind isEqualToString:@"eq"]) {
            if (p[@"eqEnabled"] != nil) s.eqEnabled = [p[@"eqEnabled"] boolValue];
            if ([p[@"bands"] isKindOfClass:NSArray.class]) s.eqBands = p[@"bands"];
            s.presetName = [p[@"presetName"] isKindOfClass:NSString.class] ? p[@"presetName"] : @"Custom";
        } else if ([c.kind isEqualToString:@"bass_boost"]) {
            if (p[@"bassBoost"] != nil) s.bassBoost = [p[@"bassBoost"] floatValue];
        } else if ([c.kind isEqualToString:@"normalize"]) {
            if (p[@"normalizeEnabled"] != nil) s.normalizeEnabled = [p[@"normalizeEnabled"] boolValue];
        } else if ([c.kind isEqualToString:@"speed"]) {
            if (p[@"playbackRate"] != nil) s.playbackRate = [p[@"playbackRate"] floatValue];
        } else if ([c.kind isEqualToString:@"pitch"]) {
            if (p[@"pitchCents"] != nil) s.pitchCents = [p[@"pitchCents"] floatValue];
        } else if ([c.kind isEqualToString:@"balance"]) {
            if (p[@"balance"]) s.balance = [p[@"balance"] floatValue];
        } else if ([c.kind isEqualToString:@"mono"]) {
            if (p[@"monoMode"]) s.monoMode = [p[@"monoMode"] boolValue];
        } else if ([c.kind isEqualToString:@"reverb"]) {
            if (p[@"reverbMix"]) s.reverbMix = [p[@"reverbMix"] floatValue];
            if (p[@"reverbPreset"]) s.reverbPreset = [p[@"reverbPreset"] integerValue];
        } else if ([c.kind isEqualToString:@"filters"]) {
            if (p[@"highPassFreq"]) s.highPassFreq = [p[@"highPassFreq"] floatValue];
            if (p[@"lowPassFreq"]) s.lowPassFreq = [p[@"lowPassFreq"] floatValue];
        } else if ([c.kind isEqualToString:@"dynamics"]) {
            if (p[@"compressorEnabled"]) s.compressorEnabled = [p[@"compressorEnabled"] boolValue];
            if (p[@"compressorThresholdDB"]) s.compressorThresholdDB = [p[@"compressorThresholdDB"] floatValue];
            if (p[@"limiterEnabled"]) s.limiterEnabled = [p[@"limiterEnabled"] boolValue];
        } else if ([c.kind isEqualToString:@"crossfade"]) {
            if (p[@"crossfadeSeconds"]) s.crossfadeSeconds = [p[@"crossfadeSeconds"] floatValue];
        } else if ([c.kind isEqualToString:@"snapshot"]) {
            s = [AudioEffectSettings fromDictionary:p];
        }
    }
    return s;
}

// ---------------------------------------------------------------- Versions & default_version_id

- (NSArray<SongVersion *> *)versionsForURL:(NSURL *)url {
    if (!url) return @[];
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return @[];
    NSArray<SongVersion *> *res = [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *tr = [db query:@"SELECT id, default_version_id FROM tracks WHERE volume_id = ? AND rel_path = ?"
                                    args:@[ref.volumeID, ref.relPath]];
        if (tr.count == 0) return @[];
        NSNumber *tid = tr[0][@"id"];
        NSNumber *defID = tr[0][@"default_version_id"];
        NSArray<DBRow *> *vrows = [db query:@"SELECT id, track_id, name, created_at FROM versions WHERE track_id = ? ORDER BY created_at DESC, id DESC"
                                       args:@[tid]];
        NSMutableArray<SongVersion *> *out = [NSMutableArray arrayWithCapacity:vrows.count];
        for (DBRow *r in vrows) {
            SongVersion *v = [SongVersion new];
            v.versionID = [r[@"id"] longLongValue];
            v.trackID = [r[@"track_id"] longLongValue];
            v.name = r[@"name"];
            v.createdAt = [r[@"created_at"] doubleValue];
            v.isDefault = (defID != nil && defID.longLongValue == v.versionID);
            NSArray<DBRow *> *vc = [db query:@"SELECT change_id FROM version_changes WHERE version_id = ? ORDER BY position ASC"
                                        args:@[@(v.versionID)]];
            NSMutableArray<NSNumber *> *ids = [NSMutableArray arrayWithCapacity:vc.count];
            for (DBRow *cr in vc) [ids addObject:cr[@"change_id"]];
            v.changeIDs = ids;
            [out addObject:v];
        }
        return out;
    }];
    return res ?: @[];
}

- (SongVersion *)saveVersionNamed:(NSString *)name
                           forURL:(NSURL *)url
                 fallbackSettings:(AudioEffectSettings *)fallback
                            error:(NSError **)error {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!url || trimmed.length == 0) {
        if (error) *error = [NSError errorWithDomain:@"EasyPlayerSound" code:20
                                            userInfo:@{NSLocalizedDescriptionKey: @"Version name cannot be empty."}];
        return nil;
    }
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return nil;

    // Ensure at least one enabled change exists so the saved version faithfully restores the current sound.
    NSArray<SongChange *> *existingChanges = [self changesForURL:url];
    NSMutableArray<SongChange *> *enabledChanges = [NSMutableArray array];
    for (SongChange *c in existingChanges) if (c.enabled) [enabledChanges addObject:c];
    if (enabledChanges.count == 0) {
        AudioEffectSettings *snap = fallback ?: self.globalSettings;
        SongChange *c = [self addChangeForURL:url
                                         kind:@"snapshot"
                                       params:[snap toDictionary]
                                        label:[snap shortSummary]];
        if (c) [enabledChanges addObject:c];
    }

    double now = [NSDate date].timeIntervalSince1970;
    __block NSError *dbErr = nil;
    SongVersion *saved = [self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return nil;
        __block SongVersion *v = nil;
        BOOL ok = [db transaction:^BOOL {
            // Check duplicate name for this track (replace its change links if updating).
            NSArray<DBRow *> *dup = [db query:@"SELECT id FROM versions WHERE track_id = ? AND name = ?" args:@[tid, trimmed]];
            long long vid = 0;
            if (dup.count > 0) {
                vid = [dup[0][@"id"] longLongValue];
                if (![db execute:@"DELETE FROM version_changes WHERE version_id = ?" args:@[@(vid)]]) return NO;
                if (![db execute:@"UPDATE versions SET created_at = ? WHERE id = ?" args:@[@(now), @(vid)]]) return NO;
            } else {
                if (![db execute:@"INSERT INTO versions(track_id, name, created_at) VALUES(?, ?, ?)" args:@[tid, trimmed, @(now)]]) {
                    dbErr = [NSError errorWithDomain:@"EasyPlayerSound" code:21
                                            userInfo:@{NSLocalizedDescriptionKey: db.lastError ?: @"Could not save version."}];
                    return NO;
                }
                vid = db.lastInsertID;
            }
            NSMutableArray<NSNumber *> *ids = [NSMutableArray arrayWithCapacity:enabledChanges.count];
            NSInteger pos = 1;
            for (SongChange *c in enabledChanges) {
                if (![db execute:@"INSERT INTO version_changes(version_id, change_id, position) VALUES(?, ?, ?)"
                            args:@[@(vid), @(c.changeID), @(pos++)]]) return NO;
                [ids addObject:@(c.changeID)];
            }
            v = [SongVersion new];
            v.versionID = vid;
            v.trackID = tid.longLongValue;
            v.name = trimmed;
            v.changeIDs = ids;
            v.createdAt = now;
            return YES;
        }];
        return ok ? v : nil;
    }];
    if (dbErr && error) *error = dbErr;
    if (saved) [self notifyChanged];
    return saved;
}

- (BOOL)applyVersionID:(long long)versionID trackID:(NSNumber *)tid in:(DBConnection *)db {
    if (!tid) return NO;
    NSArray<DBRow *> *vc = [db query:@"SELECT change_id FROM version_changes WHERE version_id = ?" args:@[@(versionID)]];
    NSSet<NSNumber *> *want = [NSSet setWithArray:[vc valueForKey:@"change_id"]];
    return [db transaction:^BOOL {
        if (![db execute:@"UPDATE changes SET enabled = 0 WHERE track_id = ?" args:@[tid]]) return NO;
        for (NSNumber *cid in want) {
            if (![db execute:@"UPDATE changes SET enabled = 1 WHERE id = ? AND track_id = ?" args:@[cid, tid]]) return NO;
        }
        return YES;
    }];
}

- (BOOL)applyVersion:(SongVersion *)version forURL:(NSURL *)url {
    if (!version || !url) return NO;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return NO;
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return @NO;
        return @([self applyVersionID:version.versionID trackID:tid in:db]);
    }];
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

- (NSNumber *)defaultVersionIDForURL:(NSURL *)url {
    if (!url) return nil;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return nil;
    return [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *rows = [db query:@"SELECT default_version_id FROM tracks WHERE volume_id = ? AND rel_path = ?"
                                      args:@[ref.volumeID, ref.relPath]];
        return rows.count ? rows[0][@"default_version_id"] : nil;
    }];
}

- (BOOL)setDefaultVersionID:(NSNumber *)versionID forURL:(NSURL *)url {
    if (!url) return NO;
    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return NO;
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
        if (!tid) return @NO;
        BOOL u = [db execute:@"UPDATE tracks SET default_version_id = ? WHERE id = ?"
                        args:@[versionID ?: [NSNull null], tid]];
        return @(u);
    }];
    if (ok.boolValue) [self notifyChanged];
    return ok.boolValue;
}

- (BOOL)setAlwaysPlay:(BOOL)always forURL:(NSURL *)url currentSettings:(AudioEffectSettings *)settings {
    if (!url) return NO;
    if (!always) {
        return [self setDefaultVersionID:nil forURL:url];
    }
    // Check if an existing version matches the currently enabled change IDs.
    NSArray<SongChange *> *changes = [self changesForURL:url];
    NSMutableArray<NSNumber *> *enabledIDs = [NSMutableArray array];
    for (SongChange *c in changes) if (c.enabled) [enabledIDs addObject:@(c.changeID)];

    NSArray<SongVersion *> *versions = [self versionsForURL:url];
    if (enabledIDs.count > 0) {
        for (SongVersion *v in versions) {
            if ([v.changeIDs isEqualToArray:enabledIDs]) {
                return [self setDefaultVersionID:@(v.versionID) forURL:url];
            }
        }
    }
    SongVersion *v = [self saveVersionNamed:@"Always Play" forURL:url fallbackSettings:settings error:nil];
    if (!v) return NO;
    return [self setDefaultVersionID:@(v.versionID) forURL:url];
}

- (BOOL)recordRenderedURL:(NSURL *)url effects:(AudioEffectSettings *)effects duration:(double)duration {
    TrackRef *ref = [self.library refForURL:url];
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
    if (!attrs || !ref) return NO;
    NSMutableDictionary *snapshot = [effects.toDictionary mutableCopy];
    snapshot[@"rendered"] = @YES;
    NSNumber *ok = [self.db sync:^id(DBConnection *db) {
        return @([db transaction:^BOOL {
            NSNumber *tid = [LibraryManager trackIDForRef:ref in:db];
            if (!tid) return NO;
            if (![db execute:@"UPDATE tracks SET default_version_id=NULL, loudness_db=NULL, tags_modified=NULL, "
                             "bpm=NULL, musical_key=NULL, fingerprint=NULL, content_sha256=NULL, "
                             "file_size=?, modified_at=?, duration=? WHERE id=?"
                        args:@[@(attrs.fileSize),@(attrs.fileModificationDate.timeIntervalSince1970),@(duration),tid]]) return NO;
            if (![db execute:@"UPDATE changes SET enabled=0 WHERE track_id=?" args:@[tid]]) return NO;
            return [db execute:@"INSERT INTO changes(track_id,kind,params,label,enabled,position,created_at) "
                                "SELECT ?, 'snapshot', ?, ?, 0, COALESCE(MAX(position),0)+1, ? FROM changes WHERE track_id=?"
                           args:@[tid,ToJSONString(snapshot),[@"Applied to file · " stringByAppendingString:effects.shortSummary],
                                  @(NSDate.date.timeIntervalSince1970),tid]];
        }]);
    }];
    if (ok.boolValue) {
        [self.library refreshLibrary];
        [self notifyChanged];
    }
    return ok.boolValue;
}

// ---------------------------------------------------------------- Effective settings

- (AudioEffectSettings *)effectiveSettingsForURL:(NSURL *)url
                               activateDefaultID:(BOOL)activateDefault
                                 hasSongOverride:(BOOL *)hasOverride {
    if (hasOverride) *hasOverride = NO;
    if (!url) return [self.globalSettings copy];

    TrackRef *ref = [self.library refForURL:url];
    if (!ref) return [self.globalSettings copy];

    __block BOOL overrideActive = NO;
    AudioEffectSettings *resolved = [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *tr = [db query:@"SELECT id, default_version_id FROM tracks WHERE volume_id = ? AND rel_path = ?"
                                    args:@[ref.volumeID, ref.relPath]];
        if (tr.count == 0) return nil;
        NSNumber *tid = tr[0][@"id"];
        NSNumber *defID = tr[0][@"default_version_id"];

        if (activateDefault && defID != nil) {
            [self applyVersionID:defID.longLongValue trackID:tid in:db];
        }

        NSArray<SongChange *> *changes = [self changesForTrackID:tid in:db];
        BOOL anyEnabled = NO;
        for (SongChange *c in changes) {
            if (c.enabled) { anyEnabled = YES; break; }
        }
        if (anyEnabled) {
            overrideActive = YES;
            return [self foldedSettingsFromChanges:changes];
        }
        // A rendered song already contains its effects. Do not layer the global
        // settings on top when all of the per-song boxes are off.
        for (SongChange *c in changes) if ([c.params[@"rendered"] boolValue]) {
            overrideActive = YES;
            return [AudioEffectSettings flatSettings];
        }
        return nil;
    }];

    if (hasOverride) *hasOverride = overrideActive;
    return resolved ?: [self.globalSettings copy];
}


- (BOOL)rememberPerOutputDevice {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kRememberPerDeviceKey];
}

- (void)setRememberPerOutputDevice:(BOOL)remember {
    [[NSUserDefaults standardUserDefaults] setBool:remember forKey:kRememberPerDeviceKey];
    if (remember) {
        NSString *uid = nil, *name = nil;
        if ([AudioEngine currentOutputDeviceUID:&uid name:&name] && uid.length) {
            [self saveProfile:self.globalSettings forDeviceUID:uid name:name];
        }
    }
    [self notifyChanged];
}

- (void)saveProfile:(AudioEffectSettings *)settings forDeviceUID:(NSString *)uid name:(NSString *)name {
    if (!uid.length || !settings) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:[settings toDictionary] options:0 error:nil];
    if (!data) return;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    double now = [NSDate date].timeIntervalSince1970;
    [self.db sync:^id(DBConnection *db) {
        [db execute:@"INSERT OR REPLACE INTO device_sound_profiles (device_uid, device_name, settings_json, updated_at) VALUES (?, ?, ?, ?)"
               args:@[uid, name ?: @"Output Device", json ?: @"{}", @(now)]];
        return nil;
    }];
}

- (AudioEffectSettings *)profileForDeviceUID:(NSString *)uid {
    if (!uid.length) return nil;
    return [self.db sync:^id(DBConnection *db) {
        NSArray<DBRow *> *rows = [db query:@"SELECT settings_json FROM device_sound_profiles WHERE device_uid = ?" args:@[uid]];
        if (rows.count == 0) return nil;
        NSString *json = rows[0][@"settings_json"];
        if (![json isKindOfClass:[NSString class]] || json.length == 0) return nil;
        id obj = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        return [obj isKindOfClass:[NSDictionary class]] ? [AudioEffectSettings fromDictionary:obj] : nil;
    }];
}

- (BOOL)applyProfileForCurrentOutputDevice:(NSString **)outDeviceName {
    NSString *uid = nil, *name = nil;
    if (![AudioEngine currentOutputDeviceUID:&uid name:&name] || !uid.length) return NO;
    if (outDeviceName) *outDeviceName = name;
    if (!self.rememberPerOutputDevice) return NO;
    AudioEffectSettings *prof = [self profileForDeviceUID:uid];
    if (!prof) return NO;
    self.globalSettings = prof;
    return YES;
}

@end
