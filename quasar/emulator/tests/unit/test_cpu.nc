// Tests of emulator.cpu.guest: guest x86_64 machine code runs natively on a
// guest stack; arguments, return values, %gs-relative TSD access, calls
// back into the host, nesting, and every kind of guest fault, each of which
// returns to the host as a Fault. Encodings were produced with llvm-mc
// (Intel syntax shown next to each).
@mode(controlled) module test_cpu;
import core.ffi;
import emulator.core.error;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.cpu.guest;
import emulator.system.host;
import emulator.tests.support.check;

extern "C" {
    c_int fork();
    c_int waitpid(c_int pid, c_int* status, c_int options);
    @noreturn void _exit(c_int status);
}

// lea rax, [rdi+rsi]; ret
static const u8[5] ADD = {0x48, 0x8d, 0x04, 0x37, 0xc3};
// mov rax, rdi; add rax, rsi; add rax, rdx; add rax, rcx; add rax, r8; add rax, r9; ret
static const u8[19] SUM6 = {0x48, 0x89, 0xf8, 0x48, 0x01, 0xf0, 0x48, 0x01, 0xd0, 0x48, 0x01, 0xc8, 0x4c, 0x01, 0xc0, 0x4c, 0x01, 0xc8, 0xc3};
// mov rax, rsp; and eax, 15; ret
static const u8[7] ALIGN = {0x48, 0x89, 0xe0, 0x83, 0xe0, 0x0f, 0xc3};
// mov rax, qword ptr gs:[0x18]; ret
static const u8[10] GS_READ = {0x65, 0x48, 0x8b, 0x04, 0x25, 0x18, 0x00, 0x00, 0x00, 0xc3};
// mov qword ptr gs:[0x20], rdi; ret
static const u8[10] GS_WRITE = {0x65, 0x48, 0x89, 0x3c, 0x25, 0x20, 0x00, 0x00, 0x00, 0xc3};
// mov rax, qword ptr [rdi]; ret
static const u8[4] LOAD = {0x48, 0x8b, 0x07, 0xc3};
// ud2
static const u8[2] UD2 = {0x0f, 0x0b};
// int3; ret
static const u8[2] INT3 = {0xcc, 0xc3};
// xor ecx, ecx; mov eax, 1; xor edx, edx; div ecx; ret
static const u8[12] DIV0 = {0x31, 0xc9, 0xb8, 0x01, 0x00, 0x00, 0x00, 0x31, 0xd2, 0xf7, 0xf1, 0xc3};
// xor eax, eax; jmp rax
static const u8[4] JMP0 = {0x31, 0xc0, 0xff, 0xe0};
// lea rax, [rip]; mov byte ptr [rax], 0x90; ret   (writes to its own code)
static const u8[11] SELF_WRITE = {0x48, 0x8d, 0x05, 0x00, 0x00, 0x00, 0x00, 0xc6, 0x00, 0x90, 0xc3};
// l: call l   (unbounded recursion)
static const u8[5] RECURSE = {0xe8, 0xfb, 0xff, 0xff, 0xff};
// sub rsp, 8; call rdi; add rsp, 8; ret
static const u8[11] CALLBACK = {0x48, 0x83, 0xec, 0x08, 0xff, 0xd7, 0x48, 0x83, 0xc4, 0x08, 0xc3};
// mov rbx, -1; mov rbp, -1; mov r12..r15, -1; ud2
static const u8[44] CLOBBER = {0x48, 0xc7, 0xc3, 0xff, 0xff, 0xff, 0xff, 0x48, 0xc7, 0xc5, 0xff, 0xff, 0xff, 0xff,
                         0x49, 0xc7, 0xc4, 0xff, 0xff, 0xff, 0xff, 0x49, 0xc7, 0xc5, 0xff, 0xff, 0xff, 0xff,
                         0x49, 0xc7, 0xc6, 0xff, 0xff, 0xff, 0xff, 0x49, 0xc7, 0xc7, 0xff, 0xff, 0xff, 0xff, 0x0f, 0x0b};

