// emulator.objc.dispatch: sending messages (docs/OBJC_RUNTIME.md §7, OD-5,
// OD-7 and OD-9).
//
// objc_msgSend and its variants are a few instructions of assembly each
// (module assembly needs a kernel-mode module). For a nil receiver they
// return zeros: rax, rdx, xmm0 and xmm1, and also 0.0 on the x87 stack
// for the _fpret and _fp2ret forms; the _stret forms return the buffer
// without writing it. Otherwise they look the selector up in the class's
// method cache (QUASAR_PROBE, using only r10 and r11; the table's layout
// is in emulator.objc.classes) and on a hit jump to the implementation.
// A class Quasar does not know (no MAGIC tag) and a miss take the slow
// path: they save every argument register (rdi,
// rsi, rdx, rcx, r8, r9, rax for a variadic callee's vector count and
// xmm0-xmm7) in a 192-byte frame, call the NovaC slow path for the
// implementation, restore the registers, drop the frame and jump to the
// implementation, which so sees the arguments and the return address as
// the caller made them.
//
//     objc_msgSend(self, sel, ...)                 lookup(self, sel)
//     objc_msgSend_stret(buf, self, sel, ...)      lookup(self, sel)
//     objc_msgSendSuper(sup, sel, ...)             lookup_super(sup, sel, 0); self = sup->receiver
//     objc_msgSendSuper2(sup, sel, ...)            lookup_super(sup, sel, 1)  (sup->class is the
//                                                  current class: start at its superclass)
//
// The slow path (OD-5): +initialize of the receiver's class first (once,
// superclasses first, other threads waiting until it is done); then the
// method tables of the class and its superclasses, through the class's
// cache; then +resolveInstanceMethod: or +resolveClassMethod:; then the
// unknown-selector stop (OD-9). It fills the cache only once the
// receiver's class is initialized, so a cache hit never runs a method of a
// class whose +initialize has not finished.
@mode(kernel) module emulator.objc.dispatch;
import std.io;
import std.sync.{condvar};
import emulator.libraries.cf.base;
import emulator.objc.classes;

