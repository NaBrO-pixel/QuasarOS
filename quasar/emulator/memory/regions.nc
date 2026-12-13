// emulator.memory.regions: the bookkeeping of the guest address space
// (docs/ARCHITECTURE.md §5). A Map is a sorted array of disjoint,
// page-aligned ranges with their protection, kind and owner name. It does
// not map anything itself; emulator.memory.space keeps it in step with the
// kernel's mappings.
//
// The array has a fixed capacity and is never reallocated, so a signal
// handler may search it while the thread it interrupted was not changing it.
@mode(controlled) module emulator.memory.regions;
import emulator.core.error;
import emulator.core.text;

public constexpr u64 PAGE = 4096;
public constexpr u32 CAPACITY = 1024;
public constexpr usize NAME_MAX = 40;

// Protections: Mach VM_PROT_* and Linux PROT_* use the same bits.
public constexpr u32 PROT_NONE = 0;
public constexpr u32 PROT_READ = 1;
public constexpr u32 PROT_WRITE = 2;
public constexpr u32 PROT_EXEC = 4;

public enum Kind {
    PageZero,   // the guest's __PAGEZERO: never accessible
    Commpage,   // the Darwin commpage
    Image,      // a segment of a Mach-O image
    Stack,      // a guest thread stack (its guard page is a separate Guard region)
    Guard,      // an inaccessible page below a stack
    Anonymous,  // other guest memory (heap, test code, ...)
}

public str<'static> kind_name(Kind k) {
    switch (k) {
        case Kind.PageZero: return "pagezero";
        case Kind.Commpage: return "commpage";
        case Kind.Image: return "image";
        case Kind.Stack: return "stack";
        case Kind.Guard: return "guard";
        case Kind.Anonymous: return "anonymous";
    }
    return "?";
}

public struct Region {
    public u64 start;
    public u64 end;            // exclusive
    public u32 prot;
    public Kind kind;
    u8[40] name;
    u8 name_len;
}

impl Region {
    public Self make(u64 start, u64 end, u32 prot, Kind kind, str name) {
        Self r = Self{.start = start, .end = end, .prot = prot, .kind = kind, .name_len = 0};
        usize n = name.len < NAME_MAX ? name.len : NAME_MAX;
        for (usize i = 0; i < n; i++) r.name[i] = name[i];
        r.name_len = u8(n);
        return r;
    }
    public str name(const Self& self) {
        str all = &self->name;
        return all.sub(0, usize(self->name_len));
    }
    public u64 size(const Self& self) { return self->end - self->start; }
    public bool contains(const Self& self, u64 a) { return a >= self->start && a < self->end; }
}

public bool page_aligned(u64 v) { return (v & (PAGE - 1)) == 0; }

// v rounded up to a multiple of align (a power of two); none on overflow.
public optional<u64> align_up(u64 v, u64 align) {
    u64 mask = align - 1;
    if (v > ~u64(0) - mask) return none;
    return some((v + mask) & ~mask);
}

public struct Map {
    Region[1024] items;
    u32 count;
}

impl Map {
    public Self empty() { return Self{.count = 0}; }
    public u32 len(const Self& self) { return self->count; }
    public const Region& at(const Self& self, u32 i) { return &self->items[i]; }

    // The index of the first region whose end is above a.
    u32 lower_bound(const Self& self, u64 a) {
        u32 lo = 0;
        u32 hi = self->count;
        while (lo < hi) {
            u32 mid = lo + (hi - lo) / 2;
            if (self->items[mid].end <= a) { lo = mid + 1; } else { hi = mid; }
        }
        return lo;
    }

    // The index of the region containing a.
    public optional<u32> find(const Self& self, u64 a) {
        u32 i = self->lower_bound(a);
        if (i < self->count && self->items[i].contains(a)) return some(i);
        return none;
    }

    // The index of the lowest region overlapping [start, end).
    public optional<u32> first_overlap(const Self& self, u64 start, u64 end) {
        u32 i = self->lower_bound(start);
        if (i < self->count && self->items[i].start < end) return some(i);
        return none;
    }

