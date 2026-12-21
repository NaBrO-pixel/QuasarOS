/* Quasar SDK: NSCompoundPredicate (docs/FOUNDATION.md F6c). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSCOMPOUNDPREDICATE_H
#define QUASAR_NSCOMPOUNDPREDICATE_H

#include <Foundation/NSPredicate.h>

typedef NSUInteger NSCompoundPredicateType;
enum {
    NSNotPredicateType = 0,
    NSAndPredicateType = 1,
    NSOrPredicateType = 2
};

@interface NSCompoundPredicate : NSPredicate
- (instancetype)initWithType:(NSCompoundPredicateType)type subpredicates:(NSArray *)subpredicates;
@property (readonly) NSCompoundPredicateType compoundPredicateType;
@property (readonly, copy) NSArray *subpredicates;
+ (NSCompoundPredicate *)andPredicateWithSubpredicates:(NSArray *)subpredicates;
+ (NSCompoundPredicate *)orPredicateWithSubpredicates:(NSArray *)subpredicates;
+ (NSCompoundPredicate *)notPredicateWithSubpredicate:(NSPredicate *)predicate;
@end

#endif
