/* Quasar SDK: NSProgressIndicator (docs/FRAMEWORKS.md §7e): bars and
 * spinners, drawn without animation frames. Written for Quasar from
 * Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSPROGRESSINDICATOR_H
#define QUASAR_NSPROGRESSINDICATOR_H

#include <AppKit/NSView.h>
#include <AppKit/NSCell.h>

typedef NS_ENUM(NSUInteger, NSProgressIndicatorStyle) {
    NSProgressIndicatorStyleBar = 0,
    NSProgressIndicatorStyleSpinning = 1
};

@interface NSProgressIndicator : NSView
@property double doubleValue;
@property double minValue;
@property double maxValue;
- (void)incrementBy:(double)delta;
@property (getter=isIndeterminate) BOOL indeterminate;
@property NSProgressIndicatorStyle style;
- (void)startAnimation:(id)sender;
- (void)stopAnimation:(id)sender;
@property (getter=isDisplayedWhenStopped) BOOL displayedWhenStopped;
@property NSControlSize controlSize;
- (void)sizeToFit;
/* A hint (Apple); Quasar keeps it and animates on the main thread. */
@property BOOL usesThreadedAnimation;
@end

#endif
