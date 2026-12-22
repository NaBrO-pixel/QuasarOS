// emulator.objc.ftask: NSTask and NSPipe (docs/FOUNDATION.md F7d, FD-10),
// from Apple's documentation of both classes.
//
// A task runs its path on the host as given (FD-10: Debian has most of
// the POSIX tools at macOS's paths, with GNU options and output), with
// posix_spawn. A Mach-O file (the magic numbers of thin and fat files) is
// started through Quasar itself: the host's /proc/self/exe with "run",
// the path and the arguments. The environment is the task's, or this
// process's (NSProcessInfo's) when none is set; the working directory is
// the task's, or this process's.
//
// Standard input, output and error are inherited unless set; an NSPipe
// gives the child its reading end (input) or writing end (output, error)
// and Quasar closes that end in this process once the task is launched,
// as Apple's does, so reading the other end sees the end of the file
// when the child exits; an NSFileHandle is passed as it is. Every other
// descriptor of this process is closed in the child (they are opened
// close-on-exec).
//
// Launch failures: -launch raises NSInvalidArgumentException ("launch path
// not accessible", "working directory doesn't exist"); -launchAndReturnError:
// and the class method with an error return give NSCocoaErrorDomain 4
// (NSFileNoSuchFileError) for a missing file, NSFileReadNoPermissionError
// (257) for one that cannot be run, and NSPOSIXErrorDomain with the error
// number otherwise, each with NSFilePath. Launching twice and asking for
// the status of a running task raise NSInvalidArgumentException; sending
// signals to a task not launched raises it too.
//
// A thread waits for the child (waitpid); when it exits, the task's
// status and reason are set (NSTaskTerminationReasonExit 1 with the exit
// code, NSTaskTerminationReasonUncaughtSignal 2 with the macOS signal
// number), the termination handler runs on that thread, and
// NSTaskDidTerminateNotification is posted on the main queue, so it is
// delivered when the main run loop runs (waitUntilExit runs the current
// run loop until the task exits, as Apple documents). terminate, interrupt,
// suspend and resume send SIGTERM, SIGINT, SIGSTOP and SIGCONT.
//
// Planned: qualityOfService (kept, not applied), the session and
// process-group behaviour of Apple's tasks, NSTask's launch on behalf of
// sandboxed applications.
@mode(controlled) module emulator.objc.ftask;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.ffile;
import emulator.objc.fnotify;
import emulator.objc.gcd;
import emulator.objc.nsobject;
import emulator.runtime.darwin;
import emulator.runtime.threads;

extern "C" {
    c_int posix_spawn(c_int* pid, const c_char* path, const u8* actions, const u8* attr, const u64* argv, const u64* envp);
    c_int posix_spawn_file_actions_init(u8* fa);
    c_int posix_spawn_file_actions_destroy(u8* fa);
    c_int posix_spawn_file_actions_adddup2(u8* fa, c_int fd, c_int to);
    c_int posix_spawn_file_actions_addchdir_np(u8* fa, const c_char* path);
    c_int waitpid(c_int pid, c_int* status, c_int options);
    c_int kill(c_int pid, c_int sig);
    c_int pipe2(c_int* fds, c_int flags);
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    c_int close(c_int fd);
    i64 readlink(const c_char* path, c_char* buf, usize n);
    c_int access(const c_char* path, c_int mode);
    c_int usleep(u32 us);
    c_int* __errno_location();
}

constexpr c_int O_CLOEXEC = 0x80000;
constexpr c_int X_OK = 1;
constexpr c_int EINTR = 4;
constexpr c_int ENOENT = 2;
constexpr c_int EACCES = 13;
constexpr c_int ENOEXEC = 8;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
u64 sel(str s) { return fbase.sel(s); }

// NSTask (120 bytes): +8 launch path, +16 arguments, +24 environment (or
// 0), +32 working directory (or 0), +40 standard input, +48 output, +56
// error (each an NSPipe, an NSFileHandle or 0), +64 the process id, +72
// the state (0 new, 1 running, 2 finished; atomic), +80 the status, +88
// the reason, +96 the termination handler (a copied block, or 0), +104
// the quality of service, +112 the launch error number.
constexpr u64 SIZE = 120;
constexpr u64 PATH = 8;
constexpr u64 ARGS = 16;
constexpr u64 ENV = 24;
constexpr u64 CWD = 32;
constexpr u64 STDIN = 40;
constexpr u64 STDOUT = 48;
constexpr u64 STDERR = 56;
constexpr u64 PID = 64;
constexpr u64 STATE = 72;
constexpr u64 STATUS = 80;
constexpr u64 REASON = 88;
constexpr u64 HANDLER = 96;
constexpr u64 QOS = 104;

