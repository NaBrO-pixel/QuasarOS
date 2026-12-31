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
/* The first <appName>.app in Quasar's applications search path (the
 * directories `quasar list` scans), or nil. */
- (NSString *)fullPathForApplication:(NSString *)appName;
/* Nothing to tell: Quasar has no Finder (docs/REAL_APPLICATIONS.md R3). */
- (void)noteFileSystemChanged:(NSString *)path;
- (void)noteFileSystemChanged;
@end

CF_EXTERN_C_BEGIN
/* Does nothing: Quasar has no Services menu. */
void NSUpdateDynamicServices(void);
CF_EXTERN_C_END

#endif