asm(".macro QUASAR_SAVE\n  push %rbp\n  mov %rsp, %rbp\n  sub $192, %rsp\n  mov %rdi, 0(%rsp)\n  mov %rsi, 8(%rsp)\n  mov %rdx, 16(%rsp)\n  mov %rcx, 24(%rsp)\n  mov %r8, 32(%rsp)\n  mov %r9, 40(%rsp)\n  mov %rax, 48(%rsp)\n  movaps %xmm0, 64(%rsp)\n  movaps %xmm1, 80(%rsp)\n  movaps %xmm2, 96(%rsp)\n  movaps %xmm3, 112(%rsp)\n  movaps %xmm4, 128(%rsp)\n  movaps %xmm5, 144(%rsp)\n  movaps %xmm6, 160(%rsp)\n  movaps %xmm7, 176(%rsp)\n.endm\n.macro QUASAR_RESTORE\n  mov %rax, %r11\n  mov 0(%rsp), %rdi\n  mov 8(%rsp), %rsi\n  mov 16(%rsp), %rdx\n  mov 24(%rsp), %rcx\n  mov 32(%rsp), %r8\n  mov 40(%rsp), %r9\n  mov 48(%rsp), %rax\n  movaps 64(%rsp), %xmm0\n  movaps 80(%rsp), %xmm1\n  movaps 96(%rsp), %xmm2\n  movaps 112(%rsp), %xmm3\n  movaps 128(%rsp), %xmm4\n  movaps 144(%rsp), %xmm5\n  movaps 160(%rsp), %xmm6\n  movaps 176(%rsp), %xmm7\n  leave\n.endm\n.macro QUASAR_BEGIN name\n.text\n.globl \\name\n.type \\name, @function\n.p2align 4\n\\name:\n.endm\n.macro QUASAR_END name\n.size \\name, . - \\name\n.endm\n");
asm(".macro QUASAR_PROBE sel, slow\n  movabs $0x434a424f72617351, %r11\n  cmp %r11, 24(%r10)\n  jne \\slow\n  mov 16(%r10), %r10\n  mov (%r10), %r10\n  mov \\sel, %r11\n  shr $3, %r11\n  and (%r10), %r11\n  shl $4, %r11\n  lea 16(%r10,%r11), %r11\n2:\n  cmp (%r11), \\sel\n  je 3f\n  cmpq $0, (%r11)\n  je \\slow\n  add $16, %r11\n  jmp 2b\n3:\n.endm\n");
asm("QUASAR_BEGIN quasar_objc_msgSend\n  test %rdi, %rdi\n  je 1f\n  mov (%rdi), %r10\n  QUASAR_PROBE %rsi, 4f\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  lea 0(%rsp), %rdx\n  call quasar_objc_lookup\n  QUASAR_RESTORE\n  jmp *%r11\n1:\n  xor %eax, %eax\n  xor %edx, %edx\n  xorps %xmm0, %xmm0\n  xorps %xmm1, %xmm1\n  ret\nQUASAR_END quasar_objc_msgSend\n");
asm("QUASAR_BEGIN quasar_objc_msgSend_fpret\n  test %rdi, %rdi\n  je 1f\n  mov (%rdi), %r10\n  QUASAR_PROBE %rsi, 4f\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  lea 0(%rsp), %rdx\n  call quasar_objc_lookup\n  QUASAR_RESTORE\n  jmp *%r11\n1:\n  xor %eax, %eax\n  xor %edx, %edx\n  xorps %xmm0, %xmm0\n  xorps %xmm1, %xmm1\n  fldz\n  ret\nQUASAR_END quasar_objc_msgSend_fpret\n");
asm("QUASAR_BEGIN quasar_objc_msgSend_fp2ret\n  test %rdi, %rdi\n  je 1f\n  mov (%rdi), %r10\n  QUASAR_PROBE %rsi, 4f\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  lea 0(%rsp), %rdx\n  call quasar_objc_lookup\n  QUASAR_RESTORE\n  jmp *%r11\n1:\n  xor %eax, %eax\n  xor %edx, %edx\n  xorps %xmm0, %xmm0\n  xorps %xmm1, %xmm1\n  fldz\n  fldz\n  ret\nQUASAR_END quasar_objc_msgSend_fp2ret\n");
asm("QUASAR_BEGIN quasar_objc_msgSend_stret\n  test %rsi, %rsi\n  je 1f\n  mov (%rsi), %r10\n  QUASAR_PROBE %rdx, 4f\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  mov %rsi, %rdi\n  mov %rdx, %rsi\n  lea 8(%rsp), %rdx\n  call quasar_objc_lookup_stret\n  QUASAR_RESTORE\n  jmp *%r11\n1:\n  mov %rdi, %rax\n  ret\nQUASAR_END quasar_objc_msgSend_stret\n");
asm("QUASAR_BEGIN quasar_objc_msgSendSuper\n  mov 8(%rdi), %r10\n  QUASAR_PROBE %rsi, 4f\n  mov 0(%rdi), %rdi\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  mov $0, %edx\n  call quasar_objc_lookup_super\n  QUASAR_RESTORE\n  mov 0(%rdi), %rdi\n  jmp *%r11\nQUASAR_END quasar_objc_msgSendSuper\n");
asm("QUASAR_BEGIN quasar_objc_msgSendSuper2\n  mov 8(%rdi), %r10\n  mov 8(%r10), %r10\n  test %r10, %r10\n  je 4f\n  QUASAR_PROBE %rsi, 4f\n  mov 0(%rdi), %rdi\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  mov $1, %edx\n  call quasar_objc_lookup_super\n  QUASAR_RESTORE\n  mov 0(%rdi), %rdi\n  jmp *%r11\nQUASAR_END quasar_objc_msgSendSuper2\n");
asm("QUASAR_BEGIN quasar_objc_msgSendSuper_stret\n  mov 8(%rsi), %r10\n  QUASAR_PROBE %rdx, 4f\n  mov 0(%rsi), %rsi\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  mov %rsi, %rdi\n  mov %rdx, %rsi\n  mov $0, %edx\n  call quasar_objc_lookup_super\n  QUASAR_RESTORE\n  mov 0(%rsi), %rsi\n  jmp *%r11\nQUASAR_END quasar_objc_msgSendSuper_stret\n");
asm("QUASAR_BEGIN quasar_objc_msgSendSuper2_stret\n  mov 8(%rsi), %r10\n  mov 8(%r10), %r10\n  test %r10, %r10\n  je 4f\n  QUASAR_PROBE %rdx, 4f\n  mov 0(%rsi), %rsi\n  jmp *8(%r11)\n4:\n  QUASAR_SAVE\n  mov %rsi, %rdi\n  mov %rdx, %rsi\n  mov $1, %edx\n  call quasar_objc_lookup_super\n  QUASAR_RESTORE\n  mov 0(%rsi), %rsi\n  jmp *%r11\nQUASAR_END quasar_objc_msgSendSuper2_stret\n");

