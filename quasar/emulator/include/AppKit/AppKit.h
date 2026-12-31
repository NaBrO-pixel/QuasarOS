/* Quasar SDK: AppKit, the subset Quasar implements (docs/FRAMEWORKS.md §7,
 * docs/APPKIT.md): NSBeep, and (in Objective-C) the text classes and
 * string drawing of A3 and the classes of A4. */
#ifndef QUASAR_APPKIT_H
#define QUASAR_APPKIT_H

#include <Foundation/Foundation.h>

CF_EXTERN_C_BEGIN

/* Beeps the terminal (standard error) when it is one; no sound output yet. */
void NSBeep(void);

CF_EXTERN_C_END

#ifdef __OBJC__
#include <AppKit/NSGraphics.h>
#include <AppKit/NSColorSpace.h>
#include <AppKit/NSColor.h>
#include <AppKit/NSAppearance.h>
#include <AppKit/NSBezierPath.h>
#include <AppKit/NSImageRep.h>
#include <AppKit/NSImage.h>
#include <AppKit/NSFontDescriptor.h>
#include <AppKit/NSFont.h>
#include <AppKit/NSFontManager.h>
#include <AppKit/NSParagraphStyle.h>
#include <AppKit/NSGraphicsContext.h>
#include <AppKit/NSStringDrawing.h>
#include <AppKit/NSResponder.h>
#include <AppKit/NSEvent.h>
#include <AppKit/NSTrackingArea.h>
#include <AppKit/NSView.h>
#include <AppKit/NSScreen.h>
#include <AppKit/NSCursor.h>
#include <AppKit/NSWindow.h>
#include <AppKit/NSApplication.h>
#include <AppKit/NSPasteboard.h>
#include <AppKit/NSCell.h>
#include <AppKit/NSControl.h>
#include <AppKit/NSButtonCell.h>
#include <AppKit/NSButton.h>
#include <AppKit/NSBox.h>
#include <AppKit/NSImageView.h>
#include <AppKit/NSProgressIndicator.h>
#include <AppKit/NSTextFieldCell.h>
#include <AppKit/NSTextField.h>
#include <AppKit/NSSearchFieldCell.h>
#include <AppKit/NSSearchField.h>
#include <AppKit/NSMatrix.h>
#include <AppKit/NSTokenField.h>
#include <AppKit/NSSliderCell.h>
#include <AppKit/NSSlider.h>
#include <AppKit/NSStepperCell.h>
#include <AppKit/NSStepper.h>
#include <AppKit/NSSegmentedCell.h>
#include <AppKit/NSSegmentedControl.h>
#include <AppKit/NSUserInterfaceValidation.h>
#include <AppKit/NSMenuItem.h>
#include <AppKit/NSMenu.h>
#include <AppKit/NSPopUpButton.h>
#include <AppKit/NSClipView.h>
#include <AppKit/NSScroller.h>
#include <AppKit/NSScrollView.h>
#include <AppKit/NSTableView.h>
#include <AppKit/NSOutlineView.h>
#include <AppKit/NSLayoutAnchor.h>
#include <AppKit/NSLayoutConstraint.h>
#include <AppKit/NSUserInterfaceLayout.h>
#include <AppKit/NSStackView.h>
#include <AppKit/NSSplitView.h>
#include <AppKit/NSTabViewItem.h>
#include <AppKit/NSTabView.h>
#include <AppKit/NSViewController.h>
#include <AppKit/NSWindowController.h>
#include <AppKit/NSTextStorage.h>
#include <AppKit/NSTextContainer.h>
#include <AppKit/NSLayoutManager.h>
#include <AppKit/NSText.h>
#include <AppKit/NSTextView.h>
#include <AppKit/NSPanel.h>
#include <AppKit/NSAlert.h>
#include <AppKit/NSSavePanel.h>
#include <AppKit/NSOpenPanel.h>
#include <AppKit/NSWorkspace.h>
#include <AppKit/NSStatusBar.h>
#include <AppKit/NSDocument.h>
#include <AppKit/NSDocumentController.h>
#include <AppKit/NSDragging.h>
#include <AppKit/NSNib.h>
#include <AppKit/NSNibLoading.h>
#include <AppKit/NSKeyValueBinding.h>
#include <AppKit/NSController.h>
#include <AppKit/NSUserDefaultsController.h>
#include <AppKit/NSObjectController.h>
#include <AppKit/NSArrayController.h>
#endif

#endif
