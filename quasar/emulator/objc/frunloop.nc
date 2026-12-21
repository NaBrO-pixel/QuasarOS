// emulator.objc.frunloop: NSRunLoop and NSTimer (docs/FOUNDATION.md F5b)
// over CFRunLoop (libraries/cf/runloop.nc). NSTimer is toll-free bridged
// with CFRunLoopTimer: __NSCFTimer is the CF type's class slot. An
// NSRunLoop wraps its thread's CFRunLoop; there is one per run loop, kept
// for the life of the process. This module also gives the run loop its
// block runtime and the main dispatch queue (objc/gcd.nc).
//
// A target-and-selector timer retains its target and user info until it
// is invalidated (a one-shot timer is invalidated after it fires), and
// sends the selector with the timer as the argument; a block timer calls
// the block with the timer. A repeating timer's interval of 0 or less is
// 0.1 ms, as Apple documents.
@mode(controlled) module emulator.objc.frunloop;
import emulator.libraries.cf.base;
import emulator.libraries.cf.date;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.gcd;
import emulator.objc.nsobject;

f64 now() { return object.quasar_CFAbsoluteTimeGetCurrent(); }
constexpr f64 FOREVER = 1.0e10;

// ---- NSRunLoop ------------------------------------------------------------------------------

static u64 WRAP_LOCK = 0;
// The NSRunLoop of CF run loop rl (made once; never freed).
u64 wrap(u64 rl) {
    unsafe { while (atomic_cas::<u64>(&mut WRAP_LOCK, 0, 1, seq_cst, seq_cst) != 0) {} }
    u64 w = runloop.wrapper(rl);
    if (w == 0) {
        w = nsobject.create(fbase.cls(fbase.NSRUNLOOP), 0);
        base.store64(w + 8, rl);
        runloop.set_wrapper(rl, w);
    }
    unsafe { atomic_store::<u64>(&mut WRAP_LOCK, 0, seq_cst); }
    return w;
}
u64 loop_of(u64 w) { return base.load64(w + 8); }

extern "C" u64 quasar_NSRunLoop_currentRunLoop(u64 c, u64 cmd) { return wrap(runloop.quasar_CFRunLoopGetCurrent()); }
extern "C" u64 quasar_NSRunLoop_mainRunLoop(u64 c, u64 cmd) { return wrap(runloop.quasar_CFRunLoopGetMain()); }
extern "C" u64 quasar_NSRunLoop_getCFRunLoop(u64 w, u64 cmd) { return loop_of(w); }
extern "C" u64 quasar_NSRunLoop_currentMode(u64 w, u64 cmd) {
    u64 m = runloop.quasar_CFRunLoopCopyCurrentMode(loop_of(w));
    return m == 0 ? 0 : fbase.ar(m);
}
extern "C" void quasar_NSRunLoop_addTimer(u64 w, u64 cmd, u64 t, u64 mode) {
    if (!runloop.is_timer(t)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSRunLoop addTimer:forMode:]: the timer is nil or not a timer");
    if (mode == 0 || !string.is_string(mode)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSRunLoop addTimer:forMode:]: nil mode");
    runloop.quasar_CFRunLoopAddTimer(loop_of(w), t, mode);
}
// One run of the loop in mode until limit (an NSDate), returning after an
// input source; inside an autorelease pool. The CF result.
i32 run_once(u64 w, u64 mode, u64 limit) {
    f64 secs = limit == 0 ? 0.0 : date.time(limit) - now();
    if (secs < 0.0) secs = 0.0;
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    i32 r = runloop.run_in(loop_of(w), mode, secs, true);
    arc.quasar_objc_autoreleasePoolPop(pool);
    return r;
}
// NO when the mode has no sources or timers, so the run loop could not
// be started (Apple's documentation); YES when it ran, even if the mode
// became empty while it ran.
extern "C" u8 quasar_NSRunLoop_runModeBeforeDate(u64 w, u64 cmd, u64 mode, u64 limit) {
    if (mode == 0 || !string.is_string(mode)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSRunLoop runMode:beforeDate:]: nil mode");
    if (runloop.is_empty(loop_of(w), mode)) return 0;
    i32 r = run_once(w, mode, limit);
    return 1;
}
extern "C" void quasar_NSRunLoop_acceptInput(u64 w, u64 cmd, u64 mode, u64 limit) {
    if (mode == 0 || !string.is_string(mode)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSRunLoop acceptInputForMode:beforeDate:]: nil mode");
    i32 r = run_once(w, mode, limit);
}
// Until limit, or until the default mode has nothing left.
extern "C" void quasar_NSRunLoop_runUntilDate(u64 w, u64 cmd, u64 limit) {
    f64 end = limit == 0 ? now() : date.time(limit);
    while (now() < end) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        i32 r = runloop.run_in(loop_of(w), runloop.default_mode(), end - now(), true);
        arc.quasar_objc_autoreleasePoolPop(pool);
        if (r == runloop.FINISHED) return;
    }
}
// For ever, while the default mode has sources or timers.
extern "C" void quasar_NSRunLoop_run(u64 w, u64 cmd) {
    while (true) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        i32 r = runloop.run_in(loop_of(w), runloop.default_mode(), FOREVER, true);
        arc.quasar_objc_autoreleasePoolPop(pool);
        if (r == runloop.FINISHED) return;
    }
}
extern "C" u64 quasar_NSRunLoop_limitDateForMode(u64 w, u64 cmd, u64 mode) {
    f64 t = runloop.quasar_CFRunLoopGetNextTimerFireDate(loop_of(w), mode);
    return t == 0.0 ? 0 : fbase.ar(date.make(t));
}
extern "C" void quasar_NSRunLoop_performBlock(u64 w, u64 cmd, u64 b) {
    runloop.quasar_CFRunLoopPerformBlock(loop_of(w), runloop.common_modes(), b);
    runloop.quasar_CFRunLoopWakeUp(loop_of(w));
}
extern "C" void quasar_NSRunLoop_performInModes(u64 w, u64 cmd, u64 modes, u64 b) {
    runloop.quasar_CFRunLoopPerformBlock(loop_of(w), modes, b);
    runloop.quasar_CFRunLoopWakeUp(loop_of(w));
}
// One NSRunLoop per thread, kept: retain and release do nothing.
extern "C" u64 quasar_NSRunLoop_retain(u64 w, u64 cmd) { return w; }
extern "C" void quasar_NSRunLoop_release(u64 w, u64 cmd) {}