// Copies code into a new guest region, read-execute.
u64 load(slice<const u8> code) {
    space.Request r = space.Request{0, u64(code.len), regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Anonymous, "test code", space.Place.Anywhere};
    u64 at = space.map(&r).unwrap();
    unsafe {
        for (usize i = 0; i < code.len; i++) *ptr_from_addr::<u8>(usize(at) + i) = code[i];
    }
    check.that(space.protect(at, regions.PAGE, regions.PROT_READ | regions.PROT_EXEC).is_ok(), "code made read-execute");
    return at;
}

static u64 STACK_TOP = 0;
static u64 STACK_GUARD = 0;
static u64 INNER_TOP = 0;
u64 top() { unsafe { return STACK_TOP; } }

result<u64, guest.Fault> run(u64 entry, u64 a, u64 b) {
    u64[6] args = {a, b, 0, 0, 0, 0};
    return guest.call(entry, &args, top());
}

bool faulted(result<u64, guest.Fault> r, i32 sig) {
    if (r is err(f)) return f.signal == sig;
    return false;
}

guest.Fault fault_of(result<u64, guest.Fault> r) {
    if (r is err(f)) return f;
    return guest.Fault{-1, 0, 0, 0, 0};
}

// Host functions the guest calls through a pointer (System V, as a
// guest's call into a Quasar library will be).
extern "C" u64 host_answer() { return 42; }

static u64 NESTED_ENTRY = 0;
extern "C" u64 host_nested() {
    // Re-enters the guest on a second stack while the first call is active.
    u64[6] args = {20, 22, 0, 0, 0, 0};
    unsafe {
        auto r = guest.call(NESTED_ENTRY, &args, INNER_TOP);
        if (r is ok(v)) return v + 1000;
    }
    return 0;
}

static u64 FAULTING_ENTRY = 0;
extern "C" u64 host_nested_fault() {
    u64[6] args = {};
    unsafe {
        auto r = guest.call(FAULTING_ENTRY, &args, INNER_TOP);
        if (r is err(f)) return u64(f.signal);
    }
    return 0;
}

extern "C" u64 host_crash() {
    unsafe { return *ptr_from_addr::<u64>(8); }
}

u64 fn_addr(@callconv(c) u64 fn() f) {
    unsafe { return *ptr_from_addr::<u64>(addr(&f)); }
}

void test_calls() {
    u64 add = load(&ADD);
    check.that(run(add, 40, 2).unwrap() == 42, "guest add");
    check.that(run(add, ~u64(0), 2).unwrap() == 1, "64-bit wrap-around");
    u64 sum = load(&SUM6);
    u64[6] six = {1, 20, 300, 4000, 50000, 600000};
    check.that(guest.call(sum, &six, top()).unwrap() == 654321, "six argument registers");
    check.that(run(load(&ALIGN), 0, 0).unwrap() == 8, "rsp is 8 mod 16 at guest entry (System V)");
    u64[6] none6 = {};
    unsafe {
        auto bad = guest.call(add, &none6, top() - 8);
        check.that(bad.is_err() && fault_of(bad).signal == 0, "a misaligned guest stack is refused");
    }
    u64 total = 0;
    for (u64 i = 0; i < 1000; i++) total = total + run(add, i, 1).unwrap();
    check.that(total == 500500, "1000 calls in a row");
}

void test_gs() {
    u64[8] tsd = {0, 0, 0, 0xfeedface, 0, 0, 0, 0};
    unsafe {
        u64 base = u64(addr(&mut tsd[0]));
        check.that(guest.set_gs_base(base).is_ok(), "set %gs base");
        check.that(guest.gs_base().unwrap() == base, "read back %gs base");
        check.that(host.gs_base().unwrap() == base, "host probe agrees");
        check.that(run(load(&GS_READ), 0, 0).unwrap() == 0xfeedface, "gs:[0x18] reads TSD slot 3");
        check.that(run(load(&GS_WRITE), 0x1234, 0).is_ok() && tsd[4] == 0x1234, "gs:[0x20] writes TSD slot 4");
        check.that(guest.set_gs_base(0).is_ok(), "clear %gs base");
    }
}

