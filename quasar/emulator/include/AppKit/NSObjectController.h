/* Quasar SDK: NSObjectController (docs/APPKIT.md A11c). Written for Quasar
 * from Apple's public documentation; not an Apple header. Declares only
 * what Quasar implements. */
#ifndef QUASAR_NSOBJECTCONTROLLER_H
#define QUASAR_NSOBJECTCONTROLLER_H

#include <AppKit/NSController.h>

@interface NSObjectController : NSController
- (instancetype)initWithContent:(id)content;
@property (strong) id content;
/* A key-value coding and observing compliant proxy for the selected
 * objects; it answers the markers (NSNoSelectionMarker,
 * NSMultipleValuesMarker). */
@property (readonly, strong) id selection;
@property (readonly, copy) NSArray *selectedObjects;
/* The class of newObject; NSMutableDictionary when none is set. */
@property Class objectClass;
- (id)newObject;
@property (getter=isEditable) BOOL editable;
@property BOOL automaticallyPreparesContent;
- (void)prepareContent;
@property (readonly) BOOL canAdd;
@property (readonly) BOOL canRemove;
- (void)add:(id)sender;
- (void)addObject:(id)object;
- (void)remove:(id)sender;
- (void)removeObject:(id)object;
@end

#endif
