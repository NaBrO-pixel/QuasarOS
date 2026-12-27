/* Quasar SDK: NSTabView (docs/FRAMEWORKS.md §7g). Written for Quasar
 * from Apple's public documentation; not an Apple header. Tabs on the
 * left, bottom or right, keyboard navigation of the tabs, control sizes
 * and truncation are not provided. */
#ifndef QUASAR_NSTABVIEW_H
#define QUASAR_NSTABVIEW_H

#include <AppKit/NSView.h>
#include <AppKit/NSTabViewItem.h>

@class NSTabView, NSFont;

typedef NS_ENUM(NSUInteger, NSTabViewType) {
    NSTopTabsBezelBorder = 0,
    NSNoTabsBezelBorder = 4,
    NSNoTabsLineBorder = 5,
    NSNoTabsNoBorder = 6
};

@protocol NSTabViewDelegate <NSObject>
@optional
- (BOOL)tabView:(NSTabView *)tabView shouldSelectTabViewItem:(nullable NSTabViewItem *)tabViewItem;
- (void)tabView:(NSTabView *)tabView willSelectTabViewItem:(nullable NSTabViewItem *)tabViewItem;
- (void)tabView:(NSTabView *)tabView didSelectTabViewItem:(nullable NSTabViewItem *)tabViewItem;
- (void)tabViewDidChangeNumberOfTabViewItems:(NSTabView *)tabView;
@end

@interface NSTabView : NSView
@property (readonly, copy) NSArray *tabViewItems;
@property (readonly) NSInteger numberOfTabViewItems;
- (void)addTabViewItem:(NSTabViewItem *)tabViewItem;
- (void)insertTabViewItem:(NSTabViewItem *)tabViewItem atIndex:(NSInteger)index;
- (void)removeTabViewItem:(NSTabViewItem *)tabViewItem;
- (NSInteger)indexOfTabViewItem:(NSTabViewItem *)tabViewItem;
- (NSInteger)indexOfTabViewItemWithIdentifier:(id)identifier;
- (NSTabViewItem *)tabViewItemAtIndex:(NSInteger)index;
- (nullable NSTabViewItem *)tabViewItemAtPoint:(NSPoint)point;
@property (readonly, nullable) NSTabViewItem *selectedTabViewItem;
- (void)selectTabViewItem:(nullable NSTabViewItem *)tabViewItem;
- (void)selectTabViewItemAtIndex:(NSInteger)index;
- (void)selectTabViewItemWithIdentifier:(id)identifier;
- (void)selectFirstTabViewItem:(nullable id)sender;
- (void)selectLastTabViewItem:(nullable id)sender;
- (void)selectNextTabViewItem:(nullable id)sender;
- (void)selectPreviousTabViewItem:(nullable id)sender;
@property NSTabViewType tabViewType;
@property (weak) id<NSTabViewDelegate> delegate;
@property (strong) NSFont *font;
@property BOOL drawsBackground;
@property (readonly) NSRect contentRect;
@property (readonly) NSSize minimumSize;
@end

#endif