constexpr u64 S_NEW = 0;
constexpr u64 S_RUNNING = 1;
constexpr u64 S_DONE = 2;

u64 state(u64 t) { unsafe { return atomic_load::<u64>(ptr_from_addr::<u64>(usize(t + STATE)), seq_cst); } }
void set_state(u64 t, u64 v) { unsafe { atomic_store::<u64>(ptr_from_addr::<u64>(usize(t + STATE)), v, seq_cst); } }

void set_obj(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : arc.quasar_objc_retain(v));
    if (old != 0) arc.quasar_objc_release(old);
}
void set_copy(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : dispatch.send0(v, sel("copy")));
    if (old != 0) arc.quasar_objc_release(old);
}
bool is_string(u64 x) { return x != 0 && string.is_string(x); }
bool is_pipe(u64 x) { return x != 0 && fbase.kind_of(x, fbase.cls(fbase.NSPIPE)); }
bool is_handle(u64 x) { return x != 0 && fbase.kind_of(x, fbase.cls(fbase.NSFILEHANDLE)); }

// ---- NSPipe ---------------------------------------------------------------------------------
//
// isa, +8 the reading handle, +16 the writing handle.

u64 handle_for(c_int fd) {
    u64 h = dispatch.send0(fbase.cls(fbase.NSFILEHANDLE), sel("alloc"));
    @callconv(c) u64 fn(u64, u64, u64, u8) p = quasar_task_pick_init;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = dispatch.imp_for(h, sel("initWithFileDescriptor:closeOnDealloc:"));
        return p(h, sel("initWithFileDescriptor:closeOnDealloc:"), u64(i64(fd)), 1);
    }
}
extern "C" u64 quasar_task_pick_init(u64 a, u64 b, u64 c, u8 d) { return a; }

extern "C" u64 quasar_NSPipe_init(u64 o, u64 cmd) {
    c_int[2] fds = {};
    c_int r = 0;
    unsafe { r = pipe2(&mut fds[0], O_CLOEXEC); }
    if (r != 0) {
        arc.quasar_objc_release(o);
        return 0;
    }
    wr(o, 8, handle_for(fds[0]));
    wr(o, 16, handle_for(fds[1]));
    return o;
}
extern "C" u64 quasar_NSPipe_pipe(u64 c, u64 cmd) {
    u64 o = nsobject.create(c, 0);
    o = quasar_NSPipe_init(o, 0);
    return o == 0 ? 0 : fbase.ar(o);
}
extern "C" void quasar_NSPipe_dealloc(u64 o, u64 cmd) {
    if (rd(o, 8) != 0) arc.quasar_objc_release(rd(o, 8));
    if (rd(o, 16) != 0) arc.quasar_objc_release(rd(o, 16));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSPipe_reading(u64 o, u64 cmd) { return rd(o, 8); }
extern "C" u64 quasar_NSPipe_writing(u64 o, u64 cmd) { return rd(o, 16); }

// ---- launching ------------------------------------------------------------------------------

// A NUL-terminated copy of s's UTF-8 in b; its address.
u64 c_text(u64 s, buf.Buf& b) {
    buf.release(b);
    *b = buf.make();
    string.utf8(s, b);
    buf.byte(b, 0);
    return b->p;
}
// A NUL-terminated heap copy of s's UTF-8.
u64 c_copy(u64 s) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    buf.byte(&mut b, 0);
    return b.p;
}

bool is_macho(u64 path_c) {
    c_int fd = 0;
    unsafe { fd = open(ptr_from_addr::<c_char>(usize(path_c)), O_CLOEXEC); }
    if (fd < 0) return false;
    u8[4] m = {};
    i64 n = 0;
    unsafe {
        n = read(fd, ptr_from_addr::<c_void>(addr(&mut m[0])), 4);
        c_int x = close(fd);
    }
    if (n != 4) return false;
    u32 le = u32(m[0]) | (u32(m[1]) << 8) | (u32(m[2]) << 16) | (u32(m[3]) << 24);
    return le == 0xfeedfacf || le == 0xfeedface || le == 0xbebafeca || le == 0xbfbafeca;
}

