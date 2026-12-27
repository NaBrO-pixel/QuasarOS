/* Quasar SDK: NSButtonCell (docs/FRAMEWORKS.md §7e). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSBUTTONCELL_H
#define QUASAR_NSBUTTONCELL_H

#include <AppKit/NSCell.h>
#include <AppKit/NSEvent.h>

typedef NS_ENUM(NSUInteger, NSButtonType) {
    NSButtonTypeMomentaryLight = 0,
    NSButtonTypePushOnPushOff = 1,
    NSButtonTypeToggle = 2,
    NSButtonTypeSwitch = 3,
    NSButtonTypeRadio = 4,
    NSButtonTypeMomentaryChange = 5,
    NSButtonTypeOnOff = 6,
    NSButtonTypeMomentaryPushIn = 7,
    NSButtonTypeAccelerator = 8,
    NSButtonTypeMultiLevelAccelerator = 9
};

typedef NS_ENUM(NSUInteger, NSBezelStyle) {
    NSBezelStylePush = 1,
    NSBezelStyleRounded = 1,
    NSBezelStyleRegularSquare = 2,
    NSBezelStyleSmallSquare = 10,
    NSBezelStyleRoundRect = 12,
    NSBezelStyleRecessed = 13,
    NSBezelStyleInline = 15
};

typedef NS_ENUM(NSUInteger, NSCellImagePosition) {
    NSNoImage = 0,
    NSImageOnly = 1,
    NSImageLeft = 2,
    NSImageRight = 3,
    NSImageBelow = 4,
    NSImageAbove = 5,
    NSImageOverlaps = 6,
    NSImageLeading = 7,
    NSImageTrailing = 8
};

@interface NSButtonCell : NSActionCell
- (void)setButtonType:(NSButtonType)type;
@property (copy) NSString *alternateTitle;
@property (copy) NSString *keyEquivalent;
@property NSEventModifierFlags keyEquivalentModifierMask;
@property NSBezelStyle bezelStyle;
@property NSCellImagePosition imagePosition;
@end

#endif
