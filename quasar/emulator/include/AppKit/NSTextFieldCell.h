/* Quasar SDK: NSTextFieldCell, NSSecureTextFieldCell (docs/FRAMEWORKS.md
 * §7e). Written for Quasar from Apple's public documentation; not an
 * Apple header. */
#ifndef QUASAR_NSTEXTFIELDCELL_H
#define QUASAR_NSTEXTFIELDCELL_H

#include <AppKit/NSCell.h>

@class NSColor;

typedef NS_ENUM(NSUInteger, NSTextFieldBezelStyle) {
    NSTextFieldSquareBezel = 0,
    NSTextFieldRoundedBezel = 1
};

@interface NSTextFieldCell : NSActionCell
@property (copy) NSString *placeholderString;
@property (copy) NSColor *textColor;
@property (copy) NSColor *backgroundColor;
@property BOOL drawsBackground;
@property NSTextFieldBezelStyle bezelStyle;
@property BOOL sendsActionOnEndEditing;
@end

@interface NSSecureTextFieldCell : NSTextFieldCell
@property BOOL echosBullets;
@end

#endif
