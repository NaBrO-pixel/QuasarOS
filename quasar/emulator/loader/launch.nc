// emulator.loader.launch: starting a loaded program (docs/LOADING.md).
//
// The main thread gets what dyld gives a Darwin x86_64 program that starts
// through LC_MAIN:
//
// - a guest stack (LC_MAIN's stacksize, else 8 MiB) with a guard page;
// - argc, argv, envp and the "apple" strings (executable_path=...) copied
//   onto that stack;
// - a thread-specific-data page whose first slot points to itself, as
//   the %gs base;
// - for every image (dependencies first): the +load methods of its
//   Objective-C classes and categories (objc.images), then its
//   initializers, called as initializer(argc, argv, envp, apple, NULL);
// - main(argc, argv, envp, apple); its return value is the exit status.
//
// The runtime (docs/RUNTIME.md) is set up first: the process state behind
// _NSGetArgv and friends, and the dispatcher for Darwin system calls made
// directly by guest code. A guest fault, in any thread, ends the program
// with a message naming the image, the unslid address and the nearest
// symbol, and status 128 + the signal number, like a shell reports a
// killed process.
@mode(controlled) module emulator.loader.launch;
import core.ffi;
import emulator.core.error;
import emulator.core.log;
import emulator.cpu.guest;
import emulator.cpu.trap;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.system.host;
import emulator.loader.dlfcn;
import emulator.loader.image;
import emulator.loader.refused;
import emulator.objc.images;
import emulator.runtime.syscalls;
import emulator.runtime.sysinfo;
import emulator.runtime.threads;

extern "C" {
    static c_char** environ;
    c_void* memcpy(c_void* dst, const c_void* src, usize n);
    usize strlen(const c_char* s);
    c_int fflush(c_void* stream);
}

public constexpr u64 TSD_SIZE = 2 * 4096;
public constexpr u32 MAX_ARGS = 4096;

// The guest's view of its arguments, built on its stack.
public struct Start {
    public u64 argc;
    public u64 argv;
    public u64 envp;
    public u64 apple;
    public u64 sp;    // the stack top to call with (16-byte aligned)
}

void put(u64 at, u64 v) {
    unsafe { memcpy(ptr_from_addr::<c_void>(usize(at)), ptr_from_addr::<c_void>(addr(&v)), 8); }
}

// Copies s and a NUL to guest address at; returns the address after them.
u64 put_str(u64 at, str s) {
    unsafe {
        if (s.len > 0) memcpy(ptr_from_addr::<c_void>(usize(at)), ptr_from_addr::<c_void>(addr(&s[0])), s.len);
        *ptr_from_addr::<u8>(usize(at + u64(s.len))) = 0;
    }
    return at + u64(s.len) + 1;
}

usize env_count() {
    usize n = 0;
    unsafe {
        c_char** e = environ;
        if (e == null) return 0;
        while (*ptr_from_addr::<u64>(addr(e) + n * 8) != 0) n++;
    }
    return n;
}

str<'static> env_at(usize i) {
    unsafe {
        u64 p = *ptr_from_addr::<u64>(addr(environ) + i * 8);
        const c_char* c = ptr_from_addr::<c_char>(usize(p));
        return ffi.to_str(c);
    }
}

// Lays out argv (exe, then args), the host environment and the apple
// strings on the stack whose top is top, which has size bytes.
public result<Start, error.Error> build_stack(u64 top, u64 size, str exe, slice<const str<'static>> args) {
    usize argc = args.len + 1;
    usize envc = env_count();
    if (argc > usize(MAX_ARGS)) return err(error.make(error.Kind.Usage, "more than {} arguments", MAX_ARGS));
    // "executable_path=" + exe
    u64 strings = u64(16 + exe.len + 1) + u64(exe.len + 1);
    for (usize i = 0; i < args.len; i++) strings = strings + u64(args[i].len) + 1;
    for (usize i = 0; i < envc; i++) strings = strings + u64(env_at(i).len) + 1;
    u64 vectors = u64(argc + 1 + envc + 1 + 2) * 8;
    if (strings + vectors + 4096 > size / 2) {
        return err(error.make(error.Kind.Unsupported, "arguments and environment ({} bytes) do not fit the guest stack", strings));
    }
    u64 s = (top - strings) & ~u64(15);
    u64 v = (s - vectors) & ~u64(15);
    Start st = Start{u64(argc), v, v + u64(argc + 1) * 8, v + u64(argc + 1 + envc + 1) * 8, v & ~u64(15)};
    u64 at = s;
    put(st.argv, at);
    at = put_str(at, exe);
    for (usize i = 0; i < args.len; i++) {
        put(st.argv + u64(i + 1) * 8, at);
        at = put_str(at, args[i]);
    }
    put(st.argv + u64(argc) * 8, 0);
    for (usize i = 0; i < envc; i++) {
        put(st.envp + u64(i) * 8, at);
        at = put_str(at, env_at(i));
    }
    put(st.envp + u64(envc) * 8, 0);
    put(st.apple, at);
    at = put_str(at, "executable_path=");
    at = put_str(at - 1, exe);
    put(st.apple + 8, 0);
    return ok(st);
}

