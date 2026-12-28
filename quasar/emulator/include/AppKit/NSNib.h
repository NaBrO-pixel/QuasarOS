/* Quasar SDK: NSNib (docs/APPKIT.md A9d, docs/NIBS.md §15). Written for
 * Quasar from Apple's public documentation; not an Apple header. Quasar
 * loads the compiled nibs Interface Builder writes (keyed archives and
 * NIBArchive files) for the classes NIBS.md lists; bindings are not
 * provided. */
#ifndef QUASAR_NSNIB_H
#define QUASAR_NSNIB_H

#include <Foundation/Foundation.h>

typedef NSString *NSNibName;

@interface NSNib : NSObject
- (instancetype)initWithNibNamed:(NSNibName)nibName bundle:(NSBundle *)bundle;
- (instancetype)initWithNibData:(NSData *)nibData bundle:(NSBundle *)bundle;
- (BOOL)instantiateWithOwner:(id)owner topLevelObjects:(NSArray **)topLevelObjects;
@end

#endif
