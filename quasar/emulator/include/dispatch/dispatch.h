/* Quasar SDK: Grand Central Dispatch, the subset Quasar provides
 * (docs/FOUNDATION.md F5; the functions are in Quasar's libSystem, as
 * libdispatch is re-exported by libSystem on macOS). Written for Quasar
 * from Apple's public documentation of the dispatch functions; not an
 * Apple header. Quasar's choices are noted where they differ from macOS:
 * dispatch_set_target_queue records the target but work runs on the
 * object's own queue; queue attributes for QoS, inactivity and autorelease
 * frequency are accepted and not kept; timer, read and write sources are
 * provided.
 *
 * In Objective-C, dispatch objects are Objective-C objects (as on macOS),
 * so ARC manages them and dispatch_retain and dispatch_release are not
 * declared under ARC. */
#ifndef QUASAR_DISPATCH_H
#define QUASAR_DISPATCH_H

#include <quasar/_types.h>
#ifdef __OBJC__
#include <objc/NSObject.h>
#endif

/* ---- types ---- */

typedef unsigned long long dispatch_time_t;
typedef long dispatch_once_t;
typedef long dispatch_queue_priority_t;
typedef void (*dispatch_function_t)(void *context);
#if __BLOCKS__
typedef void (^dispatch_block_t)(void);
#endif

#if defined(__OBJC__)
@protocol OS_dispatch_object <NSObject>
@end
@protocol OS_dispatch_queue <OS_dispatch_object>
@end
@protocol OS_dispatch_queue_main <OS_dispatch_queue>
@end
@protocol OS_dispatch_queue_global <OS_dispatch_queue>
@end
@protocol OS_dispatch_queue_attr <OS_dispatch_object>
@end
@protocol OS_dispatch_group <OS_dispatch_object>
@end
@protocol OS_dispatch_semaphore <OS_dispatch_object>
@end
@protocol OS_dispatch_source <OS_dispatch_object>
@end
typedef NSObject<OS_dispatch_object> *dispatch_object_t;
typedef NSObject<OS_dispatch_queue> *dispatch_queue_t;
typedef NSObject<OS_dispatch_queue_main> *dispatch_queue_main_t;
typedef NSObject<OS_dispatch_queue_global> *dispatch_queue_global_t;
typedef NSObject<OS_dispatch_queue_attr> *dispatch_queue_attr_t;
typedef NSObject<OS_dispatch_group> *dispatch_group_t;
typedef NSObject<OS_dispatch_semaphore> *dispatch_semaphore_t;
typedef NSObject<OS_dispatch_source> *dispatch_source_t;
#if __has_feature(objc_arc)
#define QUASAR_DISPATCH_BRIDGE __bridge
#else
#define QUASAR_DISPATCH_BRIDGE
#endif
#define QUASAR_DISPATCH_RETURNS_RETAINED __attribute__((__ns_returns_retained__))
#else
typedef struct dispatch_object_s *dispatch_object_t;
typedef struct dispatch_queue_s *dispatch_queue_t;
typedef struct dispatch_queue_s *dispatch_queue_main_t;
typedef struct dispatch_queue_s *dispatch_queue_global_t;
typedef struct dispatch_queue_attr_s *dispatch_queue_attr_t;
typedef struct dispatch_group_s *dispatch_group_t;
typedef struct dispatch_semaphore_s *dispatch_semaphore_t;
typedef struct dispatch_source_s *dispatch_source_t;
#define QUASAR_DISPATCH_BRIDGE
#define QUASAR_DISPATCH_RETURNS_RETAINED
#endif

typedef const struct dispatch_source_type_s *dispatch_source_type_t;

QUASAR_BEGIN

/* ---- the data symbols behind the main queue and the constants ---- */

extern struct dispatch_queue_s _dispatch_main_q;
extern struct dispatch_queue_attr_s _dispatch_queue_attr_concurrent;
extern const struct dispatch_source_type_s _dispatch_source_type_timer;
extern const struct dispatch_source_type_s _dispatch_source_type_read;
extern const struct dispatch_source_type_s _dispatch_source_type_write;

