/* Quasar SDK: key-value coding (docs/FOUNDATION.md F6a). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSKEYVALUECODING_H
#define QUASAR_NSKEYVALUECODING_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSException.h>
#include <Foundation/NSError.h>

extern NSExceptionName const NSUndefinedKeyException;

/* NSArray and NSSet answer with the collection of their elements' values;
 * NSDictionary's valueForKey: is objectForKey:. Collection operators
 * (@count, @sum, @avg, @max, @min, @unionOfObjects,
 * @distinctUnionOfObjects, @unionOfArrays, @distinctUnionOfArrays,
 * @unionOfSets) in valueForKeyPath: on arrays and sets. */
@interface NSObject (NSKeyValueCoding)
@property (class, readonly) BOOL accessInstanceVariablesDirectly;
- (id)valueForKey:(NSString *)key;
- (void)setValue:(id)value forKey:(NSString *)key;
- (id)valueForKeyPath:(NSString *)keyPath;
- (void)setValue:(id)value forKeyPath:(NSString *)keyPath;
- (id)valueForUndefinedKey:(NSString *)key;
- (void)setValue:(id)value forUndefinedKey:(NSString *)key;
- (void)setNilValueForKey:(NSString *)key;
- (NSDictionary *)dictionaryWithValuesForKeys:(NSArray *)keys;
- (void)setValuesForKeysWithDictionary:(NSDictionary *)keyedValues;
/* validate<Key>:error: when the object has it, else YES. */
- (BOOL)validateValue:(inout id *)ioValue forKey:(NSString *)inKey error:(NSError **)outError;
- (BOOL)validateValue:(inout id *)ioValue forKeyPath:(NSString *)inKeyPath error:(NSError **)outError;
@end

#endif
