// Every operation on song files goes through here, so that all of them are logged.
#import <Foundation/Foundation.h>
#import "HistoryManager.h"

@interface FileOrganizer : NSObject
- (instancetype)initWithHistory:(HistoryManager *)history;

// Moves a song into folder. Automatically renames on conflict ("Track (2).mp3").
- (BOOL)move:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error;

// Moves a song into the configurable Rejected folder (replaces permanent deletion fallback).
- (BOOL)reject:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
  resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error;

// Copies a song into folder, keeping the original untouched. Auto-renames on conflict.
- (BOOL)copy:(NSURL *)song toFolder:(NSURL *)folder details:(NSDictionary *)details
resultingURL:(NSURL **)destURL renamed:(BOOL *)renamed error:(NSError **)error;

// Removes a previously created copy when undoing a copy operation. Never deletes the original.
- (BOOL)removeCopy:(NSURL *)copiedFile original:(NSURL *)original details:(NSDictionary *)details error:(NSError **)error;

// trashed: where the file is in the Trash. It can be nil even on success.
- (BOOL)trash:(NSURL *)song trashedURL:(NSURL **)trashed error:(NSError **)error;

// Restores a moved, rejected, or trashed file back to its original location (auto-renames on conflict).
- (BOOL)restore:(NSURL *)current to:(NSURL *)original error:(NSError **)error;
- (BOOL)restore:(NSURL *)current to:(NSURL *)original details:(NSDictionary *)details
   resultingURL:(NSURL **)restoredURL renamed:(BOOL *)renamed error:(NSError **)error;
@end
