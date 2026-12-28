/* Quasar SDK: NSView (docs/FRAMEWORKS.md §7c): the view hierarchy,
 * frame and bounds (with rotation and scaling), flipped coordinates,
 * conversion, autoresizing, invalidation and drawing into the window's
 * offscreen backing store, hit testing, and caching a view's drawing in
 * a bitmap. No layers (wantsLayer is recorded) and no Auto Layout.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSVIEW_H
#define QUASAR_NSVIEW_H

#include <AppKit/NSResponder.h>
#include <AppKit/NSGraphics.h>

@class NSMenu, NSWindow, NSAppearance, NSBitmapImageRep, NSScrollView, NSTrackingArea, NSCursor;

typedef NS_OPTIONS(NSUInteger, NSAutoresizingMaskOptions) {
    NSViewNotSizable = 0,
    NSViewMinXMargin = 1,
    NSViewWidthSizable = 2,
    NSViewMaxXMargin = 4,
    NSViewMinYMargin = 8,
    NSViewHeightSizable = 16,
    NSViewMaxYMargin = 32
};

typedef NS_ENUM(NSInteger, NSWindowOrderingMode) {
    NSWindowAbove = 1,
    NSWindowBelow = -1,
    NSWindowOut = 0
};

typedef NS_ENUM(NSUInteger, NSFocusRingType) {
    NSFocusRingTypeDefault = 0,
    NSFocusRingTypeNone = 1,
    NSFocusRingTypeExterior = 2
};

typedef NS_OPTIONS(unsigned long long, NSAlignmentOptions) {
    NSAlignAllEdgesInward = 0x0f,
    NSAlignAllEdgesOutward = 0x0f00,
    NSAlignAllEdgesNearest = 0x0f0000
};

@class NSCoder;

@interface NSView : NSResponder
/* Decoding from a nib or a keyed archive (APPKIT.md A9c2, NIBS.md §9);
 * encoding is not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
- (instancetype)initWithFrame:(NSRect)frameRect;
@property NSRect frame;
@property NSRect bounds;
- (void)setFrameOrigin:(NSPoint)newOrigin;
- (void)setFrameSize:(NSSize)newSize;
- (void)setBoundsOrigin:(NSPoint)newOrigin;
- (void)setBoundsSize:(NSSize)newSize;
- (void)translateOriginToPoint:(NSPoint)translation;
- (void)scaleUnitSquareToSize:(NSSize)newUnitSize;
@property CGFloat boundsRotation;
- (void)rotateByAngle:(CGFloat)angle;
@property (readonly) CGFloat frameRotation;
@property (readonly, getter=isFlipped) BOOL flipped;

- (NSPoint)convertPoint:(NSPoint)point fromView:(NSView *)view;
- (NSPoint)convertPoint:(NSPoint)point toView:(NSView *)view;
- (NSRect)convertRect:(NSRect)rect fromView:(NSView *)view;
- (NSRect)convertRect:(NSRect)rect toView:(NSView *)view;
- (NSSize)convertSize:(NSSize)size fromView:(NSView *)view;
- (NSSize)convertSize:(NSSize)size toView:(NSView *)view;
- (NSRect)convertRectToBacking:(NSRect)rect;
- (NSRect)convertRectFromBacking:(NSRect)rect;
- (NSPoint)convertPointToBacking:(NSPoint)point;
- (NSPoint)convertPointFromBacking:(NSPoint)point;
- (NSRect)backingAlignedRect:(NSRect)rect options:(NSAlignmentOptions)options;

@property NSAutoresizingMaskOptions autoresizingMask;
@property BOOL autoresizesSubviews;
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize;
- (void)resizeWithOldSuperviewSize:(NSSize)oldSize;

@property (readonly, assign) NSView *superview;
@property (readonly, assign) NSWindow *window;
@property (copy) NSArray *subviews;
- (void)addSubview:(NSView *)view;
- (void)addSubview:(NSView *)view positioned:(NSWindowOrderingMode)place relativeTo:(NSView *)otherView;
- (void)removeFromSuperview;
- (void)replaceSubview:(NSView *)oldView with:(NSView *)newView;
- (BOOL)isDescendantOf:(NSView *)view;
- (NSView *)ancestorSharedWithView:(NSView *)view;
@property (readonly) NSInteger tag;
- (__kindof NSView *)viewWithTag:(NSInteger)tag;
- (void)viewWillMoveToSuperview:(NSView *)newSuperview;
- (void)viewDidMoveToSuperview;
- (void)viewWillMoveToWindow:(NSWindow *)newWindow;
- (void)viewDidMoveToWindow;
- (void)didAddSubview:(NSView *)subview;
- (void)willRemoveSubview:(NSView *)subview;
- (void)updateTrackingAreas;

@property (getter=isHidden) BOOL hidden;
@property (readonly, getter=isHiddenOrHasHiddenAncestor) BOOL hiddenOrHasHiddenAncestor;
@property CGFloat alphaValue;
@property (readonly) NSRect visibleRect;
@property (readonly, getter=isOpaque) BOOL opaque;

@property BOOL needsDisplay;
- (void)setNeedsDisplayInRect:(NSRect)invalidRect;
- (void)display;
- (void)displayRect:(NSRect)rect;
- (void)displayIfNeeded;
- (void)drawRect:(NSRect)dirtyRect;
- (void)lockFocus;
- (void)unlockFocus;
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)rect;
- (void)cacheDisplayInRect:(NSRect)rect toBitmapImageRep:(NSBitmapImageRep *)bitmapImageRep;

- (NSView *)hitTest:(NSPoint)point;
- (BOOL)mouse:(NSPoint)point inRect:(NSRect)rect;
- (BOOL)acceptsFirstMouse:(NSEvent *)event;
@property (readonly) BOOL mouseDownCanMoveWindow;
@property (readonly) BOOL needsPanelToBecomeKey;
@property (readonly) BOOL inLiveResize;

@property (copy) NSString *identifier;
@property (copy) NSString *toolTip;
@property (strong) NSAppearance *appearance;
@property (readonly, strong) NSAppearance *effectiveAppearance;
@property BOOL wantsLayer;
@property BOOL clipsToBounds;
@property (readonly) NSScrollView *enclosingScrollView;
/* Scrolling and change notifications (docs/FRAMEWORKS.md §7f). */
- (void)scrollPoint:(NSPoint)point;
- (BOOL)scrollRectToVisible:(NSRect)rect;
@property BOOL postsFrameChangedNotifications;
@property BOOL postsBoundsChangedNotifications;

