/* Quasar SDK: the search-path types of NSSearchPathForDirectoriesInDomains
 * and NSFileManager (docs/FOUNDATION.md F3b, FD-4). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Foundation.h declares the function. */
#ifndef QUASAR_NSPATHUTILITIES_H
#define QUASAR_NSPATHUTILITIES_H

#include <Foundation/NSObjCRuntime.h>

typedef NSUInteger NSSearchPathDirectory;
enum {
    NSApplicationDirectory = 1,
    NSDeveloperDirectory = 4,
    NSLibraryDirectory = 5,
    NSDocumentDirectory = 9,
    NSDesktopDirectory = 12,
    NSCachesDirectory = 13,
    NSApplicationSupportDirectory = 14,
    NSDownloadsDirectory = 15,
    NSMoviesDirectory = 17,
    NSMusicDirectory = 18,
    NSPicturesDirectory = 19
};
typedef NSUInteger NSSearchPathDomainMask;
enum {
    NSUserDomainMask = 1,
    NSLocalDomainMask = 2,
    NSNetworkDomainMask = 4,
    NSSystemDomainMask = 8,
    NSAllDomainsMask = 0x0ffff
};

#endif
