/* Quasar SDK: NSScreen (docs/FRAMEWORKS.md §7c): one offscreen screen,
 * QUASAR_SCREEN=WxH points (1440x900 by default), scale factor 1, a
 * 24-point menu bar.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSSCREEN_H
#define QUASAR_NSSCREEN_H

#include <Foundation/Foundation.h>
#include <AppKit/NSGraphics.h>

@interface NSScreen : NSObject
@property (class, readonly, strong) NSScreen *mainScreen;
@property (class, readonly, strong) NSScreen *deepestScreen;
@property (class, readonly, copy) NSArray *screens;
@property (readonly) NSRect frame;
@property (readonly) NSRect visibleFrame;
@property (readonly) CGFloat backingScaleFactor;
@property (readonly, copy) NSString *localizedName;
@property (readonly) NSWindowDepth depth;
@property (readonly, copy) NSDictionary *deviceDescription;
@end

#endif
