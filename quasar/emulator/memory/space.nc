// emulator.memory.space: the guest address space (docs/ARCHITECTURE.md §5,
// docs/CPU_AND_MEMORY.md). One per process: Quasar runs one guest program
// per Linux process (§3).
//
// Every guest mapping is made here, so the region map always describes the
// guest's memory. Host memory (quasar, glibc, Quasar's libraries) is left
// to the kernel and is not recorded.
@mode(controlled) module emulator.memory.space;
import core.ffi;
import std.sync.{raw_mutex};
import emulator.core.error;
import emulator.memory.regions;

extern "C" {
    c_void* mmap(c_void* addr, usize len, c_int prot, c_int flags, c_int fd, i64 off);
    c_int munmap(c_void* addr, usize len);
    c_int mprotect(c_void* addr, usize len, c_int prot);
    c_long sysconf(c_int name);
    c_int* __errno_location();
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }

// The Darwin x86_64 layout Quasar reproduces.
public constexpr u64 PAGEZERO_END = 0x100000000;     // default __PAGEZERO size: 4 GiB
public constexpr u64 IMAGE_BASE = 0x100000000;       // default main-image address
public constexpr u64 COMMPAGE = 0x7fffffe00000;     // _COMM_PAGE64_BASE_ADDRESS
public constexpr u64 COMMPAGE_SIZE = 4096;
public constexpr u64 STACK_DEFAULT = 8 * 1024 * 1024; // Darwin's main-thread stack size

constexpr c_int MAP_PRIVATE = 0x02;
constexpr c_int MAP_ANONYMOUS = 0x20;
constexpr c_int MAP_NORESERVE = 0x4000;
constexpr c_int MAP_FIXED_NOREPLACE = 0x100000;
constexpr c_int SC_PAGESIZE = 30;
constexpr i32 EEXIST = 17;

static bool READY = false;
static u64 PAGEZERO_START = 0;
static const raw_mutex LOCK = {};

// Where a new mapping may go.
public enum Place {
    Exact,      // at addr or not at all (a non-PIE segment, the commpage)
    Preferred,  // at addr if free, otherwise anywhere (a PIE image is slid)
    Anywhere,   // wherever the kernel finds room
}

public struct Request {
    public u64 addr;
    public u64 size;
    public u32 prot;
    public regions.Kind kind;
    public str<'static> name;
    public Place place;
}

bool is_reserved(regions.Kind k) { return k == regions.Kind.PageZero || k == regions.Kind.Commpage; }

// Maps size bytes, anonymous and zero-filled, at exactly at.
result<void, error.Error> map_fixed(u64 at, u64 size, u32 prot, bool noreserve) {
    unsafe {
        c_int flags = MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE | (noreserve ? MAP_NORESERVE : 0);
        c_void* p = mmap(ptr_from_addr::<c_void>(usize(at)), usize(size), c_int(prot), flags, -1, 0);
        usize got = addr(p);
        if (got == ~usize(0)) {
            i32 e = last_errno();
            if (e == EEXIST) return err(error.make(error.Kind.Unsupported, "0x{:x}-0x{:x} is already in use", at, at + size));
            return err(error.os(e, "mmap at 0x{:x} ({} bytes)", at, size));
        }
        if (got != usize(at)) {
            munmap(p, usize(size));
            return err(error.make(error.Kind.Unsupported, "the kernel placed 0x{:x} at 0x{:x} (no MAP_FIXED_NOREPLACE)", at, got));
        }
    }
    return ok();
}