asm("QUASAR_BEGIN quasar_objc_forward_entry\n  QUASAR_SAVE\n  lea 0(%rsp), %rdi\n  xor %esi, %esi\n  call quasar_objc_forward\n  mov 0(%rsp), %rax\n  mov 16(%rsp), %rdx\n  movaps 64(%rsp), %xmm0\n  movaps 80(%rsp), %xmm1\n  leave\n  ret\nQUASAR_END quasar_objc_forward_entry\n");
asm("QUASAR_BEGIN quasar_objc_forward_stret_entry\n  QUASAR_SAVE\n  lea 0(%rsp), %rdi\n  mov $1, %esi\n  call quasar_objc_forward\n  mov 0(%rsp), %rax\n  leave\n  ret\nQUASAR_END quasar_objc_forward_stret_entry\n");
asm("QUASAR_BEGIN quasar_objc_call_frame\n  push %rbp\n  mov %rsp, %rbp\n  push %rbx\n  push %r12\n  mov %rdi, %r12\n  mov %rsi, %rbx\n  mov 112(%rbx), %rcx\n  test $1, %cl\n  je 1f\n  sub $8, %rsp\n1:\n  test %rcx, %rcx\n  je 2f\n  mov 120(%rbx), %rax\n  pushq -8(%rax,%rcx,8)\n  dec %rcx\n  jmp 1b\n2:\n  movsd 48(%rbx), %xmm0\n  movsd 56(%rbx), %xmm1\n  movsd 64(%rbx), %xmm2\n  movsd 72(%rbx), %xmm3\n  movsd 80(%rbx), %xmm4\n  movsd 88(%rbx), %xmm5\n  movsd 96(%rbx), %xmm6\n  movsd 104(%rbx), %xmm7\n  mov 0(%rbx), %rdi\n  mov 8(%rbx), %rsi\n  mov 16(%rbx), %rdx\n  mov 24(%rbx), %rcx\n  mov 32(%rbx), %r8\n  mov 40(%rbx), %r9\n  mov $8, %eax\n  call *%r12\n  mov %rax, 128(%rbx)\n  mov %rdx, 136(%rbx)\n  movsd %xmm0, 144(%rbx)\n  movsd %xmm1, 152(%rbx)\n  lea -16(%rbp), %rsp\n  pop %r12\n  pop %rbx\n  pop %rbp\n  ret\nQUASAR_END quasar_objc_call_frame\n");

extern "C" {
    static u8 quasar_objc_msgSend;
    static u8 quasar_objc_msgSend_fpret;
    static u8 quasar_objc_msgSend_fp2ret;
    static u8 quasar_objc_msgSend_stret;
    static u8 quasar_objc_msgSendSuper;
    static u8 quasar_objc_msgSendSuper2;
    static u8 quasar_objc_msgSendSuper_stret;
    static u8 quasar_objc_msgSendSuper2_stret;
    static u8 quasar_objc_forward_entry;
    static u8 quasar_objc_forward_stret_entry;
    static u8 quasar_objc_call_frame;
    i32 gettid();
    void abort();
}

