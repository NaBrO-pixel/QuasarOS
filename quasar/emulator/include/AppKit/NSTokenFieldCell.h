/* Quasar SDK: NSTokenFieldCell (docs/FRAMEWORKS.md §7e, APPKIT.md A12d):
 * the cell of a token field, keeping its tokens, style, completion delay
 * and tokenizing characters. Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSTOKENFIELDCELL_H
#define QUASAR_NSTOKENFIELDCELL_H

#include <Foundation/NSCharacterSet.h>
#include <Foundation/NSDate.h>
#include <AppKit/NSTextFieldCell.h>

typedef NS_ENUM(NSUInteger, NSTokenStyle) {
    NSTokenStyleDefault = 0,
    NSTokenStyleNone = 1,
    NSTokenStyleRounded = 2,
    NSTokenStyleSquared = 3,
    NSTokenStylePlainSquared = 4,
};

@interface NSTokenFieldCell : NSTextFieldCell
@property NSTokenStyle tokenStyle;
@property NSTimeInterval completionDelay;
@property (class, readonly) NSTimeInterval defaultCompletionDelay;
@property (copy) NSCharacterSet *tokenizingCharacterSet;
@property (class, readonly, copy) NSCharacterSet *defaultTokenizingCharacterSet;
@end

#endif
