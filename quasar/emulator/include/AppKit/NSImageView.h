/* Quasar SDK: NSImageView (docs/FRAMEWORKS.md §7e). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSIMAGEVIEW_H
#define QUASAR_NSIMAGEVIEW_H

#include <AppKit/NSControl.h>

typedef NS_ENUM(NSUInteger, NSImageAlignment) {
    NSImageAlignCenter = 0,
    NSImageAlignTop = 1,
    NSImageAlignTopLeft = 2,
    NSImageAlignTopRight = 3,
    NSImageAlignLeft = 4,
    NSImageAlignBottom = 5,
    NSImageAlignBottomLeft = 6,
    NSImageAlignBottomRight = 7,
    NSImageAlignRight = 8
};

typedef NS_ENUM(NSUInteger, NSImageFrameStyle) {
    NSImageFrameNone = 0,
    NSImageFramePhoto = 1,
    NSImageFrameGrayBezel = 2,
    NSImageFrameGroove = 3,
    NSImageFrameButton = 4
};

@interface NSImageView : NSControl
+ (instancetype)imageViewWithImage:(NSImage *)image;
@property (strong) NSImage *image;
@property NSImageScaling imageScaling;
@property NSImageAlignment imageAlignment;
@property NSImageFrameStyle imageFrameStyle;
@property (getter=isEditable) BOOL editable;
@end

#endif
