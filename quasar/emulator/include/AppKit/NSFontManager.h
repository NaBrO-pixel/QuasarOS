/* Quasar SDK: NSFontManager (docs/REAL_APPLICATIONS.md RD-10). Written
 * for Quasar from Apple's public documentation; not an Apple header. Only
 * the shared font manager and size conversion are provided; the font
 * panel, the Font menu's actions and trait conversions are planned. */
#ifndef QUASAR_NSFONTMANAGER_H
#define QUASAR_NSFONTMANAGER_H

#include <AppKit/NSFont.h>

@interface NSFontManager : NSObject
@property (class, readonly, strong) NSFontManager *sharedFontManager;
/* The same font at another size; nil for nil. */
- (NSFont *)convertFont:(NSFont *)fontObj toSize:(CGFloat)size;
@end

#endif
