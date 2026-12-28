/* Quasar SDK: NSArrayController (docs/APPKIT.md A11c). Written for Quasar
 * from Apple's public documentation; not an Apple header. Declares only
 * what Quasar implements. */
#ifndef QUASAR_NSARRAYCONTROLLER_H
#define QUASAR_NSARRAYCONTROLLER_H

#include <AppKit/NSObjectController.h>

@interface NSArrayController : NSObjectController
/* The content filtered by filterPredicate and sorted by sortDescriptors. */
@property (readonly, strong) id arrangedObjects;
- (NSArray *)arrangeObjects:(NSArray *)objects;
- (void)rearrangeObjects;
@property (copy) NSArray *sortDescriptors;
@property (strong) NSPredicate *filterPredicate;

- (NSIndexSet *)selectionIndexes;
- (BOOL)setSelectionIndexes:(NSIndexSet *)indexes;
- (NSUInteger)selectionIndex;
- (BOOL)setSelectionIndex:(NSUInteger)index;
- (BOOL)setSelectedObjects:(NSArray *)objects;

- (void)addObjects:(NSArray *)objects;
- (void)removeObjects:(NSArray *)objects;
- (void)insertObject:(id)object atArrangedObjectIndex:(NSUInteger)index;
- (void)removeObjectAtArrangedObjectIndex:(NSUInteger)index;
- (void)removeObjectsAtArrangedObjectIndexes:(NSIndexSet *)indexes;
- (void)insert:(id)sender;
@property (readonly) BOOL canInsert;
- (void)selectNext:(id)sender;
- (void)selectPrevious:(id)sender;
@property (readonly) BOOL canSelectNext;
@property (readonly) BOOL canSelectPrevious;

@property BOOL avoidsEmptySelection;
@property BOOL preservesSelection;
@property BOOL selectsInsertedObjects;
@property BOOL clearsFilterPredicateOnInsertion;
@property BOOL alwaysUsesMultipleValuesMarker;
@property BOOL automaticallyRearrangesObjects;
@end

#endif
