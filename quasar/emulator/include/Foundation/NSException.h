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

/* NSAssertionHandler (docs/REAL_APPLICATIONS.md R3): one per thread, kept
 * in the thread's dictionary under NSAssertionHandlerKey. Both methods log
 * "*** Assertion failure in ..." and raise
 * NSInternalInconsistencyException with the formatted description. */
extern NSString * const NSAssertionHandlerKey;

@interface NSAssertionHandler : NSObject
+ (NSAssertionHandler *)currentHandler;
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)fileName
                   lineNumber:(NSInteger)line description:(NSString *)format, ... __attribute__((format(__NSString__, 5, 6)));
- (void)handleFailureInFunction:(NSString *)functionName file:(NSString *)fileName
                     lineNumber:(NSInteger)line description:(NSString *)format, ... __attribute__((format(__NSString__, 4, 5)));
@end

/* The assertion macros, as Apple documents them: NSAssert in a method and
 * NSCAssert in a function send the current handler the matching message
 * when the condition is false; NS_BLOCK_ASSERTIONS removes them. */
#ifndef NS_BLOCK_ASSERTIONS
#define NSAssert(condition, desc, ...) \
    do { \
        if (__builtin_expect(!(condition), 0)) { \
            [[NSAssertionHandler currentHandler] handleFailureInMethod:_cmd object:self \
                file:[NSString stringWithUTF8String:__FILE__] lineNumber:__LINE__ description:(desc), ##__VA_ARGS__]; \
        } \
    } while (0)
#define NSCAssert(condition, desc, ...) \
    do { \
        if (__builtin_expect(!(condition), 0)) { \
            [[NSAssertionHandler currentHandler] handleFailureInFunction:[NSString stringWithUTF8String:__func__] \
                file:[NSString stringWithUTF8String:__FILE__] lineNumber:__LINE__ description:(desc), ##__VA_ARGS__]; \
        } \
    } while (0)
#else
#define NSAssert(condition, desc, ...) do {} while (0)
#define NSCAssert(condition, desc, ...) do {} while (0)
#endif
#define NSParameterAssert(condition) NSAssert((condition), @"Invalid parameter not satisfying: %@", @#condition)
#define NSCParameterAssert(condition) NSCAssert((condition), @"Invalid parameter not satisfying: %@", @#condition)

#endif
