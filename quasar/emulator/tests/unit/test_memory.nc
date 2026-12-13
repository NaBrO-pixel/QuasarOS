// Tests of emulator.memory.space against the kernel: every mapping it
// reports is checked in /proc/self/maps (address and permissions).
@mode(controlled) module test_memory;
import alloc.string.{String};
import std.heap.{Heap};
import std.fs;
import emulator.core.error;
import emulator.core.text;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.system.host;
import emulator.tests.support.check;

constexpr u64 P = 4096;

// The permissions /proc/self/maps shows for the mapping starting at a
// (its addresses are lower-case hex, at least 8 digits)
// ("r-xp" and so on), or "" when no mapping starts there.
text.Fixed perms_at(u64 a) {
    text.Fixed out = text.Fixed.empty();
    u8[16] hex = {};
    usize n = 0;
    u64 v = a;
    while (true) {
        u8 d = u8(v & 15);
        hex[n] = d < 10 ? '0' + d : 'a' + d - 10;
        n++;
        v = v >> 4;
        if (v == 0 && n >= 8) break;   // the kernel pads to 8 digits
    }
    text.Fixed want = text.Fixed.empty();
    for (usize i = 0; i < n; i++) {
        u8[1] c = {hex[n - 1 - i]};
        want.push(&c);
    }
    want.push("-");
    result<String<Heap>, fs.Error> maps = fs.read_to_string("/proc/self/maps");
    if (maps.as_ref() is ok(s)) {
        str all = s->as_str();
        usize line = 0;
        while (line < all.len) {
            usize end = line;
            while (end < all.len && all[end] != '\n') end++;
            str l = all.sub(line, end);
            if (text.starts_with(l, want.as_str())) {
                if (text.find(l, ' ') is some(sp)) {
                    if (sp + 5 <= l.len) out.push(l.sub(sp + 1, sp + 5));
                }
                return out;
            }
            line = end + 1;
        }
    }
    return out;
}

bool perms(u64 a, str want) {
    text.Fixed got = perms_at(a);
    bool ok = text.equals(got.as_str(), want);
    if (!ok) check.str_eq(got.as_str(), want, "permissions in /proc/self/maps");
    return ok;
}

bool kind_is(result<u64, error.Error> r, error.Kind k) {
    if (r is err(e)) return e.kind == k;
    return false;
}
bool vkind_is(result<void, error.Error> r, error.Kind k) {
    if (r is err(e)) return e.kind == k;
    return false;
}

space.Request req(u64 at, u64 size, u32 prot, space.Place place) {
    return space.Request{at, size, prot, regions.Kind.Anonymous, "test", place};
}

result<u64, error.Error> mp(u64 at, u64 size, u32 prot, space.Place place) {
    space.Request r = req(at, size, prot, place);
    return space.map(&r);
}

void test_init() {
    u64 min = host.mmap_min_addr().unwrap();
    check.that(space.init(min).is_ok(), "init");
    check.that(space.ready(), "ready");
    check.that(space.init(min).is_err(), "second init rejected");
    u64 pz = space.pagezero_start();
    check.that(pz >= min && pz >= P && regions.page_aligned(pz), "pagezero starts at mmap_min_addr or above");
    check.that(perms(pz, "---p"), "pagezero mapped with no access");
    check.that(perms(space.COMMPAGE, "r--p"), "commpage mapped read-only");
    check.that(space.count() == 2, "two reserved regions");
    if (space.lookup(0x10000) is some(g)) {
        check.that(g.kind == regions.Kind.PageZero && g.end == space.PAGEZERO_END, "lookup in pagezero");
    } else { check.that(false, "pagezero found"); }
    check.that(space.lookup(space.COMMPAGE + 100).unwrap().kind == regions.Kind.Commpage, "lookup in commpage");
    check.that(space.lookup(space.COMMPAGE + P).is_none(), "nothing above the commpage");
}

