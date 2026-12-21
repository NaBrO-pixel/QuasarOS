/* Quasar SDK: NSComparisonPredicate (docs/FOUNDATION.md F6c). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSCOMPARISONPREDICATE_H
#define QUASAR_NSCOMPARISONPREDICATE_H

#include <Foundation/NSPredicate.h>
#include <Foundation/NSExpression.h>

typedef NSUInteger NSComparisonPredicateOptions;
enum {
    NSCaseInsensitivePredicateOption = 0x01,
    NSDiacriticInsensitivePredicateOption = 0x02,
    NSNormalizedPredicateOption = 0x04
};
typedef NSUInteger NSComparisonPredicateModifier;
enum {
    NSDirectPredicateModifier = 0,
    NSAllPredicateModifier = 1,
    NSAnyPredicateModifier = 2
};
/* NSMatchesPredicateOperatorType is refused until NSRegularExpression
 * (planned, F7); NSCustomSelectorPredicateOperatorType is planned. */
typedef NSUInteger NSPredicateOperatorType;
enum {
    NSLessThanPredicateOperatorType = 0,
    NSLessThanOrEqualToPredicateOperatorType = 1,
    NSGreaterThanPredicateOperatorType = 2,
    NSGreaterThanOrEqualToPredicateOperatorType = 3,
    NSEqualToPredicateOperatorType = 4,
    NSNotEqualToPredicateOperatorType = 5,
    NSMatchesPredicateOperatorType = 6,
    NSLikePredicateOperatorType = 7,
    NSBeginsWithPredicateOperatorType = 8,
    NSEndsWithPredicateOperatorType = 9,
    NSInPredicateOperatorType = 10,
    NSContainsPredicateOperatorType = 99,
    NSBetweenPredicateOperatorType = 100
};

@interface NSComparisonPredicate : NSPredicate
+ (NSPredicate *)predicateWithLeftExpression:(NSExpression *)lhs rightExpression:(NSExpression *)rhs modifier:(NSComparisonPredicateModifier)modifier type:(NSPredicateOperatorType)type options:(NSComparisonPredicateOptions)options;
@property (readonly) NSPredicateOperatorType predicateOperatorType;
@property (readonly) NSComparisonPredicateModifier comparisonPredicateModifier;
@property (readonly, retain) NSExpression *leftExpression;
@property (readonly, retain) NSExpression *rightExpression;
@property (readonly) NSComparisonPredicateOptions options;
@end

#endif
