/* Quasar SDK: NSWindow (docs/FRAMEWORKS.md §7c, AD-10): offscreen
 * windows. The content is drawn into a backing store the size of the
 * content area (graphicsContext); the title bar is 28 points and not
 * drawn. The window list, key and main windows, the first responder,
 * delegate notifications.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSWINDOW_H
#define QUASAR_NSWINDOW_H

#include <AppKit/NSResponder.h>
#include <AppKit/NSGraphics.h>
#include <AppKit/NSView.h>
#include <AppKit/NSEvent.h>

@class NSScreen, NSColor, NSAppearance, NSGraphicsContext, NSWindowController, NSToolbar, NSUndoManager;

typedef NS_OPTIONS(NSUInteger, NSWindowStyleMask) {
    NSWindowStyleMaskBorderless = 0,
    NSWindowStyleMaskTitled = 1 << 0,
    NSWindowStyleMaskClosable = 1 << 1,
    NSWindowStyleMaskMiniaturizable = 1 << 2,
    NSWindowStyleMaskResizable = 1 << 3,
    NSWindowStyleMaskUnifiedTitleAndToolbar = 1 << 12,
    NSWindowStyleMaskFullScreen = 1 << 14,
    NSWindowStyleMaskFullSizeContentView = 1 << 15,
    NSWindowStyleMaskUtilityWindow = 1 << 4,
    NSWindowStyleMaskDocModalWindow = 1 << 6,
    NSWindowStyleMaskNonactivatingPanel = 1 << 7,
    NSWindowStyleMaskHUDWindow = 1 << 13
};
#define NSBorderlessWindowMask NSWindowStyleMaskBorderless
#define NSTitledWindowMask NSWindowStyleMaskTitled
#define NSClosableWindowMask NSWindowStyleMaskClosable
#define NSMiniaturizableWindowMask NSWindowStyleMaskMiniaturizable
#define NSResizableWindowMask NSWindowStyleMaskResizable

typedef NS_ENUM(NSUInteger, NSBackingStoreType) {
    NSBackingStoreRetained = 0,
    NSBackingStoreNonretained = 1,
    NSBackingStoreBuffered = 2
};

typedef NSInteger NSModalResponse;
static const NSModalResponse NSModalResponseOK = 1;
static const NSModalResponse NSModalResponseCancel = 0;
static const NSModalResponse NSModalResponseStop = -1000;
static const NSModalResponse NSModalResponseAbort = -1001;
static const NSModalResponse NSModalResponseContinue = -1002;

typedef NSInteger NSWindowLevel;
#define NSNormalWindowLevel 0
#define NSFloatingWindowLevel 3
#define NSModalPanelWindowLevel 8
#define NSMainMenuWindowLevel 24
#define NSStatusWindowLevel 25
#define NSPopUpMenuWindowLevel 101
#define NSScreenSaverWindowLevel 1000

typedef NS_OPTIONS(NSUInteger, NSWindowCollectionBehavior) {
    NSWindowCollectionBehaviorDefault = 0,
    NSWindowCollectionBehaviorCanJoinAllSpaces = 1 << 0,
    NSWindowCollectionBehaviorMoveToActiveSpace = 1 << 1,
    NSWindowCollectionBehaviorFullScreenPrimary = 1 << 7,
    NSWindowCollectionBehaviorFullScreenAuxiliary = 1 << 8
};

typedef NS_OPTIONS(NSUInteger, NSWindowNumberListOptions) {
    NSWindowNumberListAllApplications = 1 << 0,
    NSWindowNumberListAllSpaces = 1 << 4
};

extern NSNotificationName const NSWindowDidBecomeKeyNotification;
extern NSNotificationName const NSWindowDidResignKeyNotification;
extern NSNotificationName const NSWindowDidBecomeMainNotification;
extern NSNotificationName const NSWindowDidResignMainNotification;
extern NSNotificationName const NSWindowWillCloseNotification;
extern NSNotificationName const NSWindowDidResizeNotification;
extern NSNotificationName const NSWindowDidMoveNotification;
extern NSNotificationName const NSWindowDidMiniaturizeNotification;
extern NSNotificationName const NSWindowDidDeminiaturizeNotification;
extern NSNotificationName const NSWindowWillEnterFullScreenNotification;
extern NSNotificationName const NSWindowDidEnterFullScreenNotification;
extern NSNotificationName const NSWindowWillExitFullScreenNotification;
extern NSNotificationName const NSWindowDidExitFullScreenNotification;
extern NSNotificationName const NSWindowWillBeginSheetNotification;
extern NSNotificationName const NSWindowDidEndSheetNotification;

@class NSWindow;
@protocol NSWindowDelegate <NSObject>
@optional
- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window;
- (BOOL)windowShouldClose:(NSWindow *)sender;
- (NSSize)windowWillResize:(NSWindow *)sender toSize:(NSSize)frameSize;
- (void)windowDidBecomeKey:(NSNotification *)notification;
- (void)windowDidResignKey:(NSNotification *)notification;
- (void)windowDidBecomeMain:(NSNotification *)notification;
- (void)windowDidResignMain:(NSNotification *)notification;
- (void)windowWillClose:(NSNotification *)notification;
- (void)windowDidResize:(NSNotification *)notification;
- (void)windowDidMove:(NSNotification *)notification;
- (void)windowDidMiniaturize:(NSNotification *)notification;
- (void)windowDidDeminiaturize:(NSNotification *)notification;
- (void)windowWillEnterFullScreen:(NSNotification *)notification;
- (void)windowDidEnterFullScreen:(NSNotification *)notification;
- (void)windowWillExitFullScreen:(NSNotification *)notification;
- (void)windowDidExitFullScreen:(NSNotification *)notification;
- (void)windowWillBeginSheet:(NSNotification *)notification;
- (void)windowDidEndSheet:(NSNotification *)notification;
@end

@interface NSWindow : NSResponder
- (instancetype)initWithContentRect:(NSRect)contentRect styleMask:(NSWindowStyleMask)style backing:(NSBackingStoreType)backingStoreType defer:(BOOL)flag;
- (instancetype)initWithContentRect:(NSRect)contentRect styleMask:(NSWindowStyleMask)style backing:(NSBackingStoreType)backingStoreType defer:(BOOL)flag screen:(NSScreen *)screen;
+ (NSRect)frameRectForContentRect:(NSRect)cRect styleMask:(NSWindowStyleMask)style;
+ (NSRect)contentRectForFrameRect:(NSRect)fRect styleMask:(NSWindowStyleMask)style;
+ (NSArray *)windowNumbersWithOptions:(NSWindowNumberListOptions)options;
+ (NSInteger)windowNumberAtPoint:(NSPoint)point belowWindowWithWindowNumber:(NSInteger)windowNumber;
- (NSRect)frameRectForContentRect:(NSRect)contentRect;
- (NSRect)contentRectForFrameRect:(NSRect)frameRect;
@property (strong) __kindof NSView *contentView;
@property (readonly) NSRect frame;
@property (readonly) NSRect contentLayoutRect;
- (void)setFrame:(NSRect)frameRect display:(BOOL)flag;
- (void)setFrame:(NSRect)frameRect display:(BOOL)displayFlag animate:(BOOL)animateFlag;
- (void)setFrameOrigin:(NSPoint)point;
- (void)setFrameTopLeftPoint:(NSPoint)point;
- (NSPoint)cascadeTopLeftFromPoint:(NSPoint)topLeftPoint;
- (void)setContentSize:(NSSize)size;
- (void)center;
/* Frame autosave (§7i): the user defaults' "NSWindow Frame NAME". */
@property (readonly, copy) NSString *frameAutosaveName;
- (BOOL)setFrameAutosaveName:(NSString *)name;
- (void)saveFrameUsingName:(NSString *)name;
- (BOOL)setFrameUsingName:(NSString *)name;
- (BOOL)setFrameUsingName:(NSString *)name force:(BOOL)force;
+ (void)removeFrameUsingName:(NSString *)name;
@property (readonly, copy) NSString *stringWithSavedFrame;
- (void)setFrameFromString:(NSString *)string;
@property NSWindowStyleMask styleMask;
@property NSSize minSize;
@property NSSize maxSize;
@property NSSize contentMinSize;

