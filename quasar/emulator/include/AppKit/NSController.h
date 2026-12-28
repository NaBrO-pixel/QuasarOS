/* Quasar SDK: NSController (docs/APPKIT.md A11b). Written for Quasar from
 * Apple's public documentation; not an Apple header. Declares only what
 * Quasar implements. */
#ifndef QUASAR_NSCONTROLLER_H
#define QUASAR_NSCONTROLLER_H

#include <Foundation/Foundation.h>

/* Keeps the editors registered with objectDidBeginEditing: until
 * objectDidEndEditing:. commitEditing is YES when every editor that
 * answers commitEditing agrees. */
@interface NSController : NSObject
- (void)objectDidBeginEditing:(id)editor;
- (void)objectDidEndEditing:(id)editor;
@property (readonly, getter=isEditing) BOOL editing;
- (BOOL)commitEditing;
- (void)discardEditing;
@end

#endif