public u64 msgSend() { unsafe { return u64(addr(&quasar_objc_msgSend)); } }
public u64 msgSend_fpret() { unsafe { return u64(addr(&quasar_objc_msgSend_fpret)); } }
public u64 msgSend_fp2ret() { unsafe { return u64(addr(&quasar_objc_msgSend_fp2ret)); } }
public u64 msgSend_stret() { unsafe { return u64(addr(&quasar_objc_msgSend_stret)); } }
public u64 msgSendSuper() { unsafe { return u64(addr(&quasar_objc_msgSendSuper)); } }
public u64 msgSendSuper2() { unsafe { return u64(addr(&quasar_objc_msgSendSuper2)); } }
public u64 msgSendSuper_stret() { unsafe { return u64(addr(&quasar_objc_msgSendSuper_stret)); } }
public u64 msgSendSuper2_stret() { unsafe { return u64(addr(&quasar_objc_msgSendSuper2_stret)); } }

// Threads waiting for another thread's +initialize.
static const condvar INIT_DONE = {};

// ---- the slow path ------------------------------------------------------------------

// slot: where the sender saved the receiver's register, so that
// forwarding can replace the receiver.
extern "C" u64 quasar_objc_lookup(u64 receiver, u64 sel, u64 slot) {
    return find(receiver, classes.isa(receiver), sel, slot, 0, false);
}
// The same for objc_msgSend_stret (the receiver's register is rsi).
extern "C" u64 quasar_objc_lookup_stret(u64 receiver, u64 sel, u64 slot) {
    return find(receiver, classes.isa(receiver), sel, slot, 0, true);
}

extern "C" u64 quasar_objc_lookup_super(u64 sup, u64 sel, u64 second) {
    u64 receiver = classes.rd(sup);
    u64 c = classes.rd(sup + 8);
    if (second != 0) {
        if (!classes.is_class(c)) unknown_class(receiver, c);
        c = classes.superclass(c);
    }
    if (c == 0) unrecognized(receiver, sel);
    return implementation(receiver, c, sel);
}

// The implementation for a message from host code: the cache first,
// without a lock, then the slow path.
public u64 imp_for(u64 receiver, u64 sel) {
    u64 c = classes.isa(receiver);
    if (classes.is_class(c)) {
        u64 hit = classes.cache_find(classes.rd(classes.rd(c + 16)), sel);
        if (hit != 0) return hit;
    }
    return find(receiver, c, sel, 0, 0, false);
}

// Messages from host code (nil receivers return 0).
public u64 send0(u64 o, u64 sel) {
    if (o == 0) return 0;
    return base.call2(imp_for(o, sel), o, sel);
}
public u64 send1(u64 o, u64 sel, u64 a) {
    if (o == 0) return 0;
    return base.call3(imp_for(o, sel), o, sel, a);
}
public u64 send2(u64 o, u64 sel, u64 a, u64 b) {
    if (o == 0) return 0;
    return call4(imp_for(o, sel), o, sel, a, b);
}
public u64 call4(u64 f, u64 a, u64 b, u64 c, u64 d) {
    @callconv(c) u64 fn(u64, u64, u64, u64) p = quasar_objc_pick4;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, c, d); }
}
extern "C" u64 quasar_objc_pick4(u64 a, u64 b, u64 c, u64 d) { return a; }

// The implementation of sel for receiver after +initialize and the
// resolvers, or 0: what respondsToSelector: asks (no forwarding, no stop).
public u64 responds(u64 receiver, u64 sel) {
    if (receiver == 0) return 0;
    u64 c = classes.isa(receiver);
    if (!classes.is_class(c)) return 0;
    u64 target = class_of(receiver);
    if (!ready(target)) initialize(target);
    classes.LOCK.lock();
    u64 imp = classes.lookup(c, sel, false);
    classes.LOCK.unlock();
    if (imp == 0 && resolve(target, c, sel)) {
        classes.LOCK.lock();
        imp = classes.lookup(c, sel, false);
        classes.LOCK.unlock();
    }
    return imp;
}

bool ready(u64 c) {
    classes.LOCK.lock();
    bool r = initialized(c);
    classes.LOCK.unlock();
    return r;
}