// The status a fault ends the program with, after reporting it with the
// image, unslid address and nearest symbol of the faulting instruction
// when it is in one.
i32 crashed(const image.Process& p, guest.Fault f, str what) {
    if (refused.data_at(f.addr) is some(name)) {
        log.error("{} was read or written; Apple documents no behaviour for it, so Quasar does not provide it (docs/REAL_APPLICATIONS.md RD-7)", name);
        return 5;
    }
    for (u32 i = 0; i < p->count; i++) {
        const image.Image& m = &p->images[i];
        if (f.rip >= m->base && f.rip < m->base + m->span) {
            u64 unslid = f.rip - m->slide;
            if (image.nearest(m, unslid) is some(n)) {
                log.error("the program crashed in {}: {} at rip 0x{:x} ({} address 0x{:x}, {}+0x{:x}; data address 0x{:x}, stack 0x{:x})",
                          what, guest.signal_name(f.signal), f.rip, m->path(), unslid, n.name, n.offset, f.addr, f.rsp);
            } else {
                log.error("the program crashed in {}: {} at rip 0x{:x} ({} address 0x{:x}; data address 0x{:x}, stack 0x{:x})",
                          what, guest.signal_name(f.signal), f.rip, m->path(), unslid, f.addr, f.rsp);
            }
            return 128 + f.signal;
        }
    }
    log.error("the program crashed in {}: {} at rip 0x{:x}, outside its images (data address 0x{:x}, stack 0x{:x})",
              what, guest.signal_name(f.signal), f.rip, f.addr, f.rsp);
    return 128 + f.signal;
}

// The running program, for reports of crashes in its other threads.
static const image.Process* RUNNING = null;

void thread_crashed(guest.Fault f) {
    unsafe {
        if (RUNNING != null) {
            i32 s = crashed(&*RUNNING, f, "a thread");
            return;
        }
    }
    log.error("a thread of the program crashed: {} at rip 0x{:x}", guest.signal_name(f.signal), f.rip);
}

// dlsym's search (loader.dlfcn): the flat lookup over the running
// program's images and what Quasar serves.
u64 find_symbol(str name) {
    unsafe {
        if (RUNNING == null) return 0;
        auto r = image.resolve(&*RUNNING, 0, -2, name);
        if (r is ok(o)) { if (o is some(a)) return a; }
    }
    return 0;
}

struct Runner {
    const image.Process* p;
    Start st;
    i32 status;   // set when an initializer crashed
    u32 calls;
}

result<void, error.Error> run_initializer(u64 ctx, u64 fnp) {
    unsafe {
        Runner& r = &mut *ptr_from_addr::<Runner>(usize(ctx));
        u64[6] a = {r->st.argc, r->st.argv, r->st.envp, r->st.apple, 0, 0};
        log.trace("calling initializer 0x{:x}", fnp);
        r->calls++;
        auto res = guest.call(fnp, &a, r->st.sp);
        if (res is err(f)) {
            r->status = crashed(&*r->p, f, "an initializer");
            return err(error.make(error.Kind.Check, "initializer crashed"));
        }
    }
    return ok();
}

result<void, error.Error> run_load(u64 ctx, u64 imp, u64 cls) {
    unsafe {
        Runner& r = &mut *ptr_from_addr::<Runner>(usize(ctx));
        u64[6] a = {cls, images.sel_load(), 0, 0, 0, 0};
        log.trace("calling +load 0x{:x} of class 0x{:x}", imp, cls);
        r->calls++;
        auto res = guest.call(imp, &a, r->st.sp);
        if (res is err(f)) {
            r->status = crashed(&*r->p, f, "a +load method");
            return err(error.make(error.Kind.Check, "+load crashed"));
        }
    }
    return ok();
}

// Loads the executable at path and runs it with argv[0] = path and then
// args; returns its exit status.
public result<i32, error.Error> run(str path, slice<const str<'static>> args) {
    try guest.install();
    try guest.prepare_thread();
    if (!space.ready()) {
        u64 min = try host.mmap_min_addr();
        try host.ensure_fixed_free(space.COMMPAGE, usize(space.COMMPAGE_SIZE), "commpage");
        try space.init(min);
    }
    image.Process p = image.empty();
    try image.load(&mut p, path);

    u64 size = p.images[0].stacksize;
    if (size == 0) size = space.STACK_DEFAULT;
    space.Stack stk = try space.stack(size, "main thread stack");
    Start st = try build_stack(stk.top, stk.top - stk.base, path, args);

    space.Request tr = space.Request{0, TSD_SIZE, regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Anonymous, "thread data", space.Place.Anywhere};
    u64 tsd = try space.map(&tr);
    put(tsd, tsd);
    try guest.set_gs_base(tsd);
    try trap.install();
    syscalls.install();
    sysinfo.set_process(i32(st.argc), st.argv, path);
    unsafe { RUNNING = &p; }
    dlfcn.set_finder(find_symbol);
    threads.set_crash_reporter(thread_crashed);

    Runner r = Runner{&p, st, 0, 0};
    u32[16] order = {};
    u32 n = image.init_order(&p, &mut order);
    for (u32 k = 0; k < n; k++) {
        auto loaded = images.loads(p.images[order[k]].header, u64(addr(&mut r)), run_load);
        if (loaded is err(e)) {
            if (r.status != 0) return ok(r.status);
            return err(e);
        }
        auto ran = image.initializers(&p.images[order[k]], u64(addr(&mut r)), run_initializer);
        if (ran is err(e)) {
            if (r.status != 0) return ok(r.status);
            return err(e);
        }
    }
    u64 entry = p.images[0].header + p.images[0].entryoff;
    log.debug("{} +load methods and initializers run; entering main at 0x{:x}", r.calls, entry);
    u64[6] a = {st.argc, st.argv, st.envp, st.apple, 0, 0};
    auto res = guest.call(entry, &a, st.sp);
    if (res is err(f)) {
        unsafe { fflush(null); }
        return ok(crashed(&p, f, "main"));
    }
    if (trap.unhandled() > 0) {
        log.debug("{} Darwin system calls failed with ENOSYS (last: 0x{:x})", trap.unhandled(), trap.last_unhandled());
    }
    return ok(i32(res.unwrap() & 0xff));
}
