/* Quasar SDK: NSOrderedSet and NSMutableOrderedSet (docs/FOUNDATION.md
 * F1). Written for Quasar from Apple's public documentation of
 * Foundation; not an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSORDEREDSET_H
#define QUASAR_NSORDEREDSET_H

#include <Foundation/NSEnumerator.h>

@class NSArray, NSSet, NSString;

@interface NSOrderedSet : NSObject <NSFastEnumeration>
+ (instancetype)orderedSet;
+ (instancetype)orderedSetWithObject:(id)object;
+ (instancetype)orderedSetWithObjects:(const id[])objects count:(NSUInteger)cnt;
+ (instancetype)orderedSetWithArray:(NSArray *)array;
+ (instancetype)orderedSetWithSet:(NSSet *)set;
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)set;
- (instancetype)init;
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)cnt;
- (instancetype)initWithArray:(NSArray *)array;
- (instancetype)initWithSet:(NSSet *)set;
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set;
@property (readonly) NSUInteger count;
- (id)objectAtIndex:(NSUInteger)idx;
- (id)objectAtIndexedSubscript:(NSUInteger)idx;
- (NSUInteger)indexOfObject:(id)object;
- (BOOL)containsObject:(id)object;
@property (readonly) id firstObject;
@property (readonly) id lastObject;
@property (readonly, strong) NSArray *array;
@property (readonly, strong) NSSet *set;
- (NSEnumerator *)objectEnumerator;
- (NSEnumerator *)reverseObjectEnumerator;
- (BOOL)isEqualToOrderedSet:(NSOrderedSet *)other;
- (void)enumerateObjectsUsingBlock:(void (^)(id obj, NSUInteger idx, BOOL *stop))block;
- (id)copyWithZone:(NSZone *)zone;
- (id)mutableCopyWithZone:(NSZone *)zone;
@end

@interface NSMutableOrderedSet : NSOrderedSet
+ (instancetype)orderedSetWithCapacity:(NSUInteger)numItems;
- (instancetype)initWithCapacity:(NSUInteger)numItems;
- (void)addObject:(id)object;
- (void)addObjectsFromArray:(NSArray *)array;
- (void)insertObject:(id)object atIndex:(NSUInteger)idx;
- (void)removeObject:(id)object;
- (void)removeObjectAtIndex:(NSUInteger)idx;
- (void)removeAllObjects;
- (void)replaceObjectAtIndex:(NSUInteger)idx withObject:(id)object;
- (void)setObject:(id)obj atIndexedSubscript:(NSUInteger)idx;
- (void)exchangeObjectAtIndex:(NSUInteger)idx1 withObjectAtIndex:(NSUInteger)idx2;
@end

#endif
