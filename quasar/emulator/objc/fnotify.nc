// emulator.objc.fnotify: NSNotification and NSNotificationCenter
// (docs/FOUNDATION.md F5c), from Apple's documentation.
//
// A center keeps its observers in registration order and delivers a
// notification synchronously, on the posting thread, to each observer
// whose name (nil: any) and object (nil: any; compared by identity) match.
// Selector observers are not retained: they are held weakly, so one that
// is deallocated without being removed is skipped and forgotten (as since
// macOS 10.11). Block observers return a token, retained by the center
// until it is removed. An observer removed while a notification is being
// delivered does not receive it if it has not yet. The default center is
// made at first use and never freed.
//
// addObserverForName:object:queue:usingBlock: with a queue runs the block
// on that operation queue (objc/foperation.nc) and waits for it, as Apple
// documents; with nil, on the posting thread.
@mode(controlled) module emulator.objc.fnotify;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

extern "C" {
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
}

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

// ---- NSNotification: +8 name, +16 object, +24 user info (all retained) -------------------------

constexpr u32 NOTE_SIZE = 32;
static u64 C_NOTE = 0;
static u64 C_CENTER = 0;
static u64 C_TOKEN = 0;
u64 note_class() { unsafe { return C_NOTE; } }

void need_name(u64 name, str what) {
    if (name == 0 || !string.is_string(name)) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
// A new notification (+1).
public u64 make_note(u64 name, u64 obj, u64 info) {
    u64 n = nsobject.create(note_class(), 0);
    wr(n, 8, string.quasar_CFStringCreateCopy(0, name));
    if (obj != 0) wr(n, 16, arc.quasar_objc_retain(obj));
    if (info != 0) wr(n, 24, arc.quasar_objc_retain(info));
    return n;
}
extern "C" u64 quasar_NSNotification_withNameObject(u64 c, u64 cmd, u64 name, u64 obj) {
    need_name(name, "*** +[NSNotification notificationWithName:object:]: nil name");
    return fbase.ar(make_note(name, obj, 0));
}
extern "C" u64 quasar_NSNotification_withNameObjectInfo(u64 c, u64 cmd, u64 name, u64 obj, u64 info) {
    need_name(name, "*** +[NSNotification notificationWithName:object:userInfo:]: nil name");
    return fbase.ar(make_note(name, obj, info));
}
extern "C" u64 quasar_NSNotification_init(u64 n, u64 cmd) {
    fbase.release(n);
    fbase.raise(fbase.GENERIC, "*** -[NSNotification init]: use initWithName:object:userInfo: or the class methods");
    return 0;
}
extern "C" u64 quasar_NSNotification_initWithName(u64 n, u64 cmd, u64 name, u64 obj, u64 info) {
    if (name == 0 || !string.is_string(name)) {
        fbase.release(n);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotification initWithName:object:userInfo:]: nil name");
    }
    wr(n, 8, string.quasar_CFStringCreateCopy(0, name));
    if (obj != 0) wr(n, 16, arc.quasar_objc_retain(obj));
    if (info != 0) wr(n, 24, arc.quasar_objc_retain(info));
    return n;
}
extern "C" u64 quasar_NSNotification_name(u64 n, u64 cmd) { return rd(n, 8); }
extern "C" u64 quasar_NSNotification_object(u64 n, u64 cmd) { return rd(n, 16); }
extern "C" u64 quasar_NSNotification_userInfo(u64 n, u64 cmd) { return rd(n, 24); }
extern "C" void quasar_NSNotification_dealloc(u64 n, u64 cmd) {
    if (rd(n, 8) != 0) object.release(rd(n, 8));
    if (rd(n, 16) != 0) arc.quasar_objc_release(rd(n, 16));
    if (rd(n, 24) != 0) arc.quasar_objc_release(rd(n, 24));
    nsobject.dispose(n);
}
extern "C" u64 quasar_NSNotification_copy(u64 n, u64 cmd) { return arc.quasar_objc_retain(n); }
extern "C" u64 quasar_NSNotification_copyWithZone(u64 n, u64 cmd, u64 z) { return arc.quasar_objc_retain(n); }