#define dispatch_get_main_queue() ((QUASAR_DISPATCH_BRIDGE dispatch_queue_main_t)(void *)&_dispatch_main_q)
#define DISPATCH_QUEUE_SERIAL NULL
#define DISPATCH_QUEUE_CONCURRENT ((QUASAR_DISPATCH_BRIDGE dispatch_queue_attr_t)(void *)&_dispatch_queue_attr_concurrent)
#define DISPATCH_SOURCE_TYPE_TIMER (&_dispatch_source_type_timer)
#define DISPATCH_SOURCE_TYPE_READ (&_dispatch_source_type_read)
#define DISPATCH_SOURCE_TYPE_WRITE (&_dispatch_source_type_write)

/* ---- time ---- */

#define DISPATCH_TIME_NOW (0ull)
#define DISPATCH_TIME_FOREVER (~0ull)
#define DISPATCH_WALLTIME_NOW (~1ull)
#ifndef NSEC_PER_SEC
#define NSEC_PER_SEC 1000000000ull
#define NSEC_PER_MSEC 1000000ull
#define USEC_PER_SEC 1000000ull
#define NSEC_PER_USEC 1000ull
#endif

struct timespec;
/* when (DISPATCH_TIME_NOW, an earlier result, or DISPATCH_TIME_FOREVER)
 * plus delta nanoseconds. */
dispatch_time_t dispatch_time(dispatch_time_t when, long long delta);
/* A wall-clock time: when (NULL for now) plus delta nanoseconds. */
dispatch_time_t dispatch_walltime(const struct timespec *when, long long delta);

/* ---- queues ---- */

#define DISPATCH_QUEUE_PRIORITY_HIGH 2
#define DISPATCH_QUEUE_PRIORITY_DEFAULT 0
#define DISPATCH_QUEUE_PRIORITY_LOW (-2)
#define DISPATCH_QUEUE_PRIORITY_BACKGROUND (-32768)
#ifndef QOS_CLASS_DEFAULT
#define QOS_CLASS_USER_INTERACTIVE 0x21
#define QOS_CLASS_USER_INITIATED 0x19
#define QOS_CLASS_DEFAULT 0x15
#define QOS_CLASS_UTILITY 0x11
#define QOS_CLASS_BACKGROUND 0x09
#define QOS_CLASS_UNSPECIFIED 0x00
typedef unsigned int qos_class_t;
#endif
#define DISPATCH_AUTORELEASE_FREQUENCY_INHERIT 0
#define DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM 1
#define DISPATCH_AUTORELEASE_FREQUENCY_NEVER 2
#define DISPATCH_CURRENT_QUEUE_LABEL NULL
#define DISPATCH_TARGET_QUEUE_DEFAULT NULL
#define DISPATCH_APPLY_AUTO NULL

/* A global concurrent queue: a QoS class or a priority, flags 0; NULL for
 * any other value. */
dispatch_queue_global_t dispatch_get_global_queue(long identifier, unsigned long flags);
/* A new queue: serial for DISPATCH_QUEUE_SERIAL (NULL), concurrent for
 * DISPATCH_QUEUE_CONCURRENT. The label is copied and may be NULL. */
QUASAR_DISPATCH_RETURNS_RETAINED dispatch_queue_t dispatch_queue_create(const char *label, dispatch_queue_attr_t attr);
dispatch_queue_attr_t dispatch_queue_attr_make_with_qos_class(dispatch_queue_attr_t attr, qos_class_t qos_class, int relative_priority);
dispatch_queue_attr_t dispatch_queue_attr_make_initially_inactive(dispatch_queue_attr_t attr);
dispatch_queue_attr_t dispatch_queue_attr_make_with_autorelease_frequency(dispatch_queue_attr_t attr, unsigned long frequency);
/* Deprecated on macOS; the queue running the caller (the main queue on
 * the main thread outside any queue, else the default global queue). */
dispatch_queue_t dispatch_get_current_queue(void);
const char *dispatch_queue_get_label(dispatch_queue_t queue);
void dispatch_set_target_queue(dispatch_object_t object, dispatch_queue_t queue);
void dispatch_activate(dispatch_object_t object);
void dispatch_suspend(dispatch_object_t object);
void dispatch_resume(dispatch_object_t object);
void dispatch_set_context(dispatch_object_t object, void *context);
void *dispatch_get_context(dispatch_object_t object);
void dispatch_set_finalizer_f(dispatch_object_t object, dispatch_function_t finalizer);
void dispatch_queue_set_specific(dispatch_queue_t queue, const void *key, void *context, dispatch_function_t destructor);
void *dispatch_queue_get_specific(dispatch_queue_t queue, const void *key);
void *dispatch_get_specific(const void *key);
#if !defined(__OBJC__) || !__has_feature(objc_arc)
void dispatch_retain(dispatch_object_t object);
void dispatch_release(dispatch_object_t object);
#endif
/* Runs the main queue on the main thread; never returns. */
void dispatch_main(void) __attribute__((__noreturn__));

