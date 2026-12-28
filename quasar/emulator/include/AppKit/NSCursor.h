/* Quasar SDK: NSCursor (docs/FRAMEWORKS.md §7c): offscreen there is no
 * pointer to show; the current cursor, the cursor stack and hiding are
 * kept so that programs can read them.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSCURSOR_H
#define QUASAR_NSCURSOR_H

#include <Foundation/Foundation.h>

@class NSImage, NSCoder;

@interface NSCursor : NSObject
- (instancetype)initWithImage:(NSImage *)newImage hotSpot:(NSPoint)point;
- (instancetype)initWithCoder:(NSCoder *)coder;
@property (readonly, strong) NSImage *image;
@property (readonly) NSPoint hotSpot;
@property (class, readonly, strong) NSCursor *currentCursor;
@property (class, readonly, strong) NSCursor *currentSystemCursor;
@property (class, readonly, strong) NSCursor *arrowCursor;
@property (class, readonly, strong) NSCursor *IBeamCursor;
@property (class, readonly, strong) NSCursor *pointingHandCursor;
@property (class, readonly, strong) NSCursor *crosshairCursor;
@property (class, readonly, strong) NSCursor *closedHandCursor;
@property (class, readonly, strong) NSCursor *openHandCursor;
@property (class, readonly, strong) NSCursor *resizeLeftCursor;
@property (class, readonly, strong) NSCursor *resizeRightCursor;
@property (class, readonly, strong) NSCursor *resizeLeftRightCursor;
@property (class, readonly, strong) NSCursor *resizeUpCursor;
@property (class, readonly, strong) NSCursor *resizeDownCursor;
@property (class, readonly, strong) NSCursor *resizeUpDownCursor;
@property (class, readonly, strong) NSCursor *operationNotAllowedCursor;
@property (class, readonly, strong) NSCursor *disappearingItemCursor;
- (void)set;
- (void)push;
- (void)pop;
+ (void)pop;
+ (void)hide;
+ (void)unhide;
+ (void)setHiddenUntilMouseMoves:(BOOL)flag;
@end

#endif
