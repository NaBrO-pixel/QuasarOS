/* Quasar SDK: NSSet, NSMutableSet and NSCountedSet (docs/FOUNDATION.md
 * F1). Written for Quasar from Apple's public documentation of
 * Foundation; not an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSSET_H
#define QUASAR_NSSET_H

#include <Foundation/NSEnumerator.h>

@class NSArray;

@interface NSSet : NSObject <NSFastEnumeration>
+ (instancetype)set;
+ (instancetype)setWithObject:(id)object;
+ (instancetype)setWithObjects:(const id[])objects count:(NSUInteger)cnt;
+ (instancetype)setWithObjects:(id)firstObj, ... __attribute__((sentinel));
+ (instancetype)setWithArray:(NSArray *)array;
+ (instancetype)setWithSet:(NSSet *)set;
- (instancetype)init;
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)cnt;
- (instancetype)initWithObjects:(id)firstObj, ... __attribute__((sentinel));
- (instancetype)initWithArray:(NSArray *)array;
- (instancetype)initWithSet:(NSSet *)set;
@property (readonly) NSUInteger count;
- (id)member:(id)object;
- (BOOL)containsObject:(id)anObject;
- (id)anyObject;
@property (readonly, copy) NSArray *allObjects;
- (NSEnumerator *)objectEnumerator;
- (BOOL)isEqualToSet:(NSSet *)otherSet;
- (BOOL)isSubsetOfSet:(NSSet *)otherSet;
- (BOOL)intersectsSet:(NSSet *)otherSet;
- (NSSet *)setByAddingObject:(id)anObject;
- (NSSet *)setByAddingObjectsFromSet:(NSSet *)other;
- (NSSet *)setByAddingObjectsFromArray:(NSArray *)other;
- (void)enumerateObjectsUsingBlock:(void (^)(id obj, BOOL *stop))block;
- (NSSet *)objectsPassingTest:(BOOL (^)(id obj, BOOL *stop))predicate;
- (void)makeObjectsPerformSelector:(SEL)aSelector;
- (id)copyWithZone:(NSZone *)zone;
- (id)mutableCopyWithZone:(NSZone *)zone;
@end

@interface NSMutableSet : NSSet
+ (instancetype)setWithCapacity:(NSUInteger)numItems;
- (instancetype)initWithCapacity:(NSUInteger)numItems;
- (void)addObject:(id)object;
- (void)removeObject:(id)object;
- (void)removeAllObjects;
- (void)addObjectsFromArray:(NSArray *)array;
- (void)unionSet:(NSSet *)otherSet;
- (void)minusSet:(NSSet *)otherSet;
- (void)intersectSet:(NSSet *)otherSet;
- (void)setSet:(NSSet *)otherSet;
@end

@interface NSCountedSet : NSMutableSet
- (NSUInteger)countForObject:(id)object;
@end

#endif
