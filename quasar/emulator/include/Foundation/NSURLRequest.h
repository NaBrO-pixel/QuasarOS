/* Quasar SDK: NSURLRequest (docs/REAL_APPLICATIONS.md RD-10). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Quasar has no URL loading system: a request keeps its URL to be
 * passed around, and nothing loads it. */
#ifndef QUASAR_NSURLREQUEST_H
#define QUASAR_NSURLREQUEST_H

#include <Foundation/NSObjCRuntime.h>

@class NSURL;

@interface NSURLRequest : NSObject
+ (instancetype)requestWithURL:(NSURL *)URL;
- (instancetype)initWithURL:(NSURL *)URL;
@property (readonly, copy) NSURL *URL;
@end

#endif
