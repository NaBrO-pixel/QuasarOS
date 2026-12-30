/* Quasar SDK: NSStepperCell (docs/FRAMEWORKS.md §7e, APPKIT.md A13c): the
 * cell of a stepper, keeping its value range, increment, wrapping and
 * autorepeat; NSStepper's accessors are its cell's. Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSSTEPPERCELL_H
#define QUASAR_NSSTEPPERCELL_H

#include <AppKit/NSCell.h>

@interface NSStepperCell : NSActionCell
@property double minValue;
@property double maxValue;
@property double increment;
@property BOOL valueWraps;
@property BOOL autorepeat;
@end

#endif