    public bool overlaps(const Self& self, u64 start, u64 end) { return self->first_overlap(start, end).is_some(); }

    // Whether [start, end) is covered by regions with no hole.
    public bool covered(const Self& self, u64 start, u64 end) {
        u64 at = start;
        u32 i = self->lower_bound(start);
        while (at < end) {
            if (i >= self->count || self->items[i].start > at) return false;
            at = self->items[i].end;
            i++;
        }
        return true;
    }

    void open_slot(Self& self, u32 i) {
        u32 j = self->count;
        while (j > i) { self->items[j] = self->items[j - 1]; j--; }
        self->count++;
    }

    void close_slot(Self& self, u32 i) {
        for (u32 j = i; j + 1 < self->count; j++) self->items[j] = self->items[j + 1];
        self->count--;
    }

    // Adds r. It must be page-aligned, non-empty and overlap nothing.
    public result<void, error.Error> insert(Self& self, Region r) {
        if (r.start >= r.end || !page_aligned(r.start) || !page_aligned(r.end)) {
            return err(error.make(error.Kind.Internal, "region 0x{:x}-0x{:x} is empty or not page-aligned", r.start, r.end));
        }
        if (self->overlaps(r.start, r.end)) {
            return err(error.make(error.Kind.Internal, "region 0x{:x}-0x{:x} ({}) overlaps an existing one", r.start, r.end, r.name()));
        }
        if (self->count == CAPACITY) {
            return err(error.make(error.Kind.Unsupported, "more than {} guest memory regions", CAPACITY));
        }
        u32 i = self->lower_bound(r.start);
        self->open_slot(i);
        self->items[i] = r;
        return ok();
    }

    // Splits the region containing a at a, so that a region starts there.
    result<void, error.Error> split_at(Self& self, u64 a) {
        if (self->find(a) is some(i)) {
            if (self->items[i].start == a) return ok();
            if (self->count == CAPACITY) {
                return err(error.make(error.Kind.Unsupported, "more than {} guest memory regions", CAPACITY));
            }
            self->open_slot(i + 1);
            self->items[i + 1] = self->items[i];
            self->items[i].end = a;
            self->items[i + 1].start = a;
        }
        return ok();
    }

    // Removes [start, end) from the map, splitting regions that extend
    // beyond it. Holes in the range are allowed.
    public result<void, error.Error> remove(Self& self, u64 start, u64 end) {
        if (start >= end) return ok();
        try self->split_at(start);
        try self->split_at(end);
        u32 i = self->lower_bound(start);
        while (i < self->count && self->items[i].start < end) self->close_slot(i);
        return ok();
    }

    // Sets the protection of [start, end), which must be covered.
    public result<void, error.Error> protect(Self& self, u64 start, u64 end, u32 prot) {
        if (!self->covered(start, end)) {
            return err(error.make(error.Kind.Invalid, "0x{:x}-0x{:x} is not entirely guest memory", start, end));
        }
        try self->split_at(start);
        try self->split_at(end);
        u32 i = self->lower_bound(start);
        while (i < self->count && self->items[i].start < end) {
            self->items[i].prot = prot;
            i++;
        }
        self->merge_around(start, end);
        return ok();
    }

    // Joins neighbouring regions in and next to [start, end) that are the
    // same in everything but their range.
    void merge_around(Self& self, u64 start, u64 end) {
        u32 i = self->lower_bound(start);
        if (i > 0) i--;
        while (i + 1 < self->count && self->items[i].start <= end) {
            Region a = self->items[i];
            Region b = self->items[i + 1];
            bool same = a.end == b.start && a.prot == b.prot && a.kind == b.kind && text.equals(a.name(), b.name());
            if (same) {
                self->items[i].end = b.end;
                self->close_slot(i + 1);
            } else {
                i++;
            }
        }
    }
}

// The process's guest map, used by emulator.memory.space. It lives here
// because a static of a type with private fields can only be initialised
// in the type's own module (NovaC constexpr functions cannot yet build
// structs, D-059). Only emulator.memory.space should use it.
static Map PROCESS = {};

public Map* process() { unsafe { return &mut PROCESS; } }

