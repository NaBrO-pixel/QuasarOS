/* Quasar SDK: the block runtime's public functions (docs/OBJC_RUNTIME.md
 * §7, milestone O4). Written for Quasar from clang's documentation of
 * blocks and their ABI; not an Apple header. The functions are part of
 * libSystem in Quasar, as on macOS. */
#ifndef QUASAR_BLOCK_H
#define QUASAR_BLOCK_H

#include <quasar/_types.h>

QUASAR_BEGIN

/* A heap copy of a stack block (a global or heap block: the same block,
 * one reference more); NULL for NULL. */
void *_Block_copy(const void *aBlock);
/* Drops one reference to a heap block; frees it with the last. */
void _Block_release(const void *aBlock);
/* What compiled copy and dispose helpers call. */
void _Block_object_assign(void *destAddr, const void *object, const int flags);
void _Block_object_dispose(const void *object, const int flags);

/* The classes of stack and global block literals (their addresses only). */
extern void *_NSConcreteStackBlock[];
extern void *_NSConcreteGlobalBlock[];

QUASAR_END

#define Block_copy(...) ((__typeof(__VA_ARGS__))_Block_copy((const void *)(__VA_ARGS__)))
#define Block_release(...) _Block_release((const void *)(__VA_ARGS__))

#endif
