/* Quasar SDK: the Objective-C exception functions (docs/OBJC_RUNTIME.md
 * §7, milestone O6). Written for Quasar from Apple's public documentation
 * of the runtime and clang's documentation of what @try, @catch, @throw
 * and @finally compile to; not an Apple header. Programs use the language
 * (`@throw`, `@try`); these are what the compiler calls. */
#ifndef QUASAR_OBJC_EXCEPTION_H
#define QUASAR_OBJC_EXCEPTION_H

#include <objc/objc.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Throws obj; never returns. An exception no @catch takes ends the
 * program with macOS's uncaught-exception message (status 134). */
void objc_exception_throw(id obj) __attribute__((noreturn));
/* Throws the exception being handled again (`@throw;`). */
void objc_exception_rethrow(void) __attribute__((noreturn));
/* The start and end of a @catch block. */
id objc_begin_catch(void *exc_buf);
void objc_end_catch(void);
/* An exception reached code that may not throw. */
void objc_terminate(void) __attribute__((noreturn));

#ifdef __cplusplus
}
#endif

#endif