// Built-in selectors this module sends.
static u64 SEL_FORWARD = 0;
static u64 SEL_DNR = 0;
u64 builtin(str name, u64* cell) {
    u64 v = 0;
    unsafe { v = atomic_load::<u64>(cell, acquire); }
    if (v != 0) return v;
    classes.LOCK.lock();
    v = classes.sel_intern_str(name);
    classes.LOCK.unlock();
    unsafe { atomic_store::<u64>(cell, v, release); }
    return v;
}

// implementation, then forwarding: forwardingTargetForSelector: (the
// receiver is replaced in the sender's saved registers at slot, and the
// search starts again for the new one), then doesNotRecognizeSelector:,
// then the stop of OD-9.
u64 find(u64 receiver, u64 c, u64 sel, u64 slot, u32 depth, bool stret) {
    u64 imp = implementation_or_0(receiver, c, sel);
    if (imp != 0) return imp;
    u64 fsel = 0;
    unsafe { fsel = builtin("forwardingTargetForSelector:", &mut SEL_FORWARD); }
    if (slot != 0 && depth < 16 && sel != fsel) {
        u64 f = 0;
        classes.LOCK.lock();
        if (classes.is_class(classes.isa(receiver))) f = classes.lookup(classes.isa(receiver), fsel, false);
        classes.LOCK.unlock();
        if (f != 0) {
            u64 t = base.call3(f, receiver, fsel, sel);
            if (t != 0 && t != receiver) {
                classes.wr(slot, t);
                return find(t, classes.isa(t), sel, slot, depth + 1, stret);
            }
        }
    }
    // With Foundation's forwarding installed, a message from a sender with
    // saved registers goes to the forwarding entry, which builds an
    // NSInvocation for -forwardInvocation: (or ends as below when the
    // receiver has no method signature for the selector).
    if (slot != 0 && forwarding() != 0) return stret ? msgForward_stret() : msgForward();
    not_recognized(receiver, sel);
    return 0;
}

// -doesNotRecognizeSelector: when the receiver's class has it, then the
// stop of OD-9.
public void not_recognized(u64 receiver, u64 sel) {
    u64 dsel = 0;
    unsafe { dsel = builtin("doesNotRecognizeSelector:", &mut SEL_DNR); }
    if (sel != dsel && receiver != 0 && classes.is_class(classes.isa(receiver))) {
        classes.LOCK.lock();
        u64 d = classes.lookup(classes.isa(receiver), dsel, false);
        classes.LOCK.unlock();
        if (d != 0) u64 ignored = base.call3(d, receiver, dsel, sel);
    }
    unrecognized(receiver, sel);
}

// The implementation of sel for receiver, looked up from class c (the
// receiver's class, or a superclass of it for super); the stop of OD-9
// when there is none.
public u64 implementation(u64 receiver, u64 c, u64 sel) {
    u64 imp = implementation_or_0(receiver, c, sel);
    if (imp == 0) unrecognized(receiver, sel);
    return imp;
}

// The same, 0 when there is none.
u64 implementation_or_0(u64 receiver, u64 c, u64 sel) {
    if (!classes.is_class(c)) unknown_class(receiver, c);
    u64 target = class_of(receiver);
    classes.LOCK.lock();
    bool ready = initialized(target);
    u64 imp = classes.lookup(c, sel, ready);
    classes.LOCK.unlock();
    if (!ready) {
        initialize(target);
        classes.LOCK.lock();
        imp = classes.lookup(c, sel, initialized(target));
        classes.LOCK.unlock();
    }
    if (imp != 0) return imp;
    if (resolve(target, c, sel)) {
        classes.LOCK.lock();
        imp = classes.lookup(c, sel, initialized(target));
        classes.LOCK.unlock();
        if (imp != 0) return imp;
    }
    return 0;
}

// The class whose +initialize a message to receiver needs: the receiver
// itself for a class, its class for an instance.
u64 class_of(u64 receiver) {
    u64 c = classes.isa(receiver);
    if (classes.is_meta(c)) return receiver;
    return c;
}

