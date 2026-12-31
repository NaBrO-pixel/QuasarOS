/* Quasar SDK: NSAppleEventManager (docs/REAL_APPLICATIONS.md RD-10).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Quasar receives no Apple events: handlers are kept (one
 * per event class and ID, not retained) and never called, and
 * currentAppleEvent is nil. */
#ifndef QUASAR_NSAPPLEEVENTMANAGER_H
#define QUASAR_NSAPPLEEVENTMANAGER_H

#include <Foundation/NSObjCRuntime.h>

typedef unsigned int AEEventClass;
typedef unsigned int AEEventID;

@interface NSAppleEventManager : NSObject
+ (NSAppleEventManager *)sharedAppleEventManager;
- (void)setEventHandler:(id)handler andSelector:(SEL)handleEventSelector forEventClass:(AEEventClass)eventClass andEventID:(AEEventID)eventID;
- (void)removeEventHandlerForEventClass:(AEEventClass)eventClass andEventID:(AEEventID)eventID;
/* Always nil in Quasar. */
@property (readonly) id currentAppleEvent;
@end

#endif
