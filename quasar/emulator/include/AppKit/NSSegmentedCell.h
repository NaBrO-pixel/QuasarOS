/* Quasar SDK: NSSegmentedCell (docs/FRAMEWORKS.md §7e, APPKIT.md A13c):
 * the cell of a segmented control, keeping its segments and tracking
 * mode; NSSegmentedControl's segment methods are its cell's. Drawing is
 * the control's (the cell drawing methods are not provided). Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSSEGMENTEDCELL_H
#define QUASAR_NSSEGMENTEDCELL_H

#include <AppKit/NSCell.h>

@class NSImage;

typedef NS_ENUM(NSUInteger, NSSegmentSwitchTracking) {
    NSSegmentSwitchTrackingSelectOne = 0,
    NSSegmentSwitchTrackingSelectAny = 1,
    NSSegmentSwitchTrackingMomentary = 2
};

@interface NSSegmentedCell : NSActionCell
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
@end

#endif
