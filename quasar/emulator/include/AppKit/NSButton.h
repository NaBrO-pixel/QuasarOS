/* Quasar SDK: NSButton (docs/FRAMEWORKS.md §7e): push buttons, check
 * boxes, radio buttons and image buttons, drawn in the QuasarOS look.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSBUTTON_H
#define QUASAR_NSBUTTON_H

#include <AppKit/NSControl.h>
#include <AppKit/NSButtonCell.h>

@interface NSButton : NSControl
+ (instancetype)buttonWithTitle:(NSString *)title target:(id)target action:(SEL)action;
+ (instancetype)checkboxWithTitle:(NSString *)title target:(id)target action:(SEL)action;
+ (instancetype)radioButtonWithTitle:(NSString *)title target:(id)target action:(SEL)action;
+ (instancetype)buttonWithImage:(NSImage *)image target:(id)target action:(SEL)action;
+ (instancetype)buttonWithTitle:(NSString *)title image:(NSImage *)image target:(id)target action:(SEL)action;
@property (copy) NSString *title;
@property (copy) NSString *alternateTitle;
@property NSControlStateValue state;
@property BOOL allowsMixedState;
- (void)setNextState;
- (void)setButtonType:(NSButtonType)type;
@property (strong) NSImage *image;
@property NSCellImagePosition imagePosition;
@property (copy) NSString *keyEquivalent;
@property NSEventModifierFlags keyEquivalentModifierMask;
@property NSBezelStyle bezelStyle;
@property (getter=isBordered) BOOL bordered;
- (BOOL)performKeyEquivalent:(NSEvent *)key;
@end

#endif