// The descriptor a standard stream object gives the child, or -1 to
// inherit; reading tells which end of a pipe.
c_int child_fd(u64 x, bool reading) {
    if (x == 0) return -1;
    u64 h = x;
    if (is_pipe(x)) h = rd(x, reading ? 8 : 16);
    return c_int(bitcast::<i64>(dispatch.send0(h, sel("fileDescriptor"))) & 0xffffffff);
}

// Starts t; 0, or the error number.
c_int spawn(u64 t) {
    u64 path_c = c_copy(rd(t, PATH));
    u64 args = rd(t, ARGS);
    i64 nargs = args == 0 ? 0 : bitcast::<i64>(dispatch.send0(args, sel("count")));
    bool macho = is_macho(path_c);
    // argv: [exe "run"] path args... 0
    i64 extra = macho ? 2 : 0;
    u64 argv = base.mem_zalloc(usize(nargs + extra + 2) * 8);
    u8[4096] self_path = {};
    u8[4] run_word = {0x72, 0x75, 0x6e, 0};
    i64 k = 0;
    if (macho) {
        i64 n = 0;
        unsafe { n = readlink(ptr_cast::<const c_char*>("/proc/self/exe\0".as_ptr()), ptr_cast::<c_char*>(&mut self_path[0]), 4095); }
        if (n <= 0) {
            base.mem_free(argv);
            base.mem_free(path_c);
            return ENOEXEC;
        }
        base.store64(argv, u64(addr(&self_path[0])));
        base.store64(argv + 8, u64(addr(&run_word[0])));
        k = 2;
    }
    base.store64(argv + u64(k) * 8, path_c);
    k++;
    for (i64 i = 0; i < nargs; i++) {
        u64 a = dispatch.send1(args, sel("objectAtIndex:"), bitcast::<u64>(i));
        base.store64(argv + u64(k) * 8, c_copy(a));
        k++;
    }
    // envp.
    u64 env = rd(t, ENV);
    if (env == 0) env = dispatch.send0(dispatch.send0(fbase.cls(fbase.NSPROCESSINFO), sel("processInfo")), sel("environment"));
    u64 keys = dispatch.send0(env, sel("allKeys"));
    i64 nenv = bitcast::<i64>(dispatch.send0(keys, sel("count")));
    u64 envp = base.mem_zalloc(usize(nenv + 1) * 8);
    for (i64 i = 0; i < nenv; i++) {
        u64 key = dispatch.send1(keys, sel("objectAtIndex:"), bitcast::<u64>(i));
        u64 val = dispatch.send1(env, sel("objectForKey:"), key);
        buf.Buf b = buf.make();
        string.utf8(key, &mut b);
        buf.byte(&mut b, '=');
        if (val != 0) string.utf8(dispatch.send0(val, sel("description")), &mut b);
        buf.byte(&mut b, 0);
        base.store64(envp + u64(i) * 8, b.p);
    }
    // File actions.
    u8[128] fa = {};
    c_int r = 0;
    u64 cwd_c = 0;
    unsafe {
        c_int x = posix_spawn_file_actions_init(&mut fa[0]);
        c_int fin = child_fd(rd(t, STDIN), true);
        c_int fout = child_fd(rd(t, STDOUT), false);
        c_int ferr = child_fd(rd(t, STDERR), false);
        if (fin >= 0) x = posix_spawn_file_actions_adddup2(&mut fa[0], fin, 0);
        if (fout >= 0) x = posix_spawn_file_actions_adddup2(&mut fa[0], fout, 1);
        if (ferr >= 0) x = posix_spawn_file_actions_adddup2(&mut fa[0], ferr, 2);
        if (rd(t, CWD) != 0) {
            cwd_c = c_copy(rd(t, CWD));
            x = posix_spawn_file_actions_addchdir_np(&mut fa[0], ptr_from_addr::<c_char>(usize(cwd_c)));
        }
        c_int pid = 0;
        u64 exe = macho ? u64(addr(&self_path[0])) : path_c;
        r = posix_spawn(&mut pid, ptr_from_addr::<c_char>(usize(exe)), &fa[0], null, ptr_from_addr::<u64>(usize(argv)), ptr_from_addr::<u64>(usize(envp)));
        x = posix_spawn_file_actions_destroy(&mut fa[0]);
        if (r == 0) wr(t, PID, u64(i64(pid)));
    }
    for (i64 i = extra; i < k; i++) base.mem_free(base.load64(argv + u64(i) * 8));
    base.mem_free(argv);
    for (i64 i = 0; i < nenv; i++) base.mem_free(base.load64(envp + u64(i) * 8));
    base.mem_free(envp);
    if (cwd_c != 0) base.mem_free(cwd_c);
    return r;
}

