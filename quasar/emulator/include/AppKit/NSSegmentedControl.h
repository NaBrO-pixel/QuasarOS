/* Quasar SDK: NSSegmentedControl (docs/FRAMEWORKS.md §7e). Its cell is an
 * NSActionCell (no NSSegmentedCell). Written for Quasar from Apple's
 * public documentation; not an Apple header. */
#ifndef QUASAR_NSSEGMENTEDCONTROL_H
#define QUASAR_NSSEGMENTEDCONTROL_H

#include <AppKit/NSControl.h>

typedef NS_ENUM(NSUInteger, NSSegmentSwitchTracking) {
    NSSegmentSwitchTrackingSelectOne = 0,
    NSSegmentSwitchTrackingSelectAny = 1,
    NSSegmentSwitchTrackingMomentary = 2
};

typedef NS_ENUM(NSInteger, NSSegmentStyle) {
    NSSegmentStyleAutomatic = 0,
    NSSegmentStyleRounded = 1,
    NSSegmentStyleRoundRect = 3,
    NSSegmentStyleTexturedSquare = 4,
    NSSegmentStyleSmallSquare = 6,
    NSSegmentStyleSeparated = 8,
    NSSegmentStyleTexturedRounded = 2,
    NSSegmentStyleCapsule = 5
};

@interface NSSegmentedControl : NSControl
+ (instancetype)segmentedControlWithLabels:(NSArray *)labels trackingMode:(NSSegmentSwitchTracking)trackingMode target:(id)target action:(SEL)action;
+ (instancetype)segmentedControlWithImages:(NSArray *)images trackingMode:(NSSegmentSwitchTracking)trackingMode target:(id)target action:(SEL)action;
@property NSInteger segmentCount;
@property NSInteger selectedSegment;
- (BOOL)selectSegmentWithTag:(NSInteger)tag;
- (void)setLabel:(NSString *)label forSegment:(NSInteger)segment;
- (NSString *)labelForSegment:(NSInteger)segment;
- (void)setImage:(NSImage *)image forSegment:(NSInteger)segment;
- (NSImage *)imageForSegment:(NSInteger)segment;
- (void)setWidth:(CGFloat)width forSegment:(NSInteger)segment;
- (CGFloat)widthForSegment:(NSInteger)segment;
- (void)setEnabled:(BOOL)enabled forSegment:(NSInteger)segment;
- (BOOL)isEnabledForSegment:(NSInteger)segment;
- (void)setSelected:(BOOL)selected forSegment:(NSInteger)segment;
- (BOOL)isSelectedForSegment:(NSInteger)segment;
- (void)setTag:(NSInteger)tag forSegment:(NSInteger)segment;
- (NSInteger)tagForSegment:(NSInteger)segment;
@property NSSegmentSwitchTracking trackingMode;
@property NSSegmentStyle segmentStyle;
@end

#endif