void test_faults() {
    u64 load_code = load(&LOAD);
    auto pz = run(load_code, 0x10000, 0);
    check.that(faulted(pz, guest.SIGSEGV), "read in __PAGEZERO: SIGSEGV");
    guest.Fault f = fault_of(pz);
    check.that(f.addr == 0x10000 && f.rip == load_code, "fault address and instruction");
    check.that(f.code == 2, "SEGV_ACCERR: a reserved (PROT_NONE) page");
    check.that(faulted(run(load_code, 0, 0), guest.SIGSEGV), "NULL read: SIGSEGV");
    check.that(run(load_code, top() - 16, 0).is_ok(), "the same code reads valid memory afterwards");

    u64 ud = load(&UD2);
    auto ill = run(ud, 0, 0);
    check.that(faulted(ill, guest.SIGILL) && fault_of(ill).rip == ud, "ud2: SIGILL at the instruction");
    auto trap = run(load(&INT3), 0, 0);
    check.that(faulted(trap, guest.SIGTRAP), "int3: SIGTRAP");
    check.that(faulted(run(load(&DIV0), 0, 0), guest.SIGFPE), "division by zero: SIGFPE");
    auto j = run(load(&JMP0), 0, 0);
    check.that(faulted(j, guest.SIGSEGV) && fault_of(j).rip == 0, "jump to NULL: SIGSEGV at rip 0");
    u64 sw = load(&SELF_WRITE);
    auto w = run(sw, 0, 0);
    check.that(faulted(w, guest.SIGSEGV) && fault_of(w).addr == sw + 7, "write to read-execute code: SIGSEGV");
    auto deep = run(load(&RECURSE), 0, 0);
    guest.Fault d = fault_of(deep);
    unsafe {
        check.that(d.signal == guest.SIGSEGV && d.addr >= STACK_GUARD && d.addr < STACK_GUARD + regions.PAGE,
                   "stack overflow stops at the guard page");
    }
    auto c = run(load(&CLOBBER), 0, 0);
    check.that(faulted(c, guest.SIGILL), "fault with clobbered callee-saved registers");
    check.that(run(load(&ADD), 1, 2).unwrap() == 3, "host state intact after every fault");
}

void test_host_calls() {
    u64 cb = load(&CALLBACK);
    check.that(run(cb, fn_addr(host_answer), 0).unwrap() == 42, "guest calls a host function");
    unsafe { NESTED_ENTRY = load(&ADD); }
    check.that(run(cb, fn_addr(host_nested), 0).unwrap() == 1042, "host re-enters the guest during a guest call");
    unsafe { FAULTING_ENTRY = load(&UD2); }
    check.that(run(cb, fn_addr(host_nested_fault), 0).unwrap() == u64(guest.SIGILL), "a nested fault returns to the inner call only");
    check.that(run(load(&ADD), 5, 5).unwrap() == 10, "outer state intact after nesting");
}

// A fault in host code during a guest call is Quasar's own: it must not be
// turned into a guest fault. Run in a child, which must die of SIGSEGV.
void test_host_fault_not_hidden() {
    u64 cb = load(&CALLBACK);
    unsafe {
        c_int pid = fork();
        if (pid == 0) {
            if (run(cb, fn_addr(host_crash), 0).is_err()) _exit(2);
            _exit(0);
        }
        c_int status = 0;
        waitpid(pid, &mut status, 0);
        check.that((status & 0x7f) == 11, "a host fault during a guest call is not hidden");
    }
}

int main(void) {
    check.that(space.init(host.mmap_min_addr().unwrap()).is_ok(), "address space");
    check.that(guest.install().is_ok() && guest.install().is_ok(), "fault handlers (idempotent)");
    check.that(guest.prepare_thread().is_ok(), "signal stack");
    space.Stack outer = space.stack(256 * 1024, "test stack").unwrap();
    space.Stack inner = space.stack(64 * 1024, "nested stack").unwrap();
    unsafe {
        STACK_TOP = outer.top;
        STACK_GUARD = outer.guard;
        INNER_TOP = inner.top;
    }
    test_calls();
    test_gs();
    test_faults();
    test_host_calls();
    test_faults();      // the handlers keep working
    test_host_fault_not_hidden();
    return check.finish("test_cpu");
}