// The waiting thread: t is retained for it.
extern "C" u64 quasar_task_wait(u64 t) {
    c_int st = 0;
    c_int pid = c_int(bitcast::<i64>(rd(t, PID)));
    while (true) {
        c_int r = 0;
        c_int e = 0;
        unsafe {
            r = waitpid(pid, &mut st, 0);
            e = *__errno_location();
        }
        if (r == pid) break;
        if (r < 0 && e != EINTR) {
            st = 0;
            break;
        }
    }
    i32 d = darwin.wait_status_from_linux(i32(st));
    if ((d & 0x7f) == 0) {
        wr(t, STATUS, u64((d >> 8) & 0xff));
        wr(t, REASON, 1);
    } else {
        wr(t, STATUS, u64(d & 0x7f));
        wr(t, REASON, 2);
    }
    set_state(t, S_DONE);
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    u64 h = rd(t, HANDLER);
    if (h != 0) {
        u64 x = base.call2(fcollect.invoke(h), h, t);
    }
    arc.quasar_objc_autoreleasePoolPop(pool);
    // NSTaskDidTerminateNotification on the main queue (keeps t).
    gcd.quasar_dispatch_async_f(gcd.main_queue(), t, base.fn_addr(quasar_task_post));
    return 0;
}
extern "C" void quasar_task_post(u64 t) {
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    fnotify.post_name(terminate_name(), t, 0);
    arc.quasar_objc_autoreleasePoolPop(pool);
    arc.quasar_objc_release(t);
}

// NSTaskDidTerminateNotification's name (set by install).
static u64[1] NAMES = {};
u64 terminate_name() { unsafe { return NAMES[0]; } }

// Launches t; 0, or the error number (state unchanged then).
c_int launch(u64 t, str what) {
    if (state(t) != S_NEW) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask launch]: task already launched");
    if (!is_string(rd(t, PATH))) return ENOENT;
    u64 args = rd(t, ARGS);
    if (args != 0) {
        i64 n = bitcast::<i64>(dispatch.send0(args, sel("count")));
        for (i64 i = 0; i < n; i++) {
            u64 a = dispatch.send1(args, sel("objectAtIndex:"), bitcast::<u64>(i));
            if (!is_string(a)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask launch]: an argument is not a string");
        }
    }
    // A directory or a file that cannot be run fails before spawning,
    // as posix_spawn reports such failures only through the child.
    u64 path_c = c_copy(rd(t, PATH));
    c_int ok = 0;
    c_int e = 0;
    unsafe {
        ok = access(ptr_from_addr::<c_char>(usize(path_c)), X_OK);
        e = *__errno_location();
    }
    bool dir = false;
    if (ok == 0) {
        u64 fm = dispatch.send0(fbase.cls(fbase.NSFILEMANAGER), sel("defaultManager"));
        u8 isdir = 0;
        unsafe {
            @callconv(c) u8 fn(u64, u64, u64, u64) p = quasar_task_pick_exists;
            *ptr_from_addr::<u64>(addr(&mut p)) = dispatch.imp_for(fm, sel("fileExistsAtPath:isDirectory:"));
            u8 ex = p(fm, sel("fileExistsAtPath:isDirectory:"), rd(t, PATH), u64(addr(&mut isdir)));
        }
        dir = isdir != 0;
    }
    base.mem_free(path_c);
    if (ok != 0) return e == ENOENT ? ENOENT : EACCES;
    if (dir) return EACCES;
    if (rd(t, CWD) != 0) {
        u64 cwd_c = c_copy(rd(t, CWD));
        c_int c = 0;
        unsafe { c = access(ptr_from_addr::<c_char>(usize(cwd_c)), X_OK); }
        base.mem_free(cwd_c);
        if (c != 0) return -1;
    }
    c_int r = spawn(t);
    if (r != 0) return r;
    set_state(t, S_RUNNING);
    // The child's ends of pipes are closed here.
    if (is_pipe(rd(t, STDIN))) u64 x = dispatch.send0(rd(rd(t, STDIN), 8), sel("closeFile"));
    if (is_pipe(rd(t, STDOUT))) u64 x = dispatch.send0(rd(rd(t, STDOUT), 16), sel("closeFile"));
    if (is_pipe(rd(t, STDERR)) && rd(t, STDERR) != rd(t, STDOUT)) u64 x = dispatch.send0(rd(rd(t, STDERR), 16), sel("closeFile"));
    // The waiting thread.
    arc.quasar_objc_retain(t);
    u64 th = 0;
    c_int tr = 0;
    unsafe { tr = threads.quasar_pthread_create(&mut th, null, base.fn_addr(quasar_task_wait), t); }
    if (tr == 0) {
        c_int d = threads.quasar_pthread_detach(th);
    } else {
        arc.quasar_objc_release(t);
    }
    return 0;
}
extern "C" u8 quasar_task_pick_exists(u64 a, u64 b, u64 c, u64 d) { return 0; }