// ---- NSNotificationCenter -------------------------------------------------------------------
//
// A center: +8 its lock (a malloc'd mutex), +16 its observers, +24 their
// count, +32 capacity. An observer record (80 bytes, malloc'd): +0 a weak
// reference to the observer (selector form) or the token (block form,
// retained), +8 the selector, +16 the name (a copy, or 0), +24 the object
// (not retained), +32 1 selector, 2 block, +40 the copied block, +48 the
// queue (retained, or 0), +56 removed, +64 the number of posts delivering
// to it, +72 the observer's address (what removeObserver: compares).
// Removed and the count change only under the center's lock; a record
// is freed by whichever of its removal and its last delivery comes last.

constexpr u32 CENTER_SIZE = 40;
constexpr u64 K_SELECTOR = 1;
constexpr u64 K_BLOCK = 2;

static u64 DEFAULT = 0;
static u64 DEFAULT_LOCK = 0;
// Delivery through an operation queue (set by objc/foperation.nc):
// call3(QUEUE_RUN, queue, function, context) runs function(context) on
// the queue and waits for it.
static u64 QUEUE_RUN = 0;
public void set_queue_run(u64 f) { unsafe { QUEUE_RUN = f; } }
u64 queue_run() { unsafe { return QUEUE_RUN; } }

void center_init(u64 c) {
    u64 m = base.mem_zalloc(64);
    unsafe { u64 ignored = u64(pthread_mutex_init(ptr_from_addr::<u8>(usize(m)), null)); }
    wr(c, 8, m);
}
void lock(u64 c) { unsafe { u64 ignored = u64(pthread_mutex_lock(ptr_from_addr::<u8>(usize(rd(c, 8))))); } }
void unlock(u64 c) { unsafe { u64 ignored = u64(pthread_mutex_unlock(ptr_from_addr::<u8>(usize(rd(c, 8))))); } }

public u64 default_center() {
    unsafe {
        if (atomic_load::<u64>(&mut DEFAULT, acquire) != 0) return DEFAULT;
        while (atomic_cas::<u64>(&mut DEFAULT_LOCK, 0, 1, seq_cst, seq_cst) != 0) {}
        if (DEFAULT == 0) {
            u64 c = nsobject.create(C_CENTER, 0);
            center_init(c);
            atomic_store::<u64>(&mut DEFAULT, c, release);
        }
        atomic_store::<u64>(&mut DEFAULT_LOCK, 0, seq_cst);
        return DEFAULT;
    }
}
extern "C" u64 quasar_NSNotificationCenter_defaultCenter(u64 c, u64 cmd) { return default_center(); }
extern "C" u64 quasar_NSNotificationCenter_init(u64 c, u64 cmd) {
    center_init(c);
    return c;
}
// The default center is kept: retain and release do nothing to it.
extern "C" u64 quasar_NSNotificationCenter_retain(u64 c, u64 cmd) {
    if (c == default_center()) return c;
    return nsobject.retain(c);
}
extern "C" void quasar_NSNotificationCenter_release(u64 c, u64 cmd) {
    if (c == default_center()) return;
    nsobject.release(c);
}
extern "C" void quasar_NSNotificationCenter_dealloc(u64 c, u64 cmd) {
    // No post can be running: a post's sender holds the center.
    for (u64 i = 0; i < rd(c, 24); i++) drop_record(base.load64(rd(c, 16) + i * 8));
    if (rd(c, 16) != 0) base.mem_free(rd(c, 16));
    if (rd(c, 8) != 0) base.mem_free(rd(c, 8));
    nsobject.dispose(c);
}

