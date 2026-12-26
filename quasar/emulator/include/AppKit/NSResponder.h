/* Quasar SDK: NSResponder (docs/FRAMEWORKS.md §7c): the event messages go
 * to the next responder; at the end of the chain a key down beeps.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSRESPONDER_H
#define QUASAR_NSRESPONDER_H

#include <Foundation/Foundation.h>

@class NSEvent;

@interface NSResponder : NSObject
@property (assign) NSResponder *nextResponder;
@property (readonly) BOOL acceptsFirstResponder;
- (BOOL)becomeFirstResponder;
- (BOOL)resignFirstResponder;
- (void)mouseDown:(NSEvent *)event;
- (void)mouseUp:(NSEvent *)event;
- (void)mouseDragged:(NSEvent *)event;
- (void)mouseMoved:(NSEvent *)event;
- (void)mouseEntered:(NSEvent *)event;
- (void)mouseExited:(NSEvent *)event;
- (void)rightMouseDown:(NSEvent *)event;
- (void)rightMouseUp:(NSEvent *)event;
- (void)rightMouseDragged:(NSEvent *)event;
- (void)otherMouseDown:(NSEvent *)event;
- (void)otherMouseUp:(NSEvent *)event;
- (void)otherMouseDragged:(NSEvent *)event;
- (void)keyDown:(NSEvent *)event;
- (void)keyUp:(NSEvent *)event;
- (void)flagsChanged:(NSEvent *)event;
- (void)scrollWheel:(NSEvent *)event;
- (void)cursorUpdate:(NSEvent *)event;
- (void)magnifyWithEvent:(NSEvent *)event;
- (void)rotateWithEvent:(NSEvent *)event;
- (void)swipeWithEvent:(NSEvent *)event;
- (void)smartMagnifyWithEvent:(NSEvent *)event;
- (void)pressureChangeWithEvent:(NSEvent *)event;
- (void)tabletPoint:(NSEvent *)event;
- (void)tabletProximity:(NSEvent *)event;
- (void)noResponderFor:(SEL)eventSelector;
- (BOOL)tryToPerform:(SEL)action with:(id)object;
- (void)doCommandBySelector:(SEL)selector;
@end

#endif
