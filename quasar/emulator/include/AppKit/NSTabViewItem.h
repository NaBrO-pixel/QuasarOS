/* Quasar SDK: NSTabViewItem (docs/FRAMEWORKS.md §7g). Written for Quasar
 * from Apple's public documentation; not an Apple header. Images, tool
 * tips, colours and label drawing are not provided. */
#ifndef QUASAR_NSTABVIEWITEM_H
#define QUASAR_NSTABVIEWITEM_H

#include <AppKit/NSView.h>

@class NSTabView, NSViewController, NSCoder;

typedef NS_ENUM(NSUInteger, NSTabState) {
    NSSelectedTab = 0,
    NSBackgroundTab = 1,
    NSPressedTab = 2
};

@interface NSTabViewItem : NSObject
/* Decoding from a nib (APPKIT.md A9c3, NIBS.md §11); encoding is not
 * implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (instancetype)tabViewItemWithViewController:(NSViewController *)viewController;
- (instancetype)initWithIdentifier:(nullable id)identifier;
@property (strong) id identifier;
@property (copy) NSString *label;
@property (strong) NSView *view;
@property (strong) NSViewController *viewController;
@property (readonly, weak) NSTabView *tabView;
@property (readonly) NSTabState tabState;
@end

#endif
