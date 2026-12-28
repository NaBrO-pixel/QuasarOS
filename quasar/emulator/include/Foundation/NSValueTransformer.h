/* Quasar SDK: value transformers (docs/APPKIT.md A11a). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSVALUETRANSFORMER_H
#define QUASAR_NSVALUETRANSFORMER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSArray.h>

typedef NSString *NSValueTransformerName;

/* NSNegateBoolean (reversible), NSIsNil and NSIsNotNil (not reversible),
 * NSKeyedUnarchiveFromData (NSKeyedArchiver data to the object and back).
 * NSUnarchiveFromData and NSSecureUnarchiveFromData are not provided. */
extern NSValueTransformerName const NSNegateBooleanTransformerName;
extern NSValueTransformerName const NSIsNilTransformerName;
extern NSValueTransformerName const NSIsNotNilTransformerName;
extern NSValueTransformerName const NSKeyedUnarchiveFromDataTransformerName;

@interface NSValueTransformer : NSObject
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSValueTransformerName)name;
/* A name that is not registered: an instance of the NSValueTransformer
 * subclass of that name, made and registered; nil when there is none. */
+ (NSValueTransformer *)valueTransformerForName:(NSValueTransformerName)name;
+ (NSArray *)valueTransformerNames;
+ (Class)transformedValueClass;
+ (BOOL)allowsReverseTransformation;
- (id)transformedValue:(id)value;
/* Raises NSInvalidArgumentException when the class does not allow it. */
- (id)reverseTransformedValue:(id)value;
@end

#endif