// LOCK held.
bool initialized(u64 c) {
    if (classes.state(c) is some(s)) {
        if ((s->flags & classes.META) != 0) return true;
        return (s->flags & classes.INITIALIZED) != 0;
    }
    return true;
}

// Runs +initialize for class c (its superclasses' first) unless that is
// done or under way. A thread that finds another one running it waits;
// the thread running it goes on (messages from +initialize to its own
// class).
public void initialize(u64 c) {
    if (!classes.is_class(c)) return;
    u64 sup = classes.superclass(c);
    if (sup != 0) initialize(sup);
    u64 me = 0;
    unsafe { me = u64(u32(gettid())); }
    classes.LOCK.lock();
    classes.State& s = classes.state(c).unwrap();
    while (true) {
        if ((s->flags & (classes.INITIALIZED | classes.META)) != 0) {
            classes.LOCK.unlock();
            return;
        }
        if ((s->flags & classes.INITIALIZING) == 0) break;
        if (s->init_thread == me) {
            classes.LOCK.unlock();
            return;
        }
        INIT_DONE.wait(&classes.LOCK);
    }
    s->flags = s->flags | classes.INITIALIZING;
    s->init_thread = me;
    u64 sel = classes.tables()->sel_initialize;
    // +initialize is inherited: a class without its own runs its
    // superclass's again, as on macOS.
    u64 imp = classes.lookup(classes.isa(c), sel, false);
    classes.LOCK.unlock();
    if (imp != 0) base.call2(imp, c, sel);
    classes.LOCK.lock();
    s->flags = (s->flags & ~classes.INITIALIZING) | classes.INITIALIZED;
    s->init_thread = 0;
    INIT_DONE.notify_all();
    classes.LOCK.unlock();
}

// Asks the class to add a method for sel: +resolveClassMethod: when c is
// a metaclass, else +resolveInstanceMethod:. Whether it was asked.
bool resolve(u64 target, u64 c, u64 sel) {
    classes.LOCK.lock();
    bool meta = classes.is_meta(c);
    u64 rsel = meta ? classes.tables()->sel_resolve_class : classes.tables()->sel_resolve_instance;
    u64 cls = meta ? target : c;
    u64 imp = 0;
    if (rsel != sel && classes.is_class(cls)) imp = classes.lookup(classes.isa(cls), rsel, false);
    classes.LOCK.unlock();
    if (imp == 0) return false;
    base.call3(imp, cls, rsel, sel);
    return true;
}

// ---- stopping -----------------------------------------------------------------------

// OD-9 and OD-7: an unknown selector ends the program as an uncaught
// NSInvalidArgumentException does on macOS.
public void unrecognized(u64 receiver, u64 sel) {
    u64 c = classes.isa(receiver);
    bool cls = classes.is_meta(c);
    str name = cls ? classes.name(receiver) : classes.name(c);
    io.eprintln("{}[{} {}]: unrecognized selector sent to {} 0x{:x}", cls ? "+" : "-", name, classes.cstr(sel), cls ? "class" : "instance", receiver);
    io.eprintln("*** Terminating app due to uncaught exception 'NSInvalidArgumentException', reason: '{}[{} {}]: unrecognized selector sent to {} 0x{:x}'",
                cls ? "+" : "-", name, classes.cstr(sel), cls ? "class" : "instance", receiver);
    unsafe { abort(); }
}

// ---- forwarding ---------------------------------------------------------------------

// _objc_msgForward and _objc_msgForward_stret: what
// class_getMethodImplementation gives for a selector nothing implements,
// and where the slow path sends a message nothing implements once
// Foundation has set its forwarding handler. The entry saves the argument
// registers in the slow path's 192-byte frame (the caller's stack
// arguments start 208 bytes above it) and calls quasar_objc_forward with
// the frame; the handler writes the return value back into the frame
// (rax at 0, rdx at 16, xmm0 at 64, xmm1 at 80), which the entry loads
// before returning. The _stret entry returns the buffer (rdi).
static u64 FORWARD = 0;

