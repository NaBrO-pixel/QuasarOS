// Tests of emulator.cpu.trap. Guest code issues real Darwin-numbered
// `syscall` instructions; the seccomp filter turns them into SIGSYS and the
// dispatcher's reply comes back in XNU's convention (carry flag and a
// positive errno on failure). The filter cannot be removed, so this is a
// test program of its own. Encodings from llvm-mc.
@mode(controlled) module test_trap;
import core.ffi;
import core.sync.{atomic, Ordering};
import std.thread;
import emulator.core.error;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.cpu.guest;
import emulator.cpu.trap;
import emulator.system.host;
import emulator.tests.support.check;

extern "C" { c_int getpid(); }

// mov r10, rcx; mov eax, edi; syscall; jb err; ret; err: neg rax; ret
// (a Darwin wrapper's shape: rdi carries the number here, so it is also
// argument 0 of the call)
static const u8[14] DARWIN = {0x49, 0x89, 0xca, 0x89, 0xf8, 0x0f, 0x05, 0x72, 0x01, 0xc3, 0x48, 0xf7, 0xd8, 0xc3};
// mov eax, edi; syscall; mov rax, rdx; ret
static const u8[8] SECOND = {0x89, 0xf8, 0x0f, 0x05, 0x48, 0x89, 0xd0, 0xc3};
// mov eax, 39; syscall; ret   (Linux getpid)
static const u8[8] LINUX_GETPID = {0xb8, 0x27, 0x00, 0x00, 0x00, 0x0f, 0x05, 0xc3};

u64 load(slice<const u8> code) {
    space.Request r = space.Request{0, u64(code.len), regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Anonymous, "test code", space.Place.Anywhere};
    u64 at = space.map(&r).unwrap();
    unsafe {
        for (usize i = 0; i < code.len; i++) *ptr_from_addr::<u8>(usize(at) + i) = code[i];
    }
    check.that(space.protect(at, regions.PAGE, regions.PROT_READ | regions.PROT_EXEC).is_ok(), "code made read-execute");
    return at;
}

static trap.Call LAST = trap.Call{.class = 0, .number = 0, .args = {}, .rip = 0};

trap.Reply dispatch(const trap.Call& c) {
    unsafe { LAST = *c; }
    if (c->class == trap.CLASS_BSD && c->number == 20) {
        unsafe { return trap.success(u64(getpid())); }
    }
    if (c->class == trap.CLASS_BSD && c->number == 5) return trap.failure(13);
    if (c->class == trap.CLASS_MACH && c->number == 31) {
        return trap.success(c->args[1] + 2 * c->args[2] + 3 * c->args[3] + 4 * c->args[4] + 5 * c->args[5]);
    }
    if (c->class == trap.CLASS_MACHDEP && c->number == 3) return trap.Reply{7, 99, false};
    return trap.failure(trap.DARWIN_ENOSYS);
}

i64 sys(u64 code, u64 top, u64 nr, u64 a1, u64 a2, u64 a3, u64 a4, u64 a5) {
    u64[6] args = {nr, a1, a2, a3, a4, a5};
    auto r = guest.call(code, &args, top);
    if (r is ok(v)) return bitcast::<i64>(v);
    return -1000;
}

static const atomic<u32> GO = {};
static const atomic<i64> THREAD_RESULT = {};
static u64 CODE = 0;

// Started before the filter is installed; runs a Darwin call afterwards.
void early_thread(u64 top) {
    while (GO.load(Ordering.acquire) == 0) thread.yield_now();
    i64 r = -2000;
    if (guest.prepare_thread().is_ok()) {
        unsafe { r = sys(CODE, top, 0x2000014, 0, 0, 0, 0, 0); }
    }
    THREAD_RESULT.store(r, Ordering.release);
}

int main(void) {
    check.that(space.init(host.mmap_min_addr().unwrap()).is_ok(), "address space");
    check.that(guest.install().is_ok() && guest.prepare_thread().is_ok(), "guest fault handling");
    u64 top = space.stack(128 * 1024, "main").unwrap().top;
    u64 thread_top = space.stack(128 * 1024, "early thread").unwrap().top;
    u64 darwin = load(&DARWIN);
    unsafe { CODE = darwin; }
    thread.thread early = thread.spawn(early_thread, thread_top);

    check.that(!trap.installed(), "not installed yet");
    check.that(trap.install().is_ok() && trap.install().is_ok() && trap.installed(), "install (idempotent)");
    i64 pid = 0;
    unsafe { pid = i64(getpid()); }
    check.that(pid > 0, "host system calls still work");

    // No dispatcher: ENOSYS (Darwin's 78) with the carry flag set.
    check.that(sys(darwin, top, 0x2000014, 0, 0, 0, 0, 0) == -78, "no dispatcher: ENOSYS");
    check.that(trap.trapped() == 1 && trap.unhandled() == 1 && trap.last_unhandled() == 0x2000014, "counted as unhandled");

    trap.set_dispatcher(dispatch);
    check.that(sys(darwin, top, 0x2000014, 0, 0, 0, 0, 0) == pid, "BSD getpid through the dispatcher");
    trap.Call c = trap.Call{.class = 0, .number = 0, .args = {}, .rip = 0};
    unsafe { c = LAST; }
    check.that(c.class == trap.CLASS_BSD && c.number == 20, "class and number decoded");
    check.that(c.args[0] == 0x2000014 && c.rip == darwin + 7, "rdi and the return address");
    check.that(sys(darwin, top, 0x2000005, 0, 0, 0, 0, 0) == -13, "failure: carry flag and positive errno");
    check.that(sys(darwin, top, 0x2000014, 0, 0, 0, 0, 0) == pid, "carry flag cleared by the next success");
    check.that(sys(darwin, top, 0x100001f, 1, 2, 3, 4, 5) == 55, "arguments in rdi, rsi, rdx, r10, r8, r9");
    unsafe { c = LAST; }
    check.that(c.class == trap.CLASS_MACH && c.args[3] == 3, "r10 (not rcx) is argument 3");
    check.that(sys(load(&SECOND), top, 0x3000003, 0, 0, 0, 0, 0) == 99, "second return value in rdx");
    check.that(sys(darwin, top, 0x2000999, 0, 0, 0, 0, 0) == -78, "unknown call: ENOSYS from the dispatcher");
    u64 before = trap.trapped();
    check.that(sys(load(&LINUX_GETPID), top, 0, 0, 0, 0, 0, 0) == pid, "a Linux-numbered syscall is not trapped");
    check.that(trap.trapped() == before, "and not counted");

    GO.store(1, Ordering.release);
    thread.join(early);
    check.that(THREAD_RESULT.load(Ordering.acquire) == pid, "a thread started before install is filtered too (TSYNC)");

    trap.clear_dispatcher();
    check.that(sys(darwin, top, 0x2000014, 0, 0, 0, 0, 0) == -78, "dispatcher cleared");
    check.str_eq(trap.class_name(trap.CLASS_MACH), "Mach trap", "class name");
    return check.finish("test_trap");
}