void test_map() {
    // The default image base, exactly.
    auto a = mp(space.IMAGE_BASE, 3 * P, regions.PROT_READ | regions.PROT_WRITE, space.Place.Exact);
    check.that(a.is_ok() && a.unwrap() == space.IMAGE_BASE, "exact map at the image base");
    check.that(perms(space.IMAGE_BASE, "rw-p"), "image base is read-write");
    unsafe {
        u8* b = ptr_from_addr::<u8>(usize(space.IMAGE_BASE) + 5000);
        check.that(*b == 0, "zero-filled");
        *b = 0xa5;
        check.that(*b == 0xa5, "writable");
    }
    check.that(kind_is(mp(space.IMAGE_BASE + P, P, 1, space.Place.Exact), error.Kind.Invalid), "exact over a guest region rejected");
    check.that(kind_is(mp(space.PAGEZERO_END - P, P, 1, space.Place.Exact), error.Kind.Invalid), "exact over pagezero rejected");
    auto slid = mp(space.IMAGE_BASE, 2 * P, regions.PROT_READ, space.Place.Preferred);
    check.that(slid.is_ok() && slid.unwrap() != space.IMAGE_BASE, "preferred address taken: placed elsewhere");
    if (slid is ok(s)) check.that(perms(s, "r--p") && space.lookup(s).unwrap().end == s + 2 * P, "slid mapping recorded");
    auto any = mp(0, 10, regions.PROT_READ | regions.PROT_EXEC, space.Place.Anywhere);
    check.that(any.is_ok(), "anywhere");
    if (any is ok(x)) check.that(perms(x, "r-xp") && space.lookup(x).unwrap().end == x + P, "size rounded up to a page");
    check.that(kind_is(mp(space.IMAGE_BASE + 1, P, 1, space.Place.Exact), error.Kind.Invalid), "unaligned address rejected");
    check.that(kind_is(mp(0, 0, 1, space.Place.Anywhere), error.Kind.Invalid), "empty mapping rejected");
    check.that(kind_is(mp(0, P, 8, space.Place.Anywhere), error.Kind.Invalid), "unknown protection bit rejected");
    space.Request pz = space.Request{0, P, 0, regions.Kind.PageZero, "x", space.Place.Anywhere};
    check.that(kind_is(space.map(&pz), error.Kind.Invalid), "reserved kinds cannot be mapped");
}

void test_protect_unmap() {
    u64 b = space.IMAGE_BASE;
    check.that(space.protect(b + P, P, regions.PROT_READ | regions.PROT_EXEC).is_ok(), "protect middle page");
    check.that(perms(b, "rw-p") && perms(b + P, "r-xp") && perms(b + 2 * P, "rw-p"), "kernel split the mapping");
    u32 before = space.count();
    check.that(space.protect(b + P, P, regions.PROT_READ | regions.PROT_WRITE).is_ok(), "protect back");
    check.that(space.count() == before - 2, "regions merged again");
    check.that(vkind_is(space.protect(b, 10 * P, 1), error.Kind.Invalid), "protect past guest memory rejected");
    check.that(vkind_is(space.protect(space.COMMPAGE, P, 3), error.Kind.Invalid), "commpage protection is fixed");
    check.that(vkind_is(space.unmap(space.pagezero_start(), P), error.Kind.Invalid), "pagezero cannot be unmapped");
    check.that(space.unmap(b + P, P).is_ok(), "unmap middle page");
    check.that(perms_at(b + P).is_empty() && perms(b, "rw-p") && perms(b + 2 * P, "rw-p"), "hole in the kernel's map");
    check.that(space.lookup(b + P).is_none() && space.lookup(b).is_some() && space.lookup(b + 2 * P).is_some(), "hole in the region map");
    check.that(vkind_is(space.unmap(b, 3 * P), error.Kind.Invalid), "unmap across a hole rejected");
    check.that(space.unmap(b, P).is_ok() && space.unmap(b + 2 * P, P).is_ok(), "unmap the rest");
}

void test_stack() {
    auto r = space.stack(64 * 1024, "main thread");
    check.that(r.is_ok(), "stack");
    if (r is ok(s)) {
        check.that(s.base == s.guard + P && s.top == s.base + 64 * 1024 && (s.top & 15) == 0, "stack layout");
        check.that(perms(s.guard, "---p") && perms(s.base, "rw-p"), "guard page below the stack");
        check.that(space.lookup(s.guard).unwrap().kind == regions.Kind.Guard, "guard recorded");
        check.that(space.lookup(s.top - 8).unwrap().kind == regions.Kind.Stack, "stack recorded");
        unsafe {
            u64* t = ptr_from_addr::<u64>(usize(s.top) - 8);
            *t = 77;
            check.that(*t == 77, "stack writable");
        }
    }
}

int main(void) {
    check.that(space.check_page_size().is_ok(), "4 KiB pages");
    check.that(!space.ready() && mp(0, P, 1, space.Place.Anywhere).is_err(), "map before init rejected");
    test_init();
    test_map();
    test_protect_unmap();
    test_stack();
    space.reset();
    check.that(!space.ready() && space.count() == 0, "reset");
    check.that(perms_at(space.COMMPAGE).is_empty() && perms_at(space.IMAGE_BASE).is_empty(), "reset unmapped everything");
    check.that(space.init(host.mmap_min_addr().unwrap()).is_ok(), "init after reset");
    space.reset();
    return check.finish("test_memory");
}
