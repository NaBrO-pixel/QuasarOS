/* Quasar SDK: NSApplication (docs/FRAMEWORKS.md §7c): NSApp,
 * NSApplicationMain (NSPrincipalClass; NSMainNibFile loaded, APPKIT.md A9d),
 * launching and activation notifications, run, stop:, terminate:, the
 * event queue and nextEventMatchingMask:, sendEvent:, actions along the
 * responder chain; modal loops and sessions (§7i).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSAPPLICATION_H
#define QUASAR_NSAPPLICATION_H

#include <AppKit/NSResponder.h>
#include <AppKit/NSEvent.h>
#include <AppKit/NSWindow.h>

@class NSWindow, NSImage, NSMenu, NSDate;

typedef NS_ENUM(NSUInteger, NSApplicationTerminateReply) {
    NSTerminateCancel = 0,
    NSTerminateNow = 1,
    NSTerminateLater = 2
};
typedef NS_ENUM(NSInteger, NSApplicationActivationPolicy) {
    NSApplicationActivationPolicyRegular = 0,
    NSApplicationActivationPolicyAccessory = 1,
    NSApplicationActivationPolicyProhibited = 2
};
typedef NS_ENUM(NSUInteger, NSRequestUserAttentionType) {
    NSCriticalRequest = 0,
    NSInformationalRequest = 10
};

typedef struct _NSModalSession *NSModalSession;

extern NSRunLoopMode const NSEventTrackingRunLoopMode;
extern NSRunLoopMode const NSModalPanelRunLoopMode;

extern NSNotificationName const NSApplicationWillFinishLaunchingNotification;
extern NSNotificationName const NSApplicationDidFinishLaunchingNotification;
extern NSNotificationName const NSApplicationWillBecomeActiveNotification;
extern NSNotificationName const NSApplicationDidBecomeActiveNotification;
extern NSNotificationName const NSApplicationWillResignActiveNotification;
extern NSNotificationName const NSApplicationDidResignActiveNotification;
extern NSNotificationName const NSApplicationWillTerminateNotification;
extern NSNotificationName const NSApplicationDidHideNotification;

@class NSApplication;
@protocol NSApplicationDelegate <NSObject>
@optional
- (void)applicationWillFinishLaunching:(NSNotification *)notification;
- (void)applicationDidFinishLaunching:(NSNotification *)notification;
- (void)applicationWillBecomeActive:(NSNotification *)notification;
- (void)applicationDidBecomeActive:(NSNotification *)notification;
- (void)applicationWillResignActive:(NSNotification *)notification;
- (void)applicationDidResignActive:(NSNotification *)notification;
- (void)applicationWillTerminate:(NSNotification *)notification;
- (void)applicationDidHide:(NSNotification *)notification;
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender;
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender;
@end

@interface NSApplication : NSResponder
@property (class, readonly, strong) __kindof NSApplication *sharedApplication;
@property (weak) id<NSApplicationDelegate> delegate;
- (void)finishLaunching;
- (void)run;
- (void)stop:(id)sender;
- (void)terminate:(id)sender;
- (void)replyToApplicationShouldTerminate:(BOOL)shouldTerminate;
@property (readonly, getter=isRunning) BOOL running;
@property (readonly, getter=isActive) BOOL active;
- (void)activateIgnoringOtherApps:(BOOL)flag;
- (void)activate;
- (void)deactivate;
- (void)sendEvent:(NSEvent *)event;
- (void)postEvent:(NSEvent *)event atStart:(BOOL)atStart;
/* Main thread only (NSInternalInconsistencyException elsewhere). */
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)expiration inMode:(NSRunLoopMode)mode dequeue:(BOOL)deqFlag;
- (void)discardEventsMatchingMask:(NSEventMask)mask beforeEvent:(NSEvent *)lastEvent;
@property (readonly, strong) NSEvent *currentEvent;
- (BOOL)sendAction:(SEL)action to:(id)target from:(id)sender;
- (id)targetForAction:(SEL)action;
- (id)targetForAction:(SEL)action to:(id)target from:(id)sender;
- (BOOL)tryToPerform:(SEL)action with:(id)object;
@property (readonly, weak) NSWindow *keyWindow;
@property (readonly, weak) NSWindow *mainWindow;
@property (readonly, copy) NSArray *windows;
@property (readonly, copy) NSArray *orderedWindows;
- (NSWindow *)windowWithWindowNumber:(NSInteger)windowNum;
- (void)updateWindows;
- (void)setWindowsNeedUpdate:(BOOL)needUpdate;
- (NSApplicationActivationPolicy)activationPolicy;
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)activationPolicy;
@property (strong) NSMenu *mainMenu;
@property (strong) NSImage *applicationIconImage;
@property (readonly, getter=isHidden) BOOL hidden;
- (void)hide:(id)sender;
- (void)unhide:(id)sender;
- (NSInteger)requestUserAttention:(NSRequestUserAttentionType)requestType;
/* Modal loops (§7i): events for other windows are dropped until the loop
 * is stopped; the window is left where it is. */
- (NSModalResponse)runModalForWindow:(NSWindow *)window;
- (void)stopModal;
- (void)stopModalWithCode:(NSModalResponse)returnCode;
- (void)abortModal;
@property (readonly, strong) NSWindow *modalWindow;
- (NSModalSession)beginModalSessionForWindow:(NSWindow *)window;
- (NSModalResponse)runModalSession:(NSModalSession)session;
- (void)endModalSession:(NSModalSession)session;
@end

extern __kindof NSApplication *NSApp;

CF_EXTERN_C_BEGIN
int NSApplicationMain(int argc, const char *argv[]);
CF_EXTERN_C_END

#endif
