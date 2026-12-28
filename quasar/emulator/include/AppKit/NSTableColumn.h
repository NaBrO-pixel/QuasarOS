/* Quasar SDK: NSTableColumn (docs/FRAMEWORKS.md §7f). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTABLECOLUMN_H
#define QUASAR_NSTABLECOLUMN_H

#include <Foundation/Foundation.h>

@class NSTableView, NSCoder;
typedef NSString *NSUserInterfaceItemIdentifier;

typedef NS_OPTIONS(NSUInteger, NSTableColumnResizingOptions) {
    NSTableColumnNoResizing = 0,
    NSTableColumnAutoresizingMask = 1 << 0,
    NSTableColumnUserResizingMask = 1 << 1
};

@interface NSTableColumn : NSObject
- (instancetype)initWithIdentifier:(NSUserInterfaceItemIdentifier)identifier;
- (instancetype)initWithCoder:(NSCoder *)coder;
@property (copy) NSUserInterfaceItemIdentifier identifier;
@property (copy) NSString *title;
@property CGFloat width;
@property CGFloat minWidth;
@property CGFloat maxWidth;
@property (getter=isHidden) BOOL hidden;
@property (weak) NSTableView *tableView;
@property (copy) NSSortDescriptor *sortDescriptorPrototype;
@property (getter=isEditable) BOOL editable;
@property NSTableColumnResizingOptions resizingMask;
@property (copy) NSString *headerToolTip;
@end

#endif
