/* Quasar SDK: NSException (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSEXCEPTION_H
#define QUASAR_NSEXCEPTION_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSDictionary;

typedef NSString *NSExceptionName;
extern NSExceptionName const NSInvalidArgumentException;
extern NSExceptionName const NSRangeException;
extern NSExceptionName const NSGenericException;
extern NSExceptionName const NSInternalInconsistencyException;

/* Raising works; catching (@try/@catch) comes with milestone O6: until
 * then an exception ends the program with macOS's message. */
@interface NSException : NSObject
+ (NSException *)exceptionWithName:(NSExceptionName)name reason:(NSString *)reason userInfo:(NSDictionary *)userInfo;
+ (void)raise:(NSExceptionName)name format:(NSString *)format, ... __attribute__((format(__NSString__, 2, 3)));
- (instancetype)initWithName:(NSExceptionName)aName reason:(NSString *)aReason userInfo:(NSDictionary *)aUserInfo;
@property (readonly, copy) NSExceptionName name;
@property (readonly, copy) NSString *reason;
@property (readonly, copy) NSDictionary *userInfo;
- (void)raise;
@end

#endif