// The NSError (autoreleased) for launch failure e.
u64 launch_error(u64 t, c_int e) {
    u64 info = dispatch.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("dictionary"));
    u64 path = rd(t, PATH);
    if (e == -1) path = rd(t, CWD);
    if (path != 0) {
        u64 key = string.from_str("NSFilePath");
        u64 x = dispatch.send2(info, sel("setObject:forKey:"), path, key);
        object.release(key);
    }
    u64 err = 0;
    if (e == ENOENT || e == -1) {
        err = error.make(error.constant(error.DOMAIN_COCOA), 4, info);
    } else if (e == EACCES) {
        err = error.make(error.constant(error.DOMAIN_COCOA), 257, info);
    } else {
        err = error.make(error.constant(error.DOMAIN_POSIX), i64(e), info);
    }
    return fbase.ar(err);
}

// ---- NSTask methods -------------------------------------------------------------------------

extern "C" u64 quasar_NSTask_init(u64 o, u64 cmd) {
    wr(o, ARGS, dispatch.send0(dispatch.send0(fbase.cls(fbase.NSARRAY), sel("alloc")), sel("init")));
    wr(o, QOS, 0xffffffffffffffff);
    return o;
}
extern "C" void quasar_NSTask_dealloc(u64 o, u64 cmd) {
    u64[8] slots = {PATH, ARGS, ENV, CWD, STDIN, STDOUT, STDERR, HANDLER};
    for (usize i = 0; i < 8; i++) {
        u64 v = rd(o, slots[i]);
        if (v != 0) arc.quasar_objc_release(v);
    }
    nsobject.dispose(o);
}
void need_new(u64 t, str what) {
    if (state(t) != S_NEW) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
extern "C" u64 quasar_NSTask_launchPath(u64 o, u64 cmd) { return rd(o, PATH); }
extern "C" void quasar_NSTask_setLaunchPath(u64 o, u64 cmd, u64 p) {
    need_new(o, "*** -[NSTask setLaunchPath:]: task already launched");
    set_copy(o, PATH, p);
}
extern "C" u64 quasar_NSTask_executableURL(u64 o, u64 cmd) {
    if (rd(o, PATH) == 0) return 0;
    return dispatch.send1(fbase.cls(fbase.NSURL), sel("fileURLWithPath:"), rd(o, PATH));
}
extern "C" void quasar_NSTask_setExecutableURL(u64 o, u64 cmd, u64 u) {
    need_new(o, "*** -[NSTask setExecutableURL:]: task already launched");
    set_copy(o, PATH, u == 0 ? 0 : dispatch.send0(u, sel("path")));
}
extern "C" u64 quasar_NSTask_arguments(u64 o, u64 cmd) { return rd(o, ARGS); }
extern "C" void quasar_NSTask_setArguments(u64 o, u64 cmd, u64 a) {
    need_new(o, "*** -[NSTask setArguments:]: task already launched");
    if (a == 0) {
        set_obj(o, ARGS, 0);
        wr(o, ARGS, dispatch.send0(dispatch.send0(fbase.cls(fbase.NSARRAY), sel("alloc")), sel("init")));
        return;
    }
    set_copy(o, ARGS, a);
}
extern "C" u64 quasar_NSTask_environment(u64 o, u64 cmd) { return rd(o, ENV); }
extern "C" void quasar_NSTask_setEnvironment(u64 o, u64 cmd, u64 e) {
    need_new(o, "*** -[NSTask setEnvironment:]: task already launched");
    set_copy(o, ENV, e);
}
extern "C" u64 quasar_NSTask_currentDirectoryPath(u64 o, u64 cmd) {
    if (rd(o, CWD) != 0) return rd(o, CWD);
    return dispatch.send0(dispatch.send0(fbase.cls(fbase.NSFILEMANAGER), sel("defaultManager")), sel("currentDirectoryPath"));
}
extern "C" void quasar_NSTask_setCurrentDirectoryPath(u64 o, u64 cmd, u64 p) {
    need_new(o, "*** -[NSTask setCurrentDirectoryPath:]: task already launched");
    set_copy(o, CWD, p);
}
extern "C" u64 quasar_NSTask_currentDirectoryURL(u64 o, u64 cmd) {
    return dispatch.send1(fbase.cls(fbase.NSURL), sel("fileURLWithPath:"), quasar_NSTask_currentDirectoryPath(o, cmd));
}
extern "C" void quasar_NSTask_setCurrentDirectoryURL(u64 o, u64 cmd, u64 u) {
    need_new(o, "*** -[NSTask setCurrentDirectoryURL:]: task already launched");
    set_copy(o, CWD, u == 0 ? 0 : dispatch.send0(u, sel("path")));
}
void set_stream(u64 o, u64 off, u64 v, str what) {
    need_new(o, what);
    if (v != 0 && !is_pipe(v) && !is_handle(v)) fbase.raise(fbase.INVALID_ARGUMENT, what);
    set_obj(o, off, v);
}
extern "C" u64 quasar_NSTask_standardInput(u64 o, u64 cmd) { return rd(o, STDIN); }
extern "C" void quasar_NSTask_setStandardInput(u64 o, u64 cmd, u64 v) { set_stream(o, STDIN, v, "*** -[NSTask setStandardInput:]: not a pipe or file handle, or the task was launched"); }
extern "C" u64 quasar_NSTask_standardOutput(u64 o, u64 cmd) { return rd(o, STDOUT); }
extern "C" void quasar_NSTask_setStandardOutput(u64 o, u64 cmd, u64 v) { set_stream(o, STDOUT, v, "*** -[NSTask setStandardOutput:]: not a pipe or file handle, or the task was launched"); }
extern "C" u64 quasar_NSTask_standardError(u64 o, u64 cmd) { return rd(o, STDERR); }
extern "C" void quasar_NSTask_setStandardError(u64 o, u64 cmd, u64 v) { set_stream(o, STDERR, v, "*** -[NSTask setStandardError:]: not a pipe or file handle, or the task was launched"); }
extern "C" u64 quasar_NSTask_terminationHandler(u64 o, u64 cmd) { return rd(o, HANDLER); }
extern "C" void quasar_NSTask_setTerminationHandler(u64 o, u64 cmd, u64 b) { set_copy(o, HANDLER, b); }
extern "C" u64 quasar_NSTask_qos(u64 o, u64 cmd) { return rd(o, QOS); }
extern "C" void quasar_NSTask_setQos(u64 o, u64 cmd, u64 v) { wr(o, QOS, v); }

extern "C" void quasar_NSTask_launch(u64 o, u64 cmd) {
    c_int e = launch(o, "-[NSTask launch]");
    if (e == -1) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask launch]: working directory doesn't exist.");
    if (e != 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask launch]: launch path not accessible");
}
extern "C" u8 quasar_NSTask_launchAndReturnError(u64 o, u64 cmd, u64 out) {
    c_int e = launch(o, "-[NSTask launchAndReturnError:]");
    if (e == 0) return 1;
    if (out != 0) base.store64(out, launch_error(o, e));
    return 0;
}
extern "C" u64 quasar_NSTask_launchedWithPath(u64 c, u64 cmd, u64 path, u64 args) {
    u64 t = quasar_NSTask_init(nsobject.create(c, 0), 0);
    set_copy(t, PATH, path);
    if (args != 0) set_copy(t, ARGS, args);
    t = fbase.ar(t);
    quasar_NSTask_launch(t, 0);
    return t;
}
extern "C" u64 quasar_NSTask_launchedWithURL(u64 c, u64 cmd, u64 url, u64 args, u64 out, u64 handler) {
    u64 t = fbase.ar(quasar_NSTask_init(nsobject.create(c, 0), 0));
    if (url != 0) set_copy(t, PATH, dispatch.send0(url, sel("path")));
    if (args != 0) set_copy(t, ARGS, args);
    if (handler != 0) set_copy(t, HANDLER, handler);
    if (quasar_NSTask_launchAndReturnError(t, 0, out) == 0) return 0;
    return t;
}
extern "C" void quasar_NSTask_waitUntilExit(u64 o, u64 cmd) {
    if (state(o) == S_NEW) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask waitUntilExit]: task not launched");
    u64 rl = dispatch.send0(fbase.cls(fbase.NSRUNLOOP), sel("currentRunLoop"));
    u64 mode = string.from_str("kCFRunLoopDefaultMode");
    while (state(o) != S_DONE) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 until = dispatch.send1(fbase.cls(fbase.NSDATE), sel("dateWithTimeIntervalSinceNow:"), 0);
        @callconv(c) u64 fn(u64, u64, f64) mk = quasar_task_pick_date;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut mk)) = dispatch.imp_for(fbase.cls(fbase.NSDATE), sel("dateWithTimeIntervalSinceNow:"));
            until = mk(fbase.cls(fbase.NSDATE), sel("dateWithTimeIntervalSinceNow:"), 0.01);
        }
        u64 ran = dispatch.send2(rl, sel("runMode:beforeDate:"), mode, until);
        arc.quasar_objc_autoreleasePoolPop(pool);
        if ((ran & 0xff) == 0 && state(o) != S_DONE) {
            unsafe { c_int x = usleep(1000); }
        }
    }
    object.release(mode);
}
extern "C" u64 quasar_task_pick_date(u64 a, u64 b, f64 c) { return a; }
extern "C" u8 quasar_NSTask_isRunning(u64 o, u64 cmd) { return state(o) == S_RUNNING ? 1 : 0; }
extern "C" i32 quasar_NSTask_processIdentifier(u64 o, u64 cmd) { return i32(bitcast::<i64>(rd(o, PID))); }
extern "C" i32 quasar_NSTask_terminationStatus(u64 o, u64 cmd) {
    if (state(o) != S_DONE) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask terminationStatus]: task still running");
    return i32(bitcast::<i64>(rd(o, STATUS)));
}
extern "C" u64 quasar_NSTask_terminationReason(u64 o, u64 cmd) {
    if (state(o) != S_DONE) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTask terminationReason]: task still running");
    return rd(o, REASON);
}
// Sends Linux signal sig to a launched task (none once it has finished).
u8 signal(u64 o, c_int sig, str what) {
    if (state(o) == S_NEW) fbase.raise(fbase.INVALID_ARGUMENT, what);
    if (state(o) == S_DONE) return 0;
    c_int r = 0;
    unsafe { r = kill(c_int(bitcast::<i64>(rd(o, PID))), sig); }
    return r == 0 ? 1 : 0;
}
extern "C" void quasar_NSTask_terminate(u64 o, u64 cmd) { u8 r = signal(o, 15, "*** -[NSTask terminate]: task not launched"); }
extern "C" void quasar_NSTask_interrupt(u64 o, u64 cmd) { u8 r = signal(o, 2, "*** -[NSTask interrupt]: task not launched"); }
extern "C" u8 quasar_NSTask_suspend(u64 o, u64 cmd) { return signal(o, 19, "*** -[NSTask suspend]: task not launched"); }
extern "C" u8 quasar_NSTask_resume(u64 o, u64 cmd) { return signal(o, 18, "*** -[NSTask resume]: task not launched"); }

