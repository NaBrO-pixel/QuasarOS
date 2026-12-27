/* Quasar SDK: NSPopUpButton (docs/FRAMEWORKS.md §7e). Its cell is an
 * NSButtonCell (no NSPopUpButtonCell). Written for Quasar from Apple's
 * public documentation; not an Apple header. */
#ifndef QUASAR_NSPOPUPBUTTON_H
#define QUASAR_NSPOPUPBUTTON_H

#include <AppKit/NSButton.h>
#include <AppKit/NSMenu.h>

@interface NSPopUpButton : NSButton
- (instancetype)initWithFrame:(NSRect)buttonFrame pullsDown:(BOOL)flag;
@property (strong) NSMenu *menu;
@property BOOL pullsDown;
- (void)addItemWithTitle:(NSString *)title;
- (void)addItemsWithTitles:(NSArray *)itemTitles;
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)index;
- (void)removeItemWithTitle:(NSString *)title;
- (void)removeItemAtIndex:(NSInteger)index;
- (void)removeAllItems;
- (void)selectItem:(NSMenuItem *)item;
- (void)selectItemAtIndex:(NSInteger)index;
- (void)selectItemWithTitle:(NSString *)title;
- (BOOL)selectItemWithTag:(NSInteger)tag;
@property (readonly, strong) NSMenuItem *selectedItem;
@property (readonly) NSInteger indexOfSelectedItem;
@property (readonly, copy) NSString *titleOfSelectedItem;
@property (readonly) NSInteger selectedTag;
@property (readonly, copy) NSArray *itemArray;
@property (readonly) NSInteger numberOfItems;
- (NSMenuItem *)itemAtIndex:(NSInteger)index;
- (NSMenuItem *)itemWithTitle:(NSString *)title;
- (NSString *)itemTitleAtIndex:(NSInteger)index;
@property (readonly, copy) NSArray *itemTitles;
- (NSInteger)indexOfItem:(NSMenuItem *)item;
- (NSInteger)indexOfItemWithTitle:(NSString *)title;
- (NSInteger)indexOfItemWithTag:(NSInteger)tag;
@property (readonly, strong) NSMenuItem *lastItem;
@end

#endif