// ---- NSTimer --------------------------------------------------------------------------------
//
// A timer's context info is a record: +0 target (retained), +8 selector,
// +16 user info (retained), +24 a copied block or 0. It is freed when the
// timer is invalidated (the context's release callback).

extern "C" void quasar_fnd_timer_record_release(u64 r) {
    if (base.load64(r) != 0) arc.quasar_objc_release(base.load64(r));
    if (base.load64(r + 16) != 0) arc.quasar_objc_release(base.load64(r + 16));
    if (base.load64(r + 24) != 0) blocks.quasar_Block_release(base.load64(r + 24));
    base.mem_free(r);
}
// The callout: the record's fields are kept for the call (the callout may
// invalidate the timer, which frees the record).
extern "C" void quasar_fnd_timer_fire(u64 t, u64 r) {
    if (r == 0) return;
    u64 b = base.load64(r + 24);
    if (b != 0) {
        u64 kept = blocks.quasar_Block_copy(b);
        u64 x = base.call2(base.load64(kept + 16), kept, t);
        blocks.quasar_Block_release(kept);
        return;
    }
    u64 target = arc.quasar_objc_retain(base.load64(r));
    u64 sel = base.load64(r + 8);
    object.retain(t);
    u64 x = dispatch.send1(target, sel, t);
    object.release(t);
    arc.quasar_objc_release(target);
}

