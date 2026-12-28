/* Quasar SDK: NSUserDefaultsController (docs/APPKIT.md A11b). Written for
 * Quasar from Apple's public documentation; not an Apple header. Declares
 * only what Quasar implements. */
#ifndef QUASAR_NSUSERDEFAULTSCONTROLLER_H
#define QUASAR_NSUSERDEFAULTSCONTROLLER_H

#include <AppKit/NSController.h>

@interface NSUserDefaultsController : NSController
@property (class, readonly, strong) NSUserDefaultsController *sharedUserDefaultsController;
/* nil defaults: the standard user defaults. */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults initialValues:(NSDictionary *)initialValues;
@property (readonly, strong) NSUserDefaults *defaults;
/* The values shown for keys the defaults do not have. */
@property (copy) NSDictionary *initialValues;
@property BOOL appliesImmediately;
@property (readonly) BOOL hasUnappliedChanges;
/* Key-value coding and observing compliant: the defaults' values, the
 * unapplied changes and the initial values. */
@property (readonly, strong) id values;
- (void)revert:(id)sender;
- (void)revertToInitialValues:(id)sender;
- (void)save:(id)sender;
@end

#endif
