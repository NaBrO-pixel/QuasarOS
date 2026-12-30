/* Quasar SDK: NSStepper (docs/FRAMEWORKS.md §7e). Its cell is an
 * NSStepperCell (A13c), whose accessors these are. Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSSTEPPER_H
#define QUASAR_NSSTEPPER_H

#include <AppKit/NSControl.h>
#include <AppKit/NSStepperCell.h>

@interface NSStepper : NSControl
@property double minValue;
@property double maxValue;
@property double increment;
@property BOOL valueWraps;
@property BOOL autorepeat;
@end

#endif