u64 make(f64 fire, f64 interval, bool repeats, u64 target, u64 sel, u64 info, u64 b) {
    u64 r = base.mem_zalloc(32);
    if (target != 0) base.store64(r, arc.quasar_objc_retain(target));
    base.store64(r + 8, sel);
    if (info != 0) base.store64(r + 16, arc.quasar_objc_retain(info));
    if (b != 0) base.store64(r + 24, blocks.quasar_Block_copy(b));
    u64[5] ctx = {0, r, 0, base.fn_addr(quasar_fnd_timer_record_release), 0};
    f64 iv = 0.0;
    if (repeats) iv = interval > 0.0 ? interval : 0.0001;
    unsafe { return runloop.make_timer(fire, iv, 0, base.fn_addr(quasar_fnd_timer_fire), u64(addr(&ctx[0]))); }
}
void need_target(u64 target, u64 sel, str what) {
    if (target == 0 || sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
void need_block(u64 b, str what) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
void schedule(u64 t) {
    runloop.quasar_CFRunLoopAddTimer(runloop.quasar_CFRunLoopGetCurrent(), t, runloop.default_mode());
}

extern "C" u64 quasar_NSTimer_timerTarget(u64 c, u64 cmd, f64 s, u64 target, u64 sel, u64 info, u8 repeats) {
    need_target(target, sel, "*** +[NSTimer timerWithTimeInterval:target:selector:userInfo:repeats:]: nil target or selector");
    return fbase.ar(make(now() + s, s, repeats != 0, target, sel, info, 0));
}
extern "C" u64 quasar_NSTimer_scheduledTarget(u64 c, u64 cmd, f64 s, u64 target, u64 sel, u64 info, u8 repeats) {
    need_target(target, sel, "*** +[NSTimer scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:]: nil target or selector");
    u64 t = make(now() + s, s, repeats != 0, target, sel, info, 0);
    schedule(t);
    return fbase.ar(t);
}
extern "C" u64 quasar_NSTimer_timerBlock(u64 c, u64 cmd, f64 s, u8 repeats, u64 b) {
    need_block(b, "*** +[NSTimer timerWithTimeInterval:repeats:block:]: nil block");
    return fbase.ar(make(now() + s, s, repeats != 0, 0, 0, 0, b));
}
extern "C" u64 quasar_NSTimer_scheduledBlock(u64 c, u64 cmd, f64 s, u8 repeats, u64 b) {
    need_block(b, "*** +[NSTimer scheduledTimerWithTimeInterval:repeats:block:]: nil block");
    u64 t = make(now() + s, s, repeats != 0, 0, 0, 0, b);
    schedule(t);
    return fbase.ar(t);
}
extern "C" u64 quasar_NSTimer_initTarget(u64 o, u64 cmd, u64 when, f64 s, u64 target, u64 sel, u64 info, u8 repeats) {
    fbase.drop(o);
    need_target(target, sel, "*** -[NSTimer initWithFireDate:interval:target:selector:userInfo:repeats:]: nil target or selector");
    return make(when != 0 ? date.time(when) : now(), s, repeats != 0, target, sel, info, 0);
}
extern "C" u64 quasar_NSTimer_initBlock(u64 o, u64 cmd, u64 when, f64 s, u8 repeats, u64 b) {
    fbase.drop(o);
    need_block(b, "*** -[NSTimer initWithFireDate:interval:repeats:block:]: nil block");
    return make(when != 0 ? date.time(when) : now(), s, repeats != 0, 0, 0, 0, b);
}
// Fires now without changing the schedule; a one-shot timer is
// invalidated.
extern "C" void quasar_NSTimer_fire(u64 t, u64 cmd) {
    if (runloop.quasar_CFRunLoopTimerIsValid(t) == 0) return;
    u64[5] ctx = {};
    unsafe { runloop.quasar_CFRunLoopTimerGetContext(t, u64(addr(&ctx[0]))); }
    object.retain(t);
    quasar_fnd_timer_fire(t, ctx[1]);
    if (runloop.quasar_CFRunLoopTimerDoesRepeat(t) == 0) runloop.quasar_CFRunLoopTimerInvalidate(t);
    object.release(t);
}
extern "C" void quasar_NSTimer_invalidate(u64 t, u64 cmd) { runloop.quasar_CFRunLoopTimerInvalidate(t); }
extern "C" u8 quasar_NSTimer_isValid(u64 t, u64 cmd) { return runloop.quasar_CFRunLoopTimerIsValid(t); }
extern "C" u64 quasar_NSTimer_fireDate(u64 t, u64 cmd) { return fbase.ar(date.make(runloop.quasar_CFRunLoopTimerGetNextFireDate(t))); }
extern "C" void quasar_NSTimer_setFireDate(u64 t, u64 cmd, u64 d) {
    if (!date.is_date(d)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTimer setFireDate:]: nil date");
    runloop.quasar_CFRunLoopTimerSetNextFireDate(t, date.time(d));
}
// 0 for a one-shot timer, as Apple documents.
extern "C" f64 quasar_NSTimer_timeInterval(u64 t, u64 cmd) { return runloop.quasar_CFRunLoopTimerGetInterval(t); }
extern "C" u64 quasar_NSTimer_userInfo(u64 t, u64 cmd) {
    u64[5] ctx = {};
    unsafe { runloop.quasar_CFRunLoopTimerGetContext(t, u64(addr(&ctx[0]))); }
    return ctx[1] == 0 ? 0 : base.load64(ctx[1] + 16);
}
extern "C" f64 quasar_NSTimer_tolerance(u64 t, u64 cmd) { return runloop.quasar_CFRunLoopTimerGetTolerance(t); }
extern "C" void quasar_NSTimer_setTolerance(u64 t, u64 cmd, f64 v) { runloop.quasar_CFRunLoopTimerSetTolerance(t, v); }

// ---- the main queue -------------------------------------------------------------------------

extern "C" u64 quasar_fnd_drain_main(u64 limit) { return gcd.drain_main(limit); }

// ---- symbols --------------------------------------------------------------------------------

static u64[2] CELLS = {};
public constexpr u32 COUNT = 2;
public str<'static> symbol_name(u32 i) { return i == 0 ? "_NSDefaultRunLoopMode" : "_NSRunLoopCommonModes"; }
public u64 address(u32 i) {
    unsafe {
        CELLS[0] = runloop.default_mode();
        CELLS[1] = runloop.common_modes();
        return u64(addr(&CELLS[usize(i)]));
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    runloop.set_hooks(base.fn_addr(blocks.quasar_Block_copy), base.fn_addr(blocks.quasar_Block_release), base.fn_addr(quasar_fnd_drain_main));
    u64 root = nsobject.class_object();
    u64 r = fbase.define("NSRunLoop", root, 0, 16);
    fbase.set_cls(fbase.NSRUNLOOP, r);
    fbase.cm(r, "currentRunLoop", "@16@0:8", base.fn_addr(quasar_NSRunLoop_currentRunLoop));
    fbase.cm(r, "mainRunLoop", "@16@0:8", base.fn_addr(quasar_NSRunLoop_mainRunLoop));
    fbase.im(r, "getCFRunLoop", "^v16@0:8", base.fn_addr(quasar_NSRunLoop_getCFRunLoop));
    fbase.im(r, "currentMode", "@16@0:8", base.fn_addr(quasar_NSRunLoop_currentMode));
    fbase.im(r, "addTimer:forMode:", "v32@0:8@16@24", base.fn_addr(quasar_NSRunLoop_addTimer));
    fbase.im(r, "runMode:beforeDate:", "c32@0:8@16@24", base.fn_addr(quasar_NSRunLoop_runModeBeforeDate));
    fbase.im(r, "acceptInputForMode:beforeDate:", "v32@0:8@16@24", base.fn_addr(quasar_NSRunLoop_acceptInput));
    fbase.im(r, "runUntilDate:", "v24@0:8@16", base.fn_addr(quasar_NSRunLoop_runUntilDate));
    fbase.im(r, "run", "v16@0:8", base.fn_addr(quasar_NSRunLoop_run));
    fbase.im(r, "limitDateForMode:", "@24@0:8@16", base.fn_addr(quasar_NSRunLoop_limitDateForMode));
    fbase.im(r, "performBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSRunLoop_performBlock));
    fbase.im(r, "performInModes:block:", "v32@0:8@16@?24", base.fn_addr(quasar_NSRunLoop_performInModes));
    fbase.im(r, "retain", "@16@0:8", base.fn_addr(quasar_NSRunLoop_retain));
    fbase.im(r, "release", "v16@0:8", base.fn_addr(quasar_NSRunLoop_release));
    fbase.im(r, "autorelease", "@16@0:8", base.fn_addr(quasar_NSRunLoop_retain));

    u64 t = fbase.define("NSTimer", root, 0, 8);
    u64 ct = fbase.define("__NSCFTimer", t, base.class_word(runloop.TYPE_TIMER), 8);
    fbase.set_cls(fbase.NSTIMER, t);
    fbase.set_cls(fbase.NSCFTIMER, ct);
    fbase.bridged(ct);
    fbase.cm(t, "timerWithTimeInterval:target:selector:userInfo:repeats:", "@52@0:8d16@24:32@40c48", base.fn_addr(quasar_NSTimer_timerTarget));
    fbase.cm(t, "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", "@52@0:8d16@24:32@40c48", base.fn_addr(quasar_NSTimer_scheduledTarget));
    fbase.cm(t, "timerWithTimeInterval:repeats:block:", "@36@0:8d16c24@?28", base.fn_addr(quasar_NSTimer_timerBlock));
    fbase.cm(t, "scheduledTimerWithTimeInterval:repeats:block:", "@36@0:8d16c24@?28", base.fn_addr(quasar_NSTimer_scheduledBlock));
    fbase.im(t, "initWithFireDate:interval:target:selector:userInfo:repeats:", "@60@0:8@16d24@32:40@48c56", base.fn_addr(quasar_NSTimer_initTarget));
    fbase.im(t, "initWithFireDate:interval:repeats:block:", "@44@0:8@16d24c32@?36", base.fn_addr(quasar_NSTimer_initBlock));
    fbase.im(t, "fire", "v16@0:8", base.fn_addr(quasar_NSTimer_fire));
    fbase.im(t, "invalidate", "v16@0:8", base.fn_addr(quasar_NSTimer_invalidate));
    fbase.im(t, "isValid", "c16@0:8", base.fn_addr(quasar_NSTimer_isValid));
    fbase.im(t, "fireDate", "@16@0:8", base.fn_addr(quasar_NSTimer_fireDate));
    fbase.im(t, "setFireDate:", "v24@0:8@16", base.fn_addr(quasar_NSTimer_setFireDate));
    fbase.im(t, "timeInterval", "d16@0:8", base.fn_addr(quasar_NSTimer_timeInterval));
    fbase.im(t, "userInfo", "@16@0:8", base.fn_addr(quasar_NSTimer_userInfo));
    fbase.im(t, "tolerance", "d16@0:8", base.fn_addr(quasar_NSTimer_tolerance));
    fbase.im(t, "setTolerance:", "v24@0:8d16", base.fn_addr(quasar_NSTimer_setTolerance));
}