// Maps size bytes aligned to align wherever the kernel has room: maps
// size + align and returns the unused ends.
result<u64, error.Error> map_anywhere(u64 size, u64 align, u32 prot) {
    u64 extra = align > regions.PAGE ? align : 0;
    unsafe {
        c_void* p = mmap(null, usize(size + extra), c_int(prot), MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        usize got = addr(p);
        if (got == ~usize(0)) return err(error.os(last_errno(), "mmap of {} bytes", size));
        u64 base = u64(got);
        u64 start = base;
        if (regions.align_up(base, align > regions.PAGE ? align : regions.PAGE) is some(v)) start = v;
        if (start > base) munmap(p, usize(start - base));
        u64 tail = base + size + extra - (start + size);
        if (tail > 0) munmap(ptr_from_addr::<c_void>(usize(start + size)), usize(tail));
        return ok(start);
    }
}

// The host page size, which must be Darwin x86_64's 4096.
public result<void, error.Error> check_page_size() {
    c_long p = 0;
    unsafe { p = sysconf(SC_PAGESIZE); }
    if (u64(p) != regions.PAGE) {
        return err(error.make(error.Kind.Unsupported, "host page size {} differs from the 4096 bytes x86_64 Mach-O images assume", p));
    }
    return ok();
}

// Reserves __PAGEZERO (from min_addr, the host's vm.mmap_min_addr, up to
// 4 GiB) and the commpage. Call once, before any other function here.
public result<void, error.Error> init(u64 min_addr) {
    try check_page_size();
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        if (READY) return err(error.make(error.Kind.Internal, "the guest address space is already set up"));
        u64 lo = regions.PAGE;
        if (regions.align_up(min_addr, regions.PAGE) is some(v)) { if (v > lo) lo = v; }
        if (lo >= PAGEZERO_END) {
            return err(error.make(error.Kind.Unsupported, "vm.mmap_min_addr 0x{:x} leaves no room for __PAGEZERO", min_addr));
        }
        try map_fixed(lo, PAGEZERO_END - lo, regions.PROT_NONE, true);
        auto pz = regions.process()->insert(regions.Region.make(lo, PAGEZERO_END, regions.PROT_NONE, regions.Kind.PageZero, "__PAGEZERO"));
        if (pz is err(e)) { munmap(ptr_from_addr::<c_void>(usize(lo)), usize(PAGEZERO_END - lo)); return err(e); }
        auto cm = map_fixed(COMMPAGE, COMMPAGE_SIZE, regions.PROT_READ, false);
        if (cm is err(e)) {
            munmap(ptr_from_addr::<c_void>(usize(lo)), usize(PAGEZERO_END - lo));
            *regions.process() = regions.Map.empty();
            return err(e);
        }
        try regions.process()->insert(regions.Region.make(COMMPAGE, COMMPAGE + COMMPAGE_SIZE, regions.PROT_READ, regions.Kind.Commpage, "commpage"));
        PAGEZERO_START = lo;
        READY = true;
    }
    return ok();
}

public bool ready() { unsafe { return READY; } }

// Unmaps every guest region and forgets them, so init can run again (tests).
public void reset() {
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        for (u32 i = 0; i < regions.process()->len(); i++) {
            const regions.Region& r = regions.process()->at(i);
            munmap(ptr_from_addr::<c_void>(usize(r->start)), usize(r->end - r->start));
        }
        *regions.process() = regions.Map.empty();
        READY = false;
        PAGEZERO_START = 0;
    }
}

// Maps guest memory as req describes; returns its address.
public result<u64, error.Error> map(const Request& req) {
    if (req->size == 0 || !regions.page_aligned(req->addr)) {
        return err(error.make(error.Kind.Invalid, "mapping {} bytes at 0x{:x}: empty or not page-aligned", req->size, req->addr));
    }
    if ((req->prot & ~u32(7)) != 0) return err(error.make(error.Kind.Invalid, "protection 0x{:x} is not a combination of read, write and execute", req->prot));
    if (is_reserved(req->kind)) return err(error.make(error.Kind.Invalid, "{} regions are made by init", regions.kind_name(req->kind)));
    u64 size = 0;
    if (regions.align_up(req->size, regions.PAGE) is some(v)) { size = v; } else {
        return err(error.make(error.Kind.Invalid, "mapping of {} bytes is too large", req->size));
    }
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        if (!READY) return err(error.make(error.Kind.Internal, "the guest address space is not set up"));
        u64 at = req->addr;
        bool placed = false;
        if (req->place != Place.Anywhere) {
            if (at > ~u64(0) - size) return err(error.make(error.Kind.Invalid, "mapping at 0x{:x} wraps around", at));
            if (regions.process()->first_overlap(at, at + size) is some(i)) {
                if (req->place == Place.Exact) {
                    const regions.Region& o = regions.process()->at(i);
                    return err(error.make(error.Kind.Invalid, "0x{:x}-0x{:x} overlaps {} ({})", at, at + size, o->name(), regions.kind_name(o->kind)));
                }
            } else {
                auto r = map_fixed(at, size, req->prot, false);
                if (r is err(e)) {
                    if (req->place == Place.Exact) return err(e);
                } else {
                    placed = true;
                }
            }
        }
        if (!placed) at = try map_anywhere(size, regions.PAGE, req->prot);
        auto ins = regions.process()->insert(regions.Region.make(at, at + size, req->prot, req->kind, req->name));
        if (ins is err(e)) { munmap(ptr_from_addr::<c_void>(usize(at)), usize(size)); return err(e); }
        return ok(at);
    }
}

