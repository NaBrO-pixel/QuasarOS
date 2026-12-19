/* Quasar SDK: sending messages from C (docs/OBJC_RUNTIME.md §7). Written
 * for Quasar from Apple's public documentation of the Objective-C
 * runtime; not an Apple header. Link with -lobjc.
 *
 * Call objc_msgSend through a cast to the method's real type, for
 * example ((long (*)(id, SEL, long))objc_msgSend)(obj, sel, 5). Use
 * objc_msgSend_stret for methods that return a structure in memory (more
 * than 16 bytes, or one the x86_64 ABI passes in memory), and
 * objc_msgSend_fpret for long double. A nil receiver returns zeros (the
 * _stret forms leave the buffer as it was). */
#ifndef QUASAR_OBJC_MESSAGE_H
#define QUASAR_OBJC_MESSAGE_H

#include <objc/objc.h>

QUASAR_BEGIN

struct objc_super {
    id receiver;
    Class super_class;   /* the class to start the search at */
};

id objc_msgSend(id self, SEL op, ...);
void objc_msgSend_stret(void *result, id self, SEL op, ...);
long double objc_msgSend_fpret(id self, SEL op, ...);
id objc_msgSendSuper(struct objc_super *super, SEL op, ...);
void objc_msgSendSuper_stret(void *result, struct objc_super *super, SEL op, ...);

QUASAR_END

#endif
