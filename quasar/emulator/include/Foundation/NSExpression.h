/* Quasar SDK: NSExpression (docs/FOUNDATION.md F6c). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements. */
#ifndef QUASAR_NSEXPRESSION_H
#define QUASAR_NSEXPRESSION_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSDictionary.h>

typedef NSUInteger NSExpressionType;
enum {
    NSConstantValueExpressionType = 0,
    NSEvaluatedObjectExpressionType = 1,
    NSVariableExpressionType = 2,
    NSKeyPathExpressionType = 3,
    NSFunctionExpressionType = 4,
    NSAggregateExpressionType = 14
};

/* Planned: expressionWithFormat:, expressionForFunction:arguments:, the
 * set, subquery, conditional and block expressions. */
@interface NSExpression : NSObject
+ (NSExpression *)expressionForConstantValue:(id)obj;
+ (NSExpression *)expressionForEvaluatedObject;
+ (NSExpression *)expressionForVariable:(NSString *)string;
+ (NSExpression *)expressionForKeyPath:(NSString *)keyPath;
+ (NSExpression *)expressionForAggregate:(NSArray *)subexpressions;
@property (readonly) NSExpressionType expressionType;
@property (readonly, retain) id constantValue;
@property (readonly, copy) NSString *keyPath;
@property (readonly, copy) NSString *variable;
@property (readonly, retain) id collection;
- (id)expressionValueWithObject:(id)object context:(NSMutableDictionary *)context;
@end

#endif
