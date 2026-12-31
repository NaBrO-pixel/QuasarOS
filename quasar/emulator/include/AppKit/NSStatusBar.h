/* Quasar SDK: NSStatusBar (docs/REAL_APPLICATIONS.md RD-10). Written for
 * Quasar from Apple's public documentation; not an Apple header. Quasar
 * has no menu-bar extras: +systemStatusBar stops the program with status
 * 5 and a message naming it, as a status item could not be shown. */
#ifndef QUASAR_NSSTATUSBAR_H
#define QUASAR_NSSTATUSBAR_H

#import <Foundation/Foundation.h>

@interface NSStatusBar : NSObject
@property (class, readonly, strong) NSStatusBar *systemStatusBar;
@end

#endif
