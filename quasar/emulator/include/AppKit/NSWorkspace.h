/* Quasar SDK: NSWorkspace (docs/FRAMEWORKS.md §7i): opening URLs and
 * files with the host's handlers (GIO and the desktop's MIME
 * associations); the default handler is a desktop entry's file URL.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSWORKSPACE_H
#define QUASAR_NSWORKSPACE_H

#include <Foundation/Foundation.h>

@interface NSWorkspace : NSObject
@property (class, readonly, strong) NSWorkspace *sharedWorkspace;
- (BOOL)openURL:(NSURL *)url;
- (BOOL)openFile:(NSString *)fullPath;
- (NSURL *)URLForApplicationToOpenURL:(NSURL *)url;
@end

#endif