// Foundation's handler: handler(frame, stret) returns 1 when it forwarded
// the message, 0 when the receiver has no method signature for it.
public void set_forwarding(u64 handler) { unsafe { atomic_store::<u64>(&mut FORWARD, handler, release); } }
public u64 forwarding() { unsafe { return atomic_load::<u64>(&FORWARD, acquire); } }

extern "C" void quasar_objc_forward(u64 frame, u64 stret) {
    u64 receiver = classes.rd(frame + (stret != 0 ? 8 : 0));
    u64 sel = classes.rd(frame + (stret != 0 ? 16 : 8));
    u64 h = forwarding();
    if (h != 0 && receiver != 0 && base.call2(h, frame, stret) != 0) return;
    not_recognized(receiver, sel);
}

public u64 msgForward() { unsafe { return u64(addr(&quasar_objc_forward_entry)); } }
public u64 msgForward_stret() { unsafe { return u64(addr(&quasar_objc_forward_stret_entry)); } }

// Calls function f with the System V call block b (160 bytes): integer
// registers rdi..r9 at 0..40, the low halves of xmm0..xmm7 at 48..104,
// the number of stack words at 112 and their address at 120; the call
// leaves rax at 128, rdx at 136, xmm0 at 144 and xmm1 at 152.
public void call_frame(u64 f, u64 b) {
    @callconv(c) void fn(u64, u64) p = quasar_objc_call_frame_type;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = u64(addr(&quasar_objc_call_frame));
        p(f, b);
    }
}
extern "C" void quasar_objc_call_frame_type(u64 f, u64 b) {}

// Stops the program: "objc: what 'name'".
public void fatal(str what, u64 name) {
    io.eprintln("objc: {} '{}'", what, classes.cstr(name));
    unsafe { abort(); }
}

// objc_storeWeak and objc_initWeak of an object being deallocated, or of
// one whose class answers NO to allowsWeakReference, end the program with
// macOS's message.
public void weak_refused(u64 o) {
    io.eprintln("objc: Cannot form weak reference to instance (0x{:x}) of class {}. It is possible that this object was over-released, or is in the process of deallocation.",
                o, classes.name(classes.isa(o)));
    unsafe { abort(); }
}

void unknown_class(u64 receiver, u64 c) {
    io.eprintln("quasar: Objective-C: message sent to 0x{:x}, whose class (0x{:x}) the Objective-C runtime does not know", receiver, c);
    unsafe { abort(); }
}

// objc_exception_throw (OD-7): nothing can catch it before the unwinder
// (O6), so it ends the program as an uncaught exception. NSException's
// name and reason come with Foundation's classes (O5).
// What prints an uncaught NSException (set by Foundation's classes,
// objc.fbase): it returns 0 when the object is not one.
static u64 UNCAUGHT = 0;
public void set_uncaught(u64 f) { unsafe { UNCAUGHT = f; } }

public extern "C" void quasar_objc_exception_throw(u64 exception) {
    u64 f = 0;
    unsafe { f = UNCAUGHT; }
    if (f != 0 && exception != 0 && base.call1(f, exception) != 0) {
        unsafe { abort(); }
    }
    str name = exception != 0 && classes.is_class(classes.isa(exception)) ? classes.name(classes.isa(exception)) : "?";
    io.eprintln("*** Terminating app due to uncaught exception of class '{}'", name);
    unsafe { abort(); }
}

// __Unwind_Resume and ___objc_personality_v0 (OD-7): reached only while an
// exception unwinds, which cannot happen until the unwinder exists.
public extern "C" void quasar_objc_unwind_resume(u64 exception) {
    io.eprintln("quasar: _Unwind_Resume was called, but Quasar does not unwind exceptions yet (LANGUAGE_DECISIONS.md LD-004)");
    unsafe { abort(); }
}

public extern "C" i32 quasar_objc_personality(i32 version, i32 actions, u64 cls, u64 exception, u64 context) {
    io.eprintln("quasar: the Objective-C exception personality was called, but Quasar does not unwind exceptions yet (LANGUAGE_DECISIONS.md LD-004)");
    unsafe { abort(); }
    return 0;
}
