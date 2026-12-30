/* Quasar SDK: NSControl (docs/FRAMEWORKS.md §7e): a view with a cell,
 * target and action. Values and settings are the cell's. Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSCONTROL_H
#define QUASAR_NSCONTROL_H

#include <AppKit/NSView.h>
#include <AppKit/NSCell.h>

/* The text editing notifications (posted by text fields; their
 * delegates are sent the same as controlTextDid...: messages). */
extern NSNotificationName const NSControlTextDidBeginEditingNotification;
extern NSNotificationName const NSControlTextDidChangeNotification;
extern NSNotificationName const NSControlTextDidEndEditingNotification;

/* NSControlTextDidEndEditingNotification's userInfo key: how the editing
 * ended (an NSNumber of NSTextMovement). */
extern NSString *const NSTextMovementUserInfoKey;
typedef NS_ENUM(NSInteger, NSTextMovement) {
    NSTextMovementReturn = 0x10,
    NSTextMovementTab = 0x11,
    NSTextMovementBacktab = 0x12,
    NSTextMovementLeft = 0x13,
    NSTextMovementRight = 0x14,
    NSTextMovementUp = 0x15,
    NSTextMovementDown = 0x16,
    NSTextMovementCancel = 0x17,
    NSTextMovementOther = 0
};

@interface NSControl : NSView
@property (class) Class cellClass;
- (instancetype)initWithFrame:(NSRect)frameRect;
@property (strong) __kindof NSCell *cell;
@property (copy) id objectValue;
@property (copy) NSString *stringValue;
/* (A13b) The cell's formatter. */
@property (strong) NSFormatter *formatter;
@property double doubleValue;
@property float floatValue;
@property NSInteger integerValue;
@property int intValue;
@property (getter=isEnabled) BOOL enabled;
@property (strong) NSFont *font;
@property NSTextAlignment alignment;
@property NSInteger tag;
@property (weak) id target;
@property SEL action;
@property (getter=isContinuous) BOOL continuous;
@property (getter=isHighlighted) BOOL highlighted;
@property NSControlSize controlSize;
@property BOOL refusesFirstResponder;
- (BOOL)sendAction:(SEL)action to:(id)target;
- (void)sizeToFit;
- (void)performClick:(id)sender;
@end

@protocol NSControlTextEditingDelegate <NSObject>
@optional
- (void)controlTextDidBeginEditing:(NSNotification *)obj;
- (void)controlTextDidChange:(NSNotification *)obj;
- (void)controlTextDidEndEditing:(NSNotification *)obj;
- (BOOL)control:(NSControl *)control textShouldBeginEditing:(id)fieldEditor;
- (BOOL)control:(NSControl *)control textShouldEndEditing:(id)fieldEditor;
/* (A13b) YES takes the string as the value; NO keeps the editing. */
- (BOOL)control:(NSControl *)control didFailToFormatString:(NSString *)string errorDescription:(NSString *)error;
@end

#endif
