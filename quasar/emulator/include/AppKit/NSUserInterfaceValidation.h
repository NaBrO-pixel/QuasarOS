/* Quasar SDK: NSValidatedUserInterfaceItem, NSUserInterfaceValidations
 * (docs/FRAMEWORKS.md §7e). Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSUSERINTERFACEVALIDATION_H
#define QUASAR_NSUSERINTERFACEVALIDATION_H

#include <Foundation/Foundation.h>

@protocol NSValidatedUserInterfaceItem
@property (readonly) SEL action;
@property (readonly) NSInteger tag;
@end

@protocol NSUserInterfaceValidations
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item;
@end

#endif