- (void)addTrackingArea:(NSTrackingArea *)trackingArea;
- (void)removeTrackingArea:(NSTrackingArea *)trackingArea;
@property (readonly, copy) NSArray *trackingAreas;
- (void)addCursorRect:(NSRect)rect cursor:(NSCursor *)object;
- (void)removeCursorRect:(NSRect)rect cursor:(NSCursor *)object;
- (void)discardCursorRects;
- (void)resetCursorRects;
- (BOOL)performKeyEquivalent:(NSEvent *)event;

/* The context menu: menuForEvent: returns menu; a right mouse down
 * shows it (docs/FRAMEWORKS.md §7e). */
@property (strong) NSMenu *menu;
- (NSMenu *)menuForEvent:(NSEvent *)event;

/* The key view loop: set links, else by position (docs/FRAMEWORKS.md §7e). */
@property (assign) NSView *nextKeyView;
@property (readonly, assign) NSView *previousKeyView;
@property (readonly, assign) NSView *nextValidKeyView;
@property (readonly, assign) NSView *previousValidKeyView;
@property (readonly) BOOL canBecomeKeyView;
@property NSFocusRingType focusRingType;
@end

extern NSNotificationName const NSViewFrameDidChangeNotification;
extern NSNotificationName const NSViewBoundsDidChangeNotification;

#endif