- (NSRect)convertRectToScreen:(NSRect)rect;
- (NSRect)convertRectFromScreen:(NSRect)rect;
- (NSPoint)convertPointToScreen:(NSPoint)point;
- (NSPoint)convertPointFromScreen:(NSPoint)point;
- (NSPoint)convertBaseToScreen:(NSPoint)point;
- (NSPoint)convertScreenToBase:(NSPoint)point;
@property (readonly) NSPoint mouseLocationOutsideOfEventStream;
@property (readonly, strong) NSScreen *screen;
@property (readonly) CGFloat backingScaleFactor;

@property (readonly) BOOL canBecomeKeyWindow;
@property (readonly) BOOL canBecomeMainWindow;
@property (readonly, getter=isVisible) BOOL visible;
@property (readonly, getter=isKeyWindow) BOOL keyWindow;
@property (readonly, getter=isMainWindow) BOOL mainWindow;
- (void)becomeKeyWindow;
- (void)resignKeyWindow;
- (void)becomeMainWindow;
- (void)resignMainWindow;
- (void)makeKeyWindow;
- (void)makeMainWindow;
- (void)orderFront:(id)sender;
- (void)orderBack:(id)sender;
- (void)orderOut:(id)sender;
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWin;
- (void)orderFrontRegardless;
- (void)makeKeyAndOrderFront:(id)sender;
- (void)close;
- (void)performClose:(id)sender;
@property (getter=isReleasedWhenClosed) BOOL releasedWhenClosed;
- (void)miniaturize:(id)sender;
- (void)performMiniaturize:(id)sender;
- (void)deminiaturize:(id)sender;
- (void)toggleFullScreen:(id)sender;
@property (readonly, getter=isMiniaturized) BOOL miniaturized;
- (void)zoom:(id)sender;
- (void)performZoom:(id)sender;
@property (readonly, getter=isZoomed) BOOL zoomed;

