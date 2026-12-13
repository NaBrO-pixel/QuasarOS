// Unit tests of emulator.memory.regions: the region map's ordering,
// overlap checks, splitting, protection changes and merging.
@mode(controlled) module test_regions;
import emulator.core.error;
import emulator.memory.regions;
import emulator.tests.support.check;

constexpr u64 P = 4096;

regions.Region r(u64 a, u64 b, u32 prot, str name) {
    return regions.Region.make(a * P, b * P, prot, regions.Kind.Anonymous, name);
}

bool is_kind(result<void, error.Error> x, error.Kind k) {
    if (x is err(e)) return e.kind == k;
    return false;
}

// Region i is [a, b) pages with protection prot.
bool shape(const regions.Map& m, u32 i, u64 a, u64 b, u32 prot) {
    if (i >= m->len()) return false;
    const regions.Region& x = m->at(i);
    return x->start == a * P && x->end == b * P && x->prot == prot;
}

void test_insert_find() {
    regions.Map m = regions.Map.empty();
    check.that(m.insert(r(10, 20, 1, "b")).is_ok(), "insert");
    check.that(m.insert(r(30, 40, 3, "c")).is_ok(), "insert after");
    check.that(m.insert(r(1, 5, 5, "a")).is_ok(), "insert before");
    check.that(m.len() == 3 && shape(&m, 0, 1, 5, 5) && shape(&m, 1, 10, 20, 1) && shape(&m, 2, 30, 40, 3), "kept sorted");
    check.that(is_kind(m.insert(r(15, 35, 1, "x")), error.Kind.Internal), "overlap rejected");
    check.that(is_kind(m.insert(r(19, 21, 1, "x")), error.Kind.Internal), "edge overlap rejected");
    check.that(m.insert(r(20, 30, 1, "fill")).is_ok(), "adjacent insert");
    check.that(is_kind(m.insert(regions.Region.make(P, P, 1, regions.Kind.Anonymous, "e")), error.Kind.Internal), "empty rejected");
    check.that(is_kind(m.insert(regions.Region.make(100 * P + 1, 101 * P, 1, regions.Kind.Anonymous, "u")), error.Kind.Internal), "unaligned rejected");
    check.that(m.find(10 * P).unwrap() == 1 && m.find(20 * P - 1).unwrap() == 1 && m.find(20 * P).unwrap() == 2, "find at edges");
    check.that(m.find(0).is_none() && m.find(5 * P).is_none() && m.find(40 * P).is_none(), "find in holes");
    check.that(m.covered(10 * P, 40 * P) && !m.covered(4 * P, 11 * P) && !m.covered(35 * P, 41 * P), "covered");
    check.that(m.first_overlap(5 * P, 10 * P).is_none() && m.first_overlap(5 * P, 10 * P + 1).unwrap() == 1, "first_overlap");
    check.str_eq(m.at(0)->name(), "a", "name kept");
}

void test_remove() {
    regions.Map m = regions.Map.empty();
    check.that(m.insert(r(10, 20, 3, "a")).is_ok() && m.insert(r(30, 40, 3, "b")).is_ok(), "setup");
    check.that(m.remove(12 * P, 14 * P).is_ok(), "remove middle");
    check.that(m.len() == 3 && shape(&m, 0, 10, 12, 3) && shape(&m, 1, 14, 20, 3) && shape(&m, 2, 30, 40, 3), "middle split in two");
    check.that(m.remove(18 * P, 35 * P).is_ok(), "remove across a hole");
    check.that(m.len() == 3 && shape(&m, 1, 14, 18, 3) && shape(&m, 2, 35, 40, 3), "ends trimmed");
    check.that(m.remove(0, 100 * P).is_ok() && m.len() == 0, "remove all");
    check.that(m.remove(5 * P, 5 * P).is_ok(), "empty remove");
}

void test_protect() {
    regions.Map m = regions.Map.empty();
    check.that(m.insert(r(10, 20, 3, "a")).is_ok(), "setup");
    check.that(m.protect(12 * P, 14 * P, 1).is_ok(), "protect middle");
    check.that(m.len() == 3 && shape(&m, 0, 10, 12, 3) && shape(&m, 1, 12, 14, 1) && shape(&m, 2, 14, 20, 3), "split by protection");
    check.that(m.protect(12 * P, 14 * P, 3).is_ok(), "protect back");
    check.that(m.len() == 1 && shape(&m, 0, 10, 20, 3), "merged back into one");
    check.that(is_kind(m.protect(15 * P, 25 * P, 1), error.Kind.Invalid), "protect beyond the region");
    check.that(m.len() == 1 && shape(&m, 0, 10, 20, 3), "failed protect changed nothing");
    check.that(m.insert(regions.Region.make(20 * P, 22 * P, 3, regions.Kind.Stack, "a")).is_ok(), "neighbour of another kind");
    check.that(m.protect(10 * P, 22 * P, 3).is_ok() && m.len() == 2, "different kinds are not merged");
}

void test_capacity() {
    regions.Map m = regions.Map.empty();
    bool all = true;
    for (u64 i = 0; i < u64(regions.CAPACITY); i++) {
        if (m.insert(r(4 * i, 4 * i + 2, 1, "n")).is_err()) all = false;
    }
    check.that(all && m.len() == regions.CAPACITY, "fills to capacity");
    check.that(is_kind(m.insert(r(5000, 5001, 1, "x")), error.Kind.Unsupported), "insert past capacity");
    check.that(is_kind(m.protect(0, P, 3), error.Kind.Unsupported), "a split past capacity fails");
    check.that(shape(&m, 0, 0, 2, 1), "the failed split changed nothing");
    check.that(is_kind(m.remove(0, P), error.Kind.Unsupported), "a partial remove past capacity fails");
    check.that(m.protect(0, 2 * P, 3).is_ok(), "protecting a whole region needs no slot");
    check.that(m.remove(4 * P, 6 * P).is_ok() && m.len() == regions.CAPACITY - 1, "removing a whole region needs no slot");
    check.that(m.insert(r(5000, 5001, 1, "x")).is_ok(), "the slot is reused");
}

int main(void) {
    test_insert_find();
    test_remove();
    test_protect();
    test_capacity();
    check.that(regions.page_aligned(8192) && !regions.page_aligned(8193), "page_aligned");
    check.that(regions.align_up(1, 4096).unwrap() == 4096 && regions.align_up(~u64(0), 4096).is_none(), "align_up");
    check.str_eq(regions.kind_name(regions.Kind.PageZero), "pagezero", "kind name");
    return check.finish("test_regions");
}
