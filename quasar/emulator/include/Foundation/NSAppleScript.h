/* Quasar SDK: NSAppleScript (docs/REAL_APPLICATIONS.md RD-8). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Quasar has no AppleScript: a script keeps its source and is
 * never compiled; -compileAndReturnError: answers NO and
 * -executeAndReturnError: nil, each with an error dictionary
 * (NSAppleScriptErrorNumber -1750, "A scripting component error has
 * occurred", with a message saying why) and a warning on standard error.
 * The key strings are Quasar's choice: each constant's name. */
#ifndef QUASAR_NSAPPLESCRIPT_H
#define QUASAR_NSAPPLESCRIPT_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSDictionary;

extern NSString * const NSAppleScriptErrorMessage;
extern NSString * const NSAppleScriptErrorNumber;
extern NSString * const NSAppleScriptErrorBriefMessage;

@interface NSAppleScript : NSObject
/* nil when source is nil or not a string. */
- (instancetype)initWithSource:(NSString *)source;
@property (readonly, copy) NSString *source;
@property (readonly, getter=isCompiled) BOOL compiled;
- (BOOL)compileAndReturnError:(NSDictionary **)errorInfo;
- (id)executeAndReturnError:(NSDictionary **)errorInfo;
@end

#endif
