/* Quasar SDK: NSDictionary and NSMutableDictionary (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSDICTIONARY_H
#define QUASAR_NSDICTIONARY_H

#include <Foundation/NSEnumerator.h>

@class NSArray;

@interface NSDictionary : NSObject <NSFastEnumeration>
+ (instancetype)dictionary;
+ (instancetype)dictionaryWithObject:(id)object forKey:(id)key;
+ (instancetype)dictionaryWithObjects:(const id[])objects forKeys:(const id[])keys count:(NSUInteger)cnt;
+ (instancetype)dictionaryWithObjectsAndKeys:(id)firstObject, ... __attribute__((sentinel));
+ (instancetype)dictionaryWithDictionary:(NSDictionary *)dict;
- (instancetype)init;
- (instancetype)initWithObjects:(const id[])objects forKeys:(const id[])keys count:(NSUInteger)cnt;
@property (readonly) NSUInteger count;
- (id)objectForKey:(id)aKey;
- (id)objectForKeyedSubscript:(id)key;
@property (readonly, copy) NSArray *allKeys;
@property (readonly, copy) NSArray *allValues;
- (NSEnumerator *)keyEnumerator;
- (NSEnumerator *)objectEnumerator;
- (BOOL)isEqualToDictionary:(NSDictionary *)otherDictionary;
- (void)enumerateKeysAndObjectsUsingBlock:(void (^)(id key, id obj, BOOL *stop))block;
- (id)copyWithZone:(NSZone *)zone;
- (id)mutableCopyWithZone:(NSZone *)zone;
@end

@interface NSMutableDictionary : NSDictionary
+ (instancetype)dictionaryWithCapacity:(NSUInteger)numItems;
- (void)setObject:(id)anObject forKey:(id)aKey;
- (void)setObject:(id)obj forKeyedSubscript:(id)key;
- (void)removeObjectForKey:(id)aKey;
- (void)removeAllObjects;
- (void)addEntriesFromDictionary:(NSDictionary *)otherDictionary;
@end

/* Property-list files (F4a): XML is written; any format is read. */
@class NSString, NSURL, NSError;
@interface NSDictionary (QuasarPropertyListFiles)
+ (instancetype)dictionaryWithContentsOfFile:(NSString *)path;
+ (instancetype)dictionaryWithContentsOfURL:(NSURL *)url;
+ (instancetype)dictionaryWithContentsOfURL:(NSURL *)url error:(NSError **)error;
- (instancetype)initWithContentsOfFile:(NSString *)path;
- (instancetype)initWithContentsOfURL:(NSURL *)url;
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile;
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically;
- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error;
@end

#endif
