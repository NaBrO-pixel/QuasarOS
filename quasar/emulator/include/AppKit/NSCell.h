/* Quasar SDK: NSCell, NSActionCell (docs/FRAMEWORKS.md §7e): a control's
 * value, state and settings. Cells keep values; controls draw themselves
 * (no drawWithFrame:inView: or cell editing). Written for Quasar from
 * Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSCELL_H
#define QUASAR_NSCELL_H

#include <Foundation/Foundation.h>
#include <AppKit/NSParagraphStyle.h>

@class NSFont, NSImage, NSView;

typedef NSInteger NSControlStateValue;
static const NSControlStateValue NSControlStateValueMixed = -1;
static const NSControlStateValue NSControlStateValueOff = 0;
static const NSControlStateValue NSControlStateValueOn = 1;
#define NSMixedState NSControlStateValueMixed
#define NSOffState NSControlStateValueOff
#define NSOnState NSControlStateValueOn

typedef NS_ENUM(NSUInteger, NSCellType) {
    NSNullCellType = 0,
    NSTextCellType = 1,
    NSImageCellType = 2
};

typedef NS_ENUM(NSUInteger, NSControlSize) {
    NSControlSizeRegular = 0,
    NSControlSizeSmall = 1,
    NSControlSizeMini = 2,
    NSControlSizeLarge = 3
};

typedef NS_ENUM(NSUInteger, NSImageScaling) {
    NSImageScaleProportionallyDown = 0,
    NSImageScaleAxesIndependently = 1,
    NSImageScaleNone = 2,
    NSImageScaleProportionallyUpOrDown = 3
};

@interface NSCell : NSObject
/* Decoding from a nib (APPKIT.md A9c2b, NIBS.md §10); encoding is
 * not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
- (id)copyWithZone:(NSZone *)zone;
- (instancetype)init;
- (instancetype)initTextCell:(NSString *)string;
- (instancetype)initImageCell:(NSImage *)image;
@property (copy) id objectValue;
@property (copy) NSString *stringValue;
/* (A13b) The value is shown through it and edited text converted by it. */
@property (strong) NSFormatter *formatter;
@property double doubleValue;
@property float floatValue;
@property NSInteger integerValue;
@property int intValue;
@property NSControlStateValue state;
@property (readonly) NSInteger nextState;
- (void)setNextState;
@property BOOL allowsMixedState;
@property (getter=isEnabled) BOOL enabled;
@property (strong) NSFont *font;
@property NSTextAlignment alignment;
@property NSInteger tag;
@property (weak) id target;
@property SEL action;
@property (strong) NSImage *image;
@property (copy) NSString *title;
@property (assign) NSView *controlView;
@property (getter=isHighlighted) BOOL highlighted;
@property (getter=isContinuous) BOOL continuous;
@property (getter=isEditable) BOOL editable;
@property (getter=isSelectable) BOOL selectable;
@property (getter=isBordered) BOOL bordered;
@property (getter=isBezeled) BOOL bezeled;
@property (strong) id representedObject;
@property NSCellType type;
@property NSControlSize controlSize;
@property BOOL refusesFirstResponder;
@property (readonly) NSSize cellSize;
@end

/* An NSActionCell keeps a target, an action and a tag (a plain NSCell's
 * are nil, NULL and -1). */
@interface NSActionCell : NSCell
@end

#endif
