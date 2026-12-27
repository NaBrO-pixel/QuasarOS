/* Quasar SDK: drag and drop between the views of an application
 * (docs/FRAMEWORKS.md §7i): NSDraggingItem, NSDraggingSession, the
 * NSDraggingSource, NSDraggingInfo and NSDraggingDestination protocols,
 * and NSView's dragging methods. Drags between applications, and between
 * the windows of an application on the desktop, are not provided; the
 * dragging image is not drawn.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSDRAGGING_H
#define QUASAR_NSDRAGGING_H

#include <Foundation/Foundation.h>
#include <AppKit/NSPasteboard.h>
#include <AppKit/NSView.h>

typedef NS_OPTIONS(NSUInteger, NSDragOperation) {
    NSDragOperationNone = 0,
    NSDragOperationCopy = 1,
    NSDragOperationLink = 2,
    NSDragOperationGeneric = 4,
    NSDragOperationPrivate = 8,
    NSDragOperationMove = 16,
    NSDragOperationDelete = 32,
    NSDragOperationEvery = (NSUInteger)-1,
};
typedef NS_ENUM(NSInteger, NSDraggingContext) {
    NSDraggingContextOutsideApplication = 0,
    NSDraggingContextWithinApplication = 1,
};

@class NSWindow, NSEvent, NSDraggingSession;

/* The item is a pasteboard writer: an NSString or an NSURL. */
@interface NSDraggingItem : NSObject
- (instancetype)initWithPasteboardWriter:(id)pasteboardWriter;
@property (readonly, strong) id item;
@property NSRect draggingFrame;
/* The contents (an image) are kept, not drawn. */
- (void)setDraggingFrame:(NSRect)frame contents:(nullable id)contents;
@end

@interface NSDraggingSession : NSObject
@property (readonly) NSPasteboard *draggingPasteboard;
@property (readonly) NSInteger draggingSequenceNumber;
/* In screen coordinates. */
@property (readonly) NSPoint draggingLocation;
@end

@protocol NSDraggingSource <NSObject>
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context;
@optional
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)screenPoint;
- (void)draggingSession:(NSDraggingSession *)session movedToPoint:(NSPoint)screenPoint;
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation;
@end

@protocol NSDraggingInfo <NSObject>
@property (readonly) NSPasteboard *draggingPasteboard;
/* In the destination's window. */
@property (readonly) NSPoint draggingLocation;
@property (nullable, readonly, weak) id draggingSource;
@property (readonly) NSDragOperation draggingSourceOperationMask;
@property (nullable, readonly) NSWindow *draggingDestinationWindow;
@property (readonly) NSInteger draggingSequenceNumber;
@property NSInteger numberOfValidItemsForDrop;
@end

@protocol NSDraggingDestination <NSObject>
@optional
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender;
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender;
- (void)draggingExited:(nullable id<NSDraggingInfo>)sender;
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender;
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender;
- (void)concludeDragOperation:(nullable id<NSDraggingInfo>)sender;
- (void)draggingEnded:(id<NSDraggingInfo>)sender;
@end

@interface NSView (NSDragging)
- (void)registerForDraggedTypes:(NSArray *)newTypes;
- (void)unregisterDraggedTypes;
@property (readonly, copy) NSArray *registeredDraggedTypes;
- (NSDraggingSession *)beginDraggingSessionWithItems:(NSArray *)items event:(NSEvent *)event source:(id<NSDraggingSource>)source;
@end

#endif
