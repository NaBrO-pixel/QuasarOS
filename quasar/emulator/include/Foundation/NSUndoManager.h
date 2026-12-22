/* Quasar SDK: NSUndoManager (docs/FOUNDATION.md F6d). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements. */
#ifndef QUASAR_NSUNDOMANAGER_H
#define QUASAR_NSUNDOMANAGER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>

extern NSString * const NSUndoManagerCheckpointNotification;
extern NSString * const NSUndoManagerWillUndoChangeNotification;
extern NSString * const NSUndoManagerWillRedoChangeNotification;
extern NSString * const NSUndoManagerDidUndoChangeNotification;
extern NSString * const NSUndoManagerDidRedoChangeNotification;
extern NSString * const NSUndoManagerDidOpenUndoGroupNotification;
extern NSString * const NSUndoManagerWillCloseUndoGroupNotification;
extern NSString * const NSUndoManagerDidCloseUndoGroupNotification;

/* Planned: undoNestedGroup, runLoopModes, setActionIsDiscardable:,
 * localized menu titles (Quasar's are English). */
@interface NSUndoManager : NSObject
- (void)beginUndoGrouping;
- (void)endUndoGrouping;
@property (readonly) NSInteger groupingLevel;
- (void)disableUndoRegistration;
- (void)enableUndoRegistration;
@property (readonly, getter=isUndoRegistrationEnabled) BOOL undoRegistrationEnabled;
@property BOOL groupsByEvent;
@property NSUInteger levelsOfUndo;
- (void)undo;
- (void)redo;
@property (readonly) BOOL canUndo;
@property (readonly) BOOL canRedo;
@property (readonly, getter=isUndoing) BOOL undoing;
@property (readonly, getter=isRedoing) BOOL redoing;
- (void)removeAllActions;
- (void)removeAllActionsWithTarget:(id)target;
- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(id)anObject;
- (id)prepareWithInvocationTarget:(id)target;
- (void)registerUndoWithTarget:(id)target handler:(void (^)(id target))undoHandler;
@property (readonly, copy) NSString *undoActionName;
@property (readonly, copy) NSString *redoActionName;
- (void)setActionName:(NSString *)actionName;
@property (readonly, copy) NSString *undoMenuItemTitle;
@property (readonly, copy) NSString *redoMenuItemTitle;
- (NSString *)undoMenuTitleForUndoActionName:(NSString *)actionName;
- (NSString *)redoMenuTitleForUndoActionName:(NSString *)actionName;
@end

#endif