// Frees record r (its references released).
void drop_record(u64 r) {
    if (rd(r, 32) == K_SELECTOR) {
        arc.quasar_objc_destroyWeak(r);
    } else {
        arc.quasar_objc_release(rd(r, 0));
        if (rd(r, 40) != 0) blocks.quasar_Block_release(rd(r, 40));
        if (rd(r, 48) != 0) arc.quasar_objc_release(rd(r, 48));
    }
    if (rd(r, 16) != 0) object.release(rd(r, 16));
    base.mem_free(r);
}
void append(u64 c, u64 r) {
    lock(c);
    u64 n = rd(c, 24);
    if (n == rd(c, 32)) {
        u64 cap = n == 0 ? 8 : n * 2;
        wr(c, 16, rd(c, 16) == 0 ? base.mem_alloc(usize(cap * 8)) : base.mem_grow(rd(c, 16), usize(cap * 8)));
        wr(c, 32, cap);
    }
    base.store64(rd(c, 16) + n * 8, r);
    wr(c, 24, n + 1);
    unlock(c);
}

extern "C" void quasar_NSNotificationCenter_addObserver(u64 c, u64 cmd, u64 obs, u64 sel, u64 name, u64 obj) {
    if (obs == 0 || sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotificationCenter addObserver:selector:name:object:]: nil observer or selector");
    u64 r = base.mem_zalloc(80);
    u64 w = arc.quasar_objc_initWeak(r, obs);
    wr(r, 8, sel);
    if (name != 0) wr(r, 16, string.quasar_CFStringCreateCopy(0, name));
    wr(r, 24, obj);
    wr(r, 32, K_SELECTOR);
    wr(r, 72, obs);
    append(c, r);
}
extern "C" u64 quasar_NSNotificationCenter_addObserverBlock(u64 c, u64 cmd, u64 name, u64 obj, u64 queue, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotificationCenter addObserverForName:object:queue:usingBlock:]: nil block");
    if (queue != 0 && queue_run() == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotificationCenter addObserverForName:object:queue:usingBlock:]: operation queues are not available");
    u64 token = nsobject.create(token_class(), 0);
    u64 r = base.mem_zalloc(80);
    wr(r, 0, token);
    if (name != 0) wr(r, 16, string.quasar_CFStringCreateCopy(0, name));
    wr(r, 24, obj);
    wr(r, 32, K_BLOCK);
    wr(r, 40, blocks.quasar_Block_copy(b));
    if (queue != 0) wr(r, 48, arc.quasar_objc_retain(queue));
    wr(r, 72, token);
    append(c, r);
    // The center keeps its reference; the caller's is autoreleased.
    return fbase.ar(arc.quasar_objc_retain(token));
}
u64 token_class() { unsafe { return C_TOKEN; } }

// Removes the records of observer obs (the selector form's observer, or a
// block form's token) with matching name and object (nil: any), and
// those whose observer is gone.
void remove(u64 c, u64 obs, u64 name, u64 obj) {
    if (obs == 0) return;
    u64 gone = 0;
    u64 gone_n = 0;
    lock(c);
    u64 i = 0;
    while (i < rd(c, 24)) {
        u64 r = base.load64(rd(c, 16) + i * 8);
        bool match = rd(r, 72) == obs && (name == 0 || (rd(r, 16) != 0 && string.equal(rd(r, 16), name))) && (obj == 0 || rd(r, 24) == obj);
        bool dead = false;
        if (!match && rd(r, 32) == K_SELECTOR) {
            u64 who = arc.quasar_objc_loadWeakRetained(r);
            if (who != 0) {
                later_release(who);
            } else {
                dead = true;
            }
        }
        if (match || dead) {
            wr(r, 56, 1);
            u64 n = rd(c, 24);
            for (u64 k = i; k + 1 < n; k++) base.store64(rd(c, 16) + k * 8, base.load64(rd(c, 16) + (k + 1) * 8));
            wr(c, 24, n - 1);
            if (rd(r, 64) == 0) {
                gone = gone == 0 ? base.mem_alloc(8 * (usize(gone_n) + 1)) : base.mem_grow(gone, 8 * (usize(gone_n) + 1));
                base.store64(gone + gone_n * 8, r);
                gone_n++;
            }
        } else {
            i++;
        }
    }
    unlock(c);
    // Freed outside the lock: releases may run deallocs that use the center.
    for (u64 k = 0; k < gone_n; k++) drop_record(base.load64(gone + k * 8));
    if (gone != 0) base.mem_free(gone);
    flush_releases();
}
// Releases of observers found alive while the lock was held, done after.
@thread_local static u64 LATER = 0;
@thread_local static u64 LATER_N = 0;
void later_release(u64 o) {
    unsafe {
        LATER = LATER == 0 ? base.mem_alloc(8 * (usize(LATER_N) + 1)) : base.mem_grow(LATER, 8 * (usize(LATER_N) + 1));
        base.store64(LATER + LATER_N * 8, o);
        LATER_N = LATER_N + 1;
    }
}
void flush_releases() {
    u64 list = 0;
    u64 n = 0;
    unsafe {
        list = LATER;
        n = LATER_N;
        LATER = 0;
        LATER_N = 0;
    }
    for (u64 k = 0; k < n; k++) arc.quasar_objc_release(base.load64(list + k * 8));
    if (list != 0) base.mem_free(list);
}
extern "C" void quasar_NSNotificationCenter_removeObserver(u64 c, u64 cmd, u64 obs) { remove(c, obs, 0, 0); }
extern "C" void quasar_NSNotificationCenter_removeObserverNameObject(u64 c, u64 cmd, u64 obs, u64 name, u64 obj) { remove(c, obs, name, obj); }

