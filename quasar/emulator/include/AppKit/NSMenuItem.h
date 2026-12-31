/* Quasar SDK: NSMenuItem (docs/FRAMEWORKS.md §7e). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSMENUITEM_H
#define QUASAR_NSMENUITEM_H

#include <AppKit/NSEvent.h>
#include <AppKit/NSCell.h>
#include <AppKit/NSUserInterfaceValidation.h>

@class NSMenu, NSImage, NSCoder;

@interface NSMenuItem : NSObject <NSValidatedUserInterfaceItem>
/* Decoding from a nib (APPKIT.md A9c3, NIBS.md §11); encoding is not
 * implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (NSMenuItem *)separatorItem;
- (instancetype)initWithTitle:(NSString *)string action:(SEL)selector keyEquivalent:(NSString *)charCode;
@property (readonly, getter=isSeparatorItem) BOOL separatorItem;
@property (copy) NSString *title;
@property SEL action;
@property (weak) id target;
@property NSInteger tag;
@property (copy) NSString *keyEquivalent;
@property NSEventModifierFlags keyEquivalentModifierMask;
@property NSControlStateValue state;
@property (strong) NSImage *image;
@property (strong) NSMenu *submenu;
@property (readonly) BOOL hasSubmenu;
@property (readonly, weak) NSMenu *menu;
@property (readonly, weak) NSMenuItem *parentItem;
@property (getter=isEnabled) BOOL enabled;
@property (getter=isHidden) BOOL hidden;
@property (strong) id representedObject;
/* Kept; Quasar's menus do not show tool tips yet. */
@property (copy) NSString *toolTip;
@end

@interface NSObject (NSMenuValidation)
- (BOOL)validateMenuItem:(NSMenuItem *)menuItem;
@end

#endif
