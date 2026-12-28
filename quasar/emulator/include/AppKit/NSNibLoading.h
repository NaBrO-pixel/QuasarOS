/* Quasar SDK: loading nibs from bundles and awakeFromNib
 * (docs/APPKIT.md A9d). Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSNIBLOADING_H
#define QUASAR_NSNIBLOADING_H

#include <AppKit/NSNib.h>

@interface NSBundle (NSNibLoading)
- (BOOL)loadNibNamed:(NSNibName)nibName owner:(id)owner topLevelObjects:(NSArray **)topLevelObjects;
@end

@interface NSObject (NSNibAwaking)
- (void)awakeFromNib;
@end

#endif
