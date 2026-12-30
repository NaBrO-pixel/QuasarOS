/* Quasar SDK: NSSlider (docs/FRAMEWORKS.md §7e). Its cell is an
 * NSSliderCell (A13c), whose accessors these are. Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSSLIDER_H
#define QUASAR_NSSLIDER_H

#include <AppKit/NSControl.h>
#include <AppKit/NSSliderCell.h>

@interface NSSlider : NSControl
+ (instancetype)sliderWithTarget:(id)target action:(SEL)action;
+ (instancetype)sliderWithValue:(double)value minValue:(double)minValue maxValue:(double)maxValue target:(id)target action:(SEL)action;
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