@property (readonly, weak) NSResponder *firstResponder;
- (BOOL)makeFirstResponder:(NSResponder *)responder;
- (void)selectNextKeyView:(id)sender;
- (void)selectPreviousKeyView:(id)sender;
- (void)selectKeyViewFollowingView:(NSView *)view;
- (void)selectKeyViewPrecedingView:(NSView *)view;
@property (weak) NSView *initialFirstResponder;

- (void)display;
- (void)displayIfNeeded;
@property BOOL viewsNeedDisplay;
@property (getter=isAutodisplay) BOOL autodisplay;
/* The backing store's context (window coordinates). */
@property (readonly, strong) NSGraphicsContext *graphicsContext;

@property (copy) NSString *title;
@property (weak) id<NSWindowDelegate> delegate;
@property (readonly) NSInteger windowNumber;
@property NSWindowLevel level;
@property (copy) NSColor *backgroundColor;
@property (getter=isOpaque) BOOL opaque;
@property CGFloat alphaValue;
@property BOOL hasShadow;
@property BOOL acceptsMouseMovedEvents;
@property BOOL ignoresMouseEvents;
@property (strong) NSAppearance *appearance;
@property (readonly, strong) NSAppearance *effectiveAppearance;
@property (copy) NSString *identifier;
@property NSWindowCollectionBehavior collectionBehavior;
@property (copy) NSURL *representedURL;
@property (getter=isDocumentEdited) BOOL documentEdited;
/* YES by default: while the window runs modal or is a sheet, terminate:
 * is refused (with a warning) without asking the delegate. */
@property BOOL preventsApplicationTerminationWhenModal;
@property (readonly, strong) NSWindowController *windowController;
@property (readonly, strong) NSToolbar *toolbar;
/* Sheets (§7i): one at a time; a second waits for the first to end. */
- (void)beginSheet:(NSWindow *)sheetWindow completionHandler:(void (^)(NSModalResponse returnCode))handler;
- (void)endSheet:(NSWindow *)sheetWindow;
- (void)endSheet:(NSWindow *)sheetWindow returnCode:(NSModalResponse)returnCode;
@property (readonly, strong) NSWindow *attachedSheet;
@property (readonly, copy) NSArray *sheets;
@property (readonly, strong) NSWindow *sheetParent;
@property (readonly, getter=isSheet) BOOL sheet;
@property (readonly) BOOL worksWhenModal;
@property (readonly, getter=isOnActiveSpace) BOOL onActiveSpace;

- (void)sendEvent:(NSEvent *)event;
/* NSApp's, in NSEventTrackingRunLoopMode until an event comes. */
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask;
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)expiration inMode:(NSString *)mode dequeue:(BOOL)deqFlag;
- (BOOL)performKeyEquivalent:(NSEvent *)event;
- (void)invalidateCursorRectsForView:(NSView *)view;
- (void)resetCursorRects;
@end

#endif
