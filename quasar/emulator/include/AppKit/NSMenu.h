/* Quasar SDK: NSMenu (docs/FRAMEWORKS.md §7e): menus drawn over their
 * window's content, the in-window menu bar (APPKIT.md AD-8 (a)), context
 * menus. Written for Quasar from Apple's public documentation; not an
 * Apple header. */
#ifndef QUASAR_NSMENU_H
#define QUASAR_NSMENU_H

#include <AppKit/NSMenuItem.h>

@class NSView, NSCoder;
@protocol NSMenuDelegate;

@interface NSMenu : NSObject
/* Decoding from a nib (APPKIT.md A9c3, NIBS.md §11); encoding is not
 * implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view;
- (instancetype)initWithTitle:(NSString *)title;
@property (copy) NSString *title;
@property (readonly, copy) NSArray *itemArray;
@property (readonly) NSInteger numberOfItems;
@property (readonly, assign) NSMenu *supermenu;
@property BOOL autoenablesItems;
@property (weak) id<NSMenuDelegate> delegate;
@property CGFloat minimumWidth;
- (void)addItem:(NSMenuItem *)newItem;
- (void)insertItem:(NSMenuItem *)newItem atIndex:(NSInteger)index;
- (NSMenuItem *)addItemWithTitle:(NSString *)string action:(SEL)selector keyEquivalent:(NSString *)charCode;
- (NSMenuItem *)insertItemWithTitle:(NSString *)string action:(SEL)selector keyEquivalent:(NSString *)charCode atIndex:(NSInteger)index;
- (void)removeItem:(NSMenuItem *)item;
- (void)removeItemAtIndex:(NSInteger)index;
- (void)removeAllItems;
- (NSMenuItem *)itemAtIndex:(NSInteger)index;
- (NSMenuItem *)itemWithTitle:(NSString *)title;
- (NSMenuItem *)itemWithTag:(NSInteger)tag;
- (NSInteger)indexOfItem:(NSMenuItem *)item;
- (NSInteger)indexOfItemWithTitle:(NSString *)title;
- (NSInteger)indexOfItemWithTag:(NSInteger)tag;
- (NSInteger)indexOfItemWithSubmenu:(NSMenu *)submenu;
- (void)setSubmenu:(NSMenu *)menu forItem:(NSMenuItem *)item;
- (void)update;
- (BOOL)performKeyEquivalent:(NSEvent *)event;
- (void)performActionForItemAtIndex:(NSInteger)index;
- (BOOL)popUpMenuPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view;
- (void)cancelTracking;
@end

@protocol NSMenuDelegate <NSObject>
@optional
- (void)menuNeedsUpdate:(NSMenu *)menu;
- (void)menuWillOpen:(NSMenu *)menu;
- (void)menuDidClose:(NSMenu *)menu;
@end

#endif
