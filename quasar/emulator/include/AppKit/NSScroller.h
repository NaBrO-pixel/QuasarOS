/* Quasar SDK: NSScroller (docs/FRAMEWORKS.md §7f). Scrollers are legacy
 * style. Written for Quasar from Apple's public documentation; not an
 * Apple header. */
#ifndef QUASAR_NSSCROLLER_H
#define QUASAR_NSSCROLLER_H

#include <AppKit/NSControl.h>

typedef NS_ENUM(NSInteger, NSScrollerStyle) {
    NSScrollerStyleLegacy = 0,
    NSScrollerStyleOverlay = 1
};
typedef NS_ENUM(NSUInteger, NSScrollerPart) {
    NSScrollerNoPart = 0,
    NSScrollerDecrementPage = 1,
    NSScrollerKnob = 2,
    NSScrollerIncrementPage = 3,
    NSScrollerKnobSlot = 6
};
typedef NS_ENUM(NSUInteger, NSUsableScrollerParts) {
    NSNoScrollerParts = 0,
    NSAllScrollerParts = 2
};

@interface NSScroller : NSControl
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)controlSize scrollerStyle:(NSScrollerStyle)scrollerStyle;
@property (class, readonly) NSScrollerStyle preferredScrollerStyle;
@property CGFloat knobProportion;
@property double doubleValue;
@property (readonly) NSScrollerPart hitPart;
@property NSScrollerStyle scrollerStyle;
@property NSControlSize controlSize;
@property (readonly) NSUsableScrollerParts usableParts;
- (NSRect)rectForPart:(NSScrollerPart)partCode;
- (NSScrollerPart)testPart:(NSPoint)point;
@end

#endif
