/* Quasar SDK: NSTableCellView (docs/FRAMEWORKS.md §7f). Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTABLECELLVIEW_H
#define QUASAR_NSTABLECELLVIEW_H

#include <AppKit/NSView.h>

@class NSTextField, NSImageView;

typedef NS_ENUM(NSInteger, NSBackgroundStyle) {
    NSBackgroundStyleNormal = 0,
    NSBackgroundStyleEmphasized = 1
};

@interface NSTableCellView : NSView
@property (strong) id objectValue;
@property (strong) NSTextField *textField;
@property (strong) NSImageView *imageView;
@property NSBackgroundStyle backgroundStyle;
@end

#endif