/* ---- submitting work ---- */

void dispatch_async_f(dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_sync_f(dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_barrier_async_f(dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_barrier_sync_f(dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_after_f(dispatch_time_t when, dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_apply_f(size_t iterations, dispatch_queue_t queue, void *context, void (*work)(void *context, size_t iteration));
void dispatch_once_f(dispatch_once_t *predicate, void *context, dispatch_function_t function);
#if __BLOCKS__
void dispatch_async(dispatch_queue_t queue, dispatch_block_t block);
void dispatch_sync(dispatch_queue_t queue, __attribute__((__noescape__)) dispatch_block_t block);
void dispatch_barrier_async(dispatch_queue_t queue, dispatch_block_t block);
void dispatch_barrier_sync(dispatch_queue_t queue, __attribute__((__noescape__)) dispatch_block_t block);
void dispatch_after(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block);
void dispatch_apply(size_t iterations, dispatch_queue_t queue, __attribute__((__noescape__)) void (^block)(size_t iteration));
void dispatch_once(dispatch_once_t *predicate, __attribute__((__noescape__)) dispatch_block_t block);
#endif

/* ---- groups ---- */

QUASAR_DISPATCH_RETURNS_RETAINED dispatch_group_t dispatch_group_create(void);
void dispatch_group_enter(dispatch_group_t group);
void dispatch_group_leave(dispatch_group_t group);
/* 0 once the group is empty; non-zero when the timeout passed first. */
long dispatch_group_wait(dispatch_group_t group, dispatch_time_t timeout);
void dispatch_group_async_f(dispatch_group_t group, dispatch_queue_t queue, void *context, dispatch_function_t work);
void dispatch_group_notify_f(dispatch_group_t group, dispatch_queue_t queue, void *context, dispatch_function_t work);
#if __BLOCKS__
void dispatch_group_async(dispatch_group_t group, dispatch_queue_t queue, dispatch_block_t block);
void dispatch_group_notify(dispatch_group_t group, dispatch_queue_t queue, dispatch_block_t block);
#endif

/* ---- semaphores ---- */

/* NULL for a negative value. */
QUASAR_DISPATCH_RETURNS_RETAINED dispatch_semaphore_t dispatch_semaphore_create(long value);
/* 0 when the semaphore was taken; non-zero when the timeout passed. */
long dispatch_semaphore_wait(dispatch_semaphore_t semaphore, dispatch_time_t timeout);
/* Non-zero when a waiting thread was woken. */
long dispatch_semaphore_signal(dispatch_semaphore_t semaphore);

/* ---- sources: timers, and reading and writing file descriptors (the
 * handle; the mask must be 0); NULL for any other type ---- */

QUASAR_DISPATCH_RETURNS_RETAINED dispatch_source_t dispatch_source_create(dispatch_source_type_t type, unsigned long handle, unsigned long mask, dispatch_queue_t queue);
/* start: a dispatch_time_t; interval in nanoseconds (DISPATCH_TIME_FOREVER
 * for one firing); the leeway is not used. */
void dispatch_source_set_timer(dispatch_source_t source, dispatch_time_t start, unsigned long long interval, unsigned long long leeway);
void dispatch_source_set_event_handler_f(dispatch_source_t source, dispatch_function_t handler);
void dispatch_source_set_cancel_handler_f(dispatch_source_t source, dispatch_function_t handler);
#if __BLOCKS__
void dispatch_source_set_event_handler(dispatch_source_t source, dispatch_block_t handler);
void dispatch_source_set_cancel_handler(dispatch_source_t source, dispatch_block_t handler);
#endif
void dispatch_source_cancel(dispatch_source_t source);
long dispatch_source_testcancel(dispatch_source_t source);
/* For a timer, the number of firings since the handler last ran. */
unsigned long dispatch_source_get_data(dispatch_source_t source);
unsigned long dispatch_source_get_handle(dispatch_source_t source);
unsigned long dispatch_source_get_mask(dispatch_source_t source);

QUASAR_END

#endif
