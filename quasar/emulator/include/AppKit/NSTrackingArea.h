/* Quasar SDK: NSTrackingArea (docs/FRAMEWORKS.md §7c): entered, exited,
 * moved and cursor-update events for a rectangle of a view.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSTRACKINGAREA_H
#define QUASAR_NSTRACKINGAREA_H

#include <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, NSTrackingAreaOptions) {
    NSTrackingMouseEnteredAndExited = 0x01,
    NSTrackingMouseMoved = 0x02,
    NSTrackingCursorUpdate = 0x04,
    NSTrackingActiveWhenFirstResponder = 0x10,
    NSTrackingActiveInKeyWindow = 0x20,
    NSTrackingActiveInActiveApp = 0x40,
    NSTrackingActiveAlways = 0x80,
    NSTrackingAssumeInside = 0x100,
    NSTrackingInVisibleRect = 0x200,
    NSTrackingEnabledDuringMouseDrag = 0x400
};

@interface NSTrackingArea : NSObject
/* NSInvalidArgumentException when the options name no NSTrackingActive... kind. */
- (instancetype)initWithRect:(NSRect)rect options:(NSTrackingAreaOptions)options owner:(id)owner userInfo:(NSDictionary *)userInfo;
@property (readonly) NSRect rect;
@property (readonly) NSTrackingAreaOptions options;
@property (readonly, weak) id owner;
@property (readonly, copy) NSDictionary *userInfo;
@end

#endif