// Changes the protection of guest memory [at, at + size).
public result<void, error.Error> protect(u64 at, u64 size, u32 prot) {
    if (!regions.page_aligned(at) || size == 0 || (prot & ~u32(7)) != 0) {
        return err(error.make(error.Kind.Invalid, "protect 0x{:x} ({} bytes, 0x{:x}): bad range or protection", at, size, prot));
    }
    u64 len = 0;
    if (regions.align_up(size, regions.PAGE) is some(v)) { len = v; } else { return err(error.make(error.Kind.Invalid, "range too large")); }
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        if (!regions.process()->covered(at, at + len)) return err(error.make(error.Kind.Invalid, "0x{:x}-0x{:x} is not entirely guest memory", at, at + len));
        try check_not_reserved(at, at + len);
        if (mprotect(ptr_from_addr::<c_void>(usize(at)), usize(len), c_int(prot)) != 0) {
            return err(error.os(last_errno(), "mprotect 0x{:x}-0x{:x}", at, at + len));
        }
        return regions.process()->protect(at, at + len, prot);
    }
}

// Unmaps guest memory [at, at + size); the range must be covered.
public result<void, error.Error> unmap(u64 at, u64 size) {
    if (!regions.page_aligned(at) || size == 0) return err(error.make(error.Kind.Invalid, "unmap 0x{:x} ({} bytes): bad range", at, size));
    u64 len = 0;
    if (regions.align_up(size, regions.PAGE) is some(v)) { len = v; } else { return err(error.make(error.Kind.Invalid, "range too large")); }
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        if (!regions.process()->covered(at, at + len)) return err(error.make(error.Kind.Invalid, "0x{:x}-0x{:x} is not entirely guest memory", at, at + len));
        try check_not_reserved(at, at + len);
        if (munmap(ptr_from_addr::<c_void>(usize(at)), usize(len)) != 0) return err(error.os(last_errno(), "munmap 0x{:x}", at));
        return regions.process()->remove(at, at + len);
    }
}

result<void, error.Error> check_not_reserved(u64 start, u64 end) {
    unsafe {
        for (u32 i = 0; i < regions.process()->len(); i++) {
            const regions.Region& r = regions.process()->at(i);
            if (r->start < end && start < r->end && is_reserved(r->kind)) {
                return err(error.make(error.Kind.Invalid, "0x{:x}-0x{:x} includes the {}, which the guest cannot change", start, end, regions.kind_name(r->kind)));
            }
        }
    }
    return ok();
}

public struct Stack {
    public u64 guard;   // lowest address: one inaccessible page
    public u64 base;    // lowest usable address
    public u64 top;     // one past the highest usable address (16-byte aligned)
}

// A guest thread stack of size bytes, read-write, with a guard page below.
public result<Stack, error.Error> stack(u64 size, str<'static> name) {
    u64 len = 0;
    if (regions.align_up(size, regions.PAGE) is some(v)) { len = v; } else { return err(error.make(error.Kind.Invalid, "stack too large")); }
    if (len == 0) return err(error.make(error.Kind.Invalid, "stack of 0 bytes"));
    LOCK.lock();
    defer LOCK.unlock();
    unsafe {
        if (!READY) return err(error.make(error.Kind.Internal, "the guest address space is not set up"));
        u64 g = try map_anywhere(len + regions.PAGE, regions.PAGE, regions.PROT_READ | regions.PROT_WRITE);
        if (mprotect(ptr_from_addr::<c_void>(usize(g)), usize(regions.PAGE), 0) != 0) {
            i32 e = last_errno();
            munmap(ptr_from_addr::<c_void>(usize(g)), usize(len + regions.PAGE));
            return err(error.os(e, "mprotect of a stack guard page"));
        }
        auto a = regions.process()->insert(regions.Region.make(g, g + regions.PAGE, regions.PROT_NONE, regions.Kind.Guard, name));
        auto b = regions.process()->insert(regions.Region.make(g + regions.PAGE, g + regions.PAGE + len, regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Stack, name));
        if (a.is_err() || b.is_err()) {
            munmap(ptr_from_addr::<c_void>(usize(g)), usize(len + regions.PAGE));
            if (regions.process()->remove(g, g + regions.PAGE + len) is err(e2)) return err(e2);
            return err(error.make(error.Kind.Unsupported, "too many guest memory regions for a new stack"));
        }
        return ok(Stack{g, g + regions.PAGE, g + regions.PAGE + len});
    }
}

// The guest region containing a. It takes no lock, so a signal handler
// may call it; the result may be stale if another thread is changing the
// map at that moment.
public optional<regions.Region> lookup(u64 a) {
    unsafe {
        if (regions.process()->find(a) is some(i)) return some(*regions.process()->at(i));
    }
    return none;
}

// The number of guest regions, and region i in address order (reports).
public u32 count() { unsafe { return regions.process()->len(); } }
public regions.Region region(u32 i) { unsafe { return *regions.process()->at(i); } }
public u64 pagezero_start() { unsafe { return PAGEZERO_START; } }
