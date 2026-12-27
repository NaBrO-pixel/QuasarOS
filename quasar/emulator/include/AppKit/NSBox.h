/* Quasar SDK: NSBox (docs/FRAMEWORKS.md §7e). Written for Quasar from
 * Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSBOX_H
#define QUASAR_NSBOX_H

#include <AppKit/NSView.h>

@class NSColor, NSFont;

typedef NS_ENUM(NSUInteger, NSBoxType) {
    NSBoxPrimary = 0,
    NSBoxSeparator = 2,
    NSBoxCustom = 4
};

typedef NS_ENUM(NSUInteger, NSTitlePosition) {
    NSNoTitle = 0,
    NSAboveTop = 1,
    NSAtTop = 2,
    NSBelowTop = 3,
    NSAboveBottom = 4,
    NSAtBottom = 5,
    NSBelowBottom = 6
};

@interface NSBox : NSView
@property (copy) NSString *title;
@property NSTitlePosition titlePosition;
@property (strong) NSFont *titleFont;
@property NSBoxType boxType;
@property (copy) NSColor *borderColor;
@property (copy) NSColor *fillColor;
@property CGFloat borderWidth;
@property CGFloat cornerRadius;
@property (getter=isTransparent) BOOL transparent;
@property (strong) __kindof NSView *contentView;
@property NSSize contentViewMargins;
@property (readonly) NSRect borderRect;
@property (readonly) NSRect titleRect;
@end

#endif
