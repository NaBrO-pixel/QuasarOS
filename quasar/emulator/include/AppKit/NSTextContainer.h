/* Quasar SDK: NSTextContainer (docs/FRAMEWORKS.md §7h). Written for Quasar
 * from Apple's public documentation; not an Apple header. Rectangular
 * containers only (no exclusion paths). */
#ifndef QUASAR_NSTEXTCONTAINER_H
#define QUASAR_NSTEXTCONTAINER_H

#include <Foundation/Foundation.h>

@class NSLayoutManager, NSTextView;

@interface NSTextContainer : NSObject
- (instancetype)initWithSize:(NSSize)size;
- (instancetype)initWithContainerSize:(NSSize)size;
@property NSSize size;
@property NSSize containerSize;
@property CGFloat lineFragmentPadding;
@property BOOL widthTracksTextView;
@property BOOL heightTracksTextView;
@property (readonly, assign) NSLayoutManager *layoutManager;
@property (weak) NSTextView *textView;
@end

#endif