// The queue form: the record's block run with the notification.
extern "C" void quasar_fnd_note_run_block(u64 ctx) {
    u64 b = base.load64(ctx);
    u64 x = base.call2(base.load64(b + 16), b, base.load64(ctx + 8));
}

// Delivers note to the observers matching name and object, in the order
// they were added, on this thread.
void post(u64 c, u64 name, u64 obj, u64 note) {
    lock(c);
    u64 n = rd(c, 24);
    u64 list = base.mem_alloc(usize(n * 8 + 8));
    u64 k = 0;
    for (u64 i = 0; i < n; i++) {
        u64 r = base.load64(rd(c, 16) + i * 8);
        if (rd(r, 16) != 0 && !string.equal(rd(r, 16), name)) continue;
        if (rd(r, 24) != 0 && rd(r, 24) != obj) continue;
        wr(r, 64, rd(r, 64) + 1);
        base.store64(list + k * 8, r);
        k++;
    }
    unlock(c);
    for (u64 i = 0; i < k; i++) {
        u64 r = base.load64(list + i * 8);
        lock(c);
        bool removed = rd(r, 56) != 0;
        unlock(c);
        if (!removed) deliver(r, note);
        lock(c);
        wr(r, 64, rd(r, 64) - 1);
        bool free = rd(r, 64) == 0 && rd(r, 56) != 0;
        unlock(c);
        if (free) drop_record(r);
    }
    base.mem_free(list);
}
void deliver(u64 r, u64 note) {
    if (rd(r, 32) == K_SELECTOR) {
        u64 who = arc.quasar_objc_loadWeakRetained(r);
        if (who != 0) {
            u64 x = dispatch.send1(who, rd(r, 8), note);
            arc.quasar_objc_release(who);
        }
    } else if (rd(r, 48) != 0) {
        u64[2] ctx = {rd(r, 40), note};
        unsafe { u64 x = base.call3(queue_run(), rd(r, 48), base.fn_addr(quasar_fnd_note_run_block), u64(addr(&ctx[0]))); }
    } else {
        u64 b = rd(r, 40);
        u64 x = base.call2(base.load64(b + 16), b, note);
    }
}
// Posts name from obj on the default center (Foundation's own
// notifications).
public void post_name(u64 name, u64 obj, u64 info) {
    u64 note = make_note(name, obj, info);
    post(default_center(), name, obj, note);
    arc.quasar_objc_release(note);
}
extern "C" void quasar_NSNotificationCenter_postNotification(u64 c, u64 cmd, u64 note) {
    if (note == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotificationCenter postNotification:]: nil notification");
    // Through the accessors: a subclass of NSNotification has its own.
    u64 name = dispatch.send0(note, fbase.sel("name"));
    if (name == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSNotificationCenter postNotification:]: a notification with no name");
    u64 kept = arc.quasar_objc_retain(note);
    post(c, name, dispatch.send0(note, fbase.sel("object")), note);
    arc.quasar_objc_release(kept);
}
extern "C" void quasar_NSNotificationCenter_postName(u64 c, u64 cmd, u64 name, u64 obj) {
    need_name(name, "*** -[NSNotificationCenter postNotificationName:object:]: nil name");
    u64 note = make_note(name, obj, 0);
    post(c, name, obj, note);
    arc.quasar_objc_release(note);
}
extern "C" void quasar_NSNotificationCenter_postNameInfo(u64 c, u64 cmd, u64 name, u64 obj, u64 info) {
    need_name(name, "*** -[NSNotificationCenter postNotificationName:object:userInfo:]: nil name");
    u64 note = make_note(name, obj, info);
    post(c, name, obj, note);
    arc.quasar_objc_release(note);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 n = fbase.define("NSNotification", root, 0, NOTE_SIZE);
    u64 c = fbase.define("NSNotificationCenter", root, 0, CENTER_SIZE);
    u64 t = fbase.define("__NSObserver", root, 0, 8);
    unsafe {
        C_NOTE = n;
        C_CENTER = c;
        C_TOKEN = t;
    }
    fbase.set_cls(fbase.NSNOTIFICATION, n);
    fbase.set_cls(fbase.NSNOTIFICATIONCENTER, c);
    fbase.cm(n, "notificationWithName:object:", "@32@0:8@16@24", base.fn_addr(quasar_NSNotification_withNameObject));
    fbase.cm(n, "notificationWithName:object:userInfo:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSNotification_withNameObjectInfo));
    fbase.im(n, "init", "@16@0:8", base.fn_addr(quasar_NSNotification_init));
    fbase.im(n, "initWithName:object:userInfo:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSNotification_initWithName));
    fbase.im(n, "name", "@16@0:8", base.fn_addr(quasar_NSNotification_name));
    fbase.im(n, "object", "@16@0:8", base.fn_addr(quasar_NSNotification_object));
    fbase.im(n, "userInfo", "@16@0:8", base.fn_addr(quasar_NSNotification_userInfo));
    fbase.im(n, "dealloc", "v16@0:8", base.fn_addr(quasar_NSNotification_dealloc));
    fbase.im(n, "copy", "@16@0:8", base.fn_addr(quasar_NSNotification_copy));
    fbase.im(n, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSNotification_copyWithZone));
    fbase.cm(c, "defaultCenter", "@16@0:8", base.fn_addr(quasar_NSNotificationCenter_defaultCenter));
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSNotificationCenter_init));
    fbase.im(c, "retain", "@16@0:8", base.fn_addr(quasar_NSNotificationCenter_retain));
    fbase.im(c, "release", "v16@0:8", base.fn_addr(quasar_NSNotificationCenter_release));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSNotificationCenter_dealloc));
    fbase.im(c, "addObserver:selector:name:object:", "v48@0:8@16:24@32@40", base.fn_addr(quasar_NSNotificationCenter_addObserver));
    fbase.im(c, "addObserverForName:object:queue:usingBlock:", "@48@0:8@16@24@32@?40", base.fn_addr(quasar_NSNotificationCenter_addObserverBlock));
    fbase.im(c, "removeObserver:", "v24@0:8@16", base.fn_addr(quasar_NSNotificationCenter_removeObserver));
    fbase.im(c, "removeObserver:name:object:", "v40@0:8@16@24@32", base.fn_addr(quasar_NSNotificationCenter_removeObserverNameObject));
    fbase.im(c, "postNotification:", "v24@0:8@16", base.fn_addr(quasar_NSNotificationCenter_postNotification));
    fbase.im(c, "postNotificationName:object:", "v32@0:8@16@24", base.fn_addr(quasar_NSNotificationCenter_postName));
    fbase.im(c, "postNotificationName:object:userInfo:", "v40@0:8@16@24@32", base.fn_addr(quasar_NSNotificationCenter_postNameInfo));
}
