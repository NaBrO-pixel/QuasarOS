/* Quasar SDK: Cocoa bindings (docs/APPKIT.md A11a). Written for Quasar
 * from Apple's public documentation; not an Apple header. Declares only
 * what Quasar implements; the bindings each class provides are listed in
 * docs/APPKIT.md (A11). */
#ifndef QUASAR_NSKEYVALUEBINDING_H
#define QUASAR_NSKEYVALUEBINDING_H

#include <Foundation/Foundation.h>

typedef NSString *NSBindingName;
typedef NSString *NSBindingOption;
typedef NSString *NSBindingInfoKey;

/* The markers controllers answer for their selection. */
extern id NSNoSelectionMarker;
extern id NSMultipleValuesMarker;
extern id NSNotApplicableMarker;
extern BOOL NSIsControllerMarker(id object);

extern NSBindingInfoKey const NSObservedObjectKey;
extern NSBindingInfoKey const NSObservedKeyPathKey;
extern NSBindingInfoKey const NSOptionsKey;

extern NSBindingName const NSValueBinding;
extern NSBindingName const NSHiddenBinding;
extern NSBindingName const NSEnabledBinding;
extern NSBindingName const NSEditableBinding;
extern NSBindingName const NSTitleBinding;
extern NSBindingName const NSToolTipBinding;
extern NSBindingName const NSMaxValueBinding;
extern NSBindingName const NSMinValueBinding;
/* A11c: controllers' content, tables' content and selection. */
extern NSBindingName const NSContentBinding;
extern NSBindingName const NSContentArrayBinding;
extern NSBindingName const NSContentObjectBinding;
extern NSBindingName const NSSelectionIndexesBinding;
/* A12c: a search field's predicate (needs NSPredicateFormatBindingOption,
 * with $value for the search string; NSDisplayNameBindingOption is kept). */
extern NSBindingName const NSPredicateBinding;

extern NSBindingOption const NSAllowsEditingMultipleValuesSelectionBindingOption;
extern NSBindingOption const NSConditionallySetsEditableBindingOption;
extern NSBindingOption const NSConditionallySetsEnabledBindingOption;
extern NSBindingOption const NSContinuouslyUpdatesValueBindingOption;
extern NSBindingOption const NSMultipleValuesPlaceholderBindingOption;
extern NSBindingOption const NSNoSelectionPlaceholderBindingOption;
extern NSBindingOption const NSNotApplicablePlaceholderBindingOption;
extern NSBindingOption const NSNullPlaceholderBindingOption;
extern NSBindingOption const NSRaisesForNotApplicableKeysBindingOption;
extern NSBindingOption const NSValidatesImmediatelyBindingOption;
extern NSBindingOption const NSValueTransformerNameBindingOption;
extern NSBindingOption const NSValueTransformerBindingOption;
extern NSBindingOption const NSPredicateFormatBindingOption;
extern NSBindingOption const NSDisplayNameBindingOption;

@interface NSObject (NSKeyValueBindingCreation)
+ (void)exposeBinding:(NSBindingName)binding;
@property (readonly, copy) NSArray *exposedBindings;
- (Class)valueClassForBinding:(NSBindingName)binding;
/* Raises NSInvalidArgumentException for a nil name, object or key path,
 * and for a value transformer name with no transformer. */
- (void)bind:(NSBindingName)binding toObject:(id)observable withKeyPath:(NSString *)keyPath
     options:(NSDictionary *)options;
- (void)unbind:(NSBindingName)binding;
- (NSDictionary *)infoForBinding:(NSBindingName)binding;
@end

#endif
