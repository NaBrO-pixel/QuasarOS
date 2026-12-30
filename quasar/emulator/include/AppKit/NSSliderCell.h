/* Quasar SDK: NSSliderCell (docs/FRAMEWORKS.md §7e, APPKIT.md A13c): the
 * cell of a slider, keeping its value range, tick marks, alternate
 * increment and orientation; NSSlider's accessors are its cell's. Drawing
 * is the slider's (the cell drawing methods are not provided). Written
 * for Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSSLIDERCELL_H
#define QUASAR_NSSLIDERCELL_H

#include <AppKit/NSCell.h>

@interface NSSliderCell : NSActionCell
@property double minValue;
@property double maxValue;
@property double altIncrementValue;
@property NSInteger numberOfTickMarks;
@property BOOL allowsTickMarkValuesOnly;
- (double)tickMarkValueAtIndex:(NSInteger)index;
- (double)closestTickMarkValueToValue:(double)value;
@property (getter=isVertical) BOOL vertical;
@end

#endif