// ---- exports --------------------------------------------------------------------------------

public constexpr u32 COUNT = 1;
public str<'static> symbol_name(u32 i) { return "_NSTaskDidTerminateNotification"; }
public u64 address(u32 i) { unsafe { return u64(addr(&NAMES[0])); } }
public optional<u64> lookup(str n) {
    if (n == symbol_name(0)) return some(address(0));
    return none;
}

public void install() {
    unsafe { NAMES[0] = string.from_str("NSTaskDidTerminateNotification"); }
    u64 root = nsobject.class_object();
    u64 t = fbase.define("NSTask", root, 0, u32(SIZE));
    u64 p = fbase.define("NSPipe", root, 0, 24);
    fbase.set_cls(fbase.NSTASK, t);
    fbase.set_cls(fbase.NSPIPE, p);
    fbase.im(p, "init", "@16@0:8", base.fn_addr(quasar_NSPipe_init));
    fbase.cm(p, "pipe", "@16@0:8", base.fn_addr(quasar_NSPipe_pipe));
    fbase.im(p, "dealloc", "v16@0:8", base.fn_addr(quasar_NSPipe_dealloc));
    fbase.im(p, "fileHandleForReading", "@16@0:8", base.fn_addr(quasar_NSPipe_reading));
    fbase.im(p, "fileHandleForWriting", "@16@0:8", base.fn_addr(quasar_NSPipe_writing));

    fbase.im(t, "init", "@16@0:8", base.fn_addr(quasar_NSTask_init));
    fbase.im(t, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTask_dealloc));
    fbase.im(t, "launchPath", "@16@0:8", base.fn_addr(quasar_NSTask_launchPath));
    fbase.im(t, "setLaunchPath:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setLaunchPath));
    fbase.im(t, "executableURL", "@16@0:8", base.fn_addr(quasar_NSTask_executableURL));
    fbase.im(t, "setExecutableURL:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setExecutableURL));
    fbase.im(t, "arguments", "@16@0:8", base.fn_addr(quasar_NSTask_arguments));
    fbase.im(t, "setArguments:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setArguments));
    fbase.im(t, "environment", "@16@0:8", base.fn_addr(quasar_NSTask_environment));
    fbase.im(t, "setEnvironment:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setEnvironment));
    fbase.im(t, "currentDirectoryPath", "@16@0:8", base.fn_addr(quasar_NSTask_currentDirectoryPath));
    fbase.im(t, "setCurrentDirectoryPath:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setCurrentDirectoryPath));
    fbase.im(t, "currentDirectoryURL", "@16@0:8", base.fn_addr(quasar_NSTask_currentDirectoryURL));
    fbase.im(t, "setCurrentDirectoryURL:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setCurrentDirectoryURL));
    fbase.im(t, "standardInput", "@16@0:8", base.fn_addr(quasar_NSTask_standardInput));
    fbase.im(t, "setStandardInput:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setStandardInput));
    fbase.im(t, "standardOutput", "@16@0:8", base.fn_addr(quasar_NSTask_standardOutput));
    fbase.im(t, "setStandardOutput:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setStandardOutput));
    fbase.im(t, "standardError", "@16@0:8", base.fn_addr(quasar_NSTask_standardError));
    fbase.im(t, "setStandardError:", "v24@0:8@16", base.fn_addr(quasar_NSTask_setStandardError));
    fbase.im(t, "terminationHandler", "@?16@0:8", base.fn_addr(quasar_NSTask_terminationHandler));
    fbase.im(t, "setTerminationHandler:", "v24@0:8@?16", base.fn_addr(quasar_NSTask_setTerminationHandler));
    fbase.im(t, "qualityOfService", "q16@0:8", base.fn_addr(quasar_NSTask_qos));
    fbase.im(t, "setQualityOfService:", "v24@0:8q16", base.fn_addr(quasar_NSTask_setQos));
    fbase.im(t, "launch", "v16@0:8", base.fn_addr(quasar_NSTask_launch));
    fbase.im(t, "launchAndReturnError:", "c24@0:8^@16", base.fn_addr(quasar_NSTask_launchAndReturnError));
    fbase.cm(t, "launchedTaskWithLaunchPath:arguments:", "@32@0:8@16@24", base.fn_addr(quasar_NSTask_launchedWithPath));
    fbase.cm(t, "launchedTaskWithExecutableURL:arguments:error:terminationHandler:", "@48@0:8@16@24^@32@?40", base.fn_addr(quasar_NSTask_launchedWithURL));
    fbase.im(t, "waitUntilExit", "v16@0:8", base.fn_addr(quasar_NSTask_waitUntilExit));
    fbase.im(t, "isRunning", "c16@0:8", base.fn_addr(quasar_NSTask_isRunning));
    fbase.im(t, "processIdentifier", "i16@0:8", base.fn_addr(quasar_NSTask_processIdentifier));
    fbase.im(t, "terminationStatus", "i16@0:8", base.fn_addr(quasar_NSTask_terminationStatus));
    fbase.im(t, "terminationReason", "q16@0:8", base.fn_addr(quasar_NSTask_terminationReason));
    fbase.im(t, "terminate", "v16@0:8", base.fn_addr(quasar_NSTask_terminate));
    fbase.im(t, "interrupt", "v16@0:8", base.fn_addr(quasar_NSTask_interrupt));
    fbase.im(t, "suspend", "c16@0:8", base.fn_addr(quasar_NSTask_suspend));
    fbase.im(t, "resume", "c16@0:8", base.fn_addr(quasar_NSTask_resume));
}
