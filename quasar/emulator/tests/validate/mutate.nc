// Mach-O mutation tool for the validation suite (docs/VALIDATION.md §3).
//
//   mutate IN OUTDIR COUNT SEED
//
// Writes COUNT damaged copies of IN as OUTDIR/m0 ... OUTDIR/m<COUNT-1>.
// The mutations are deterministic for a given SEED, so a failure can be
// reproduced from the file name and the seed printed by the suite:
//   - flip 1 to 8 random bits anywhere;
//   - set a 32-bit word in the first 4 KiB (header and load commands) to
//     a boundary value: 0, 1, 0x7fffffff, 0x80000000, 0xffffffff, the
//     file size, or the word plus or minus one;
//   - set a 64-bit word in the first 4 KiB to a boundary value;
//   - truncate the file at a random length;
//   - overwrite a random run of up to 64 bytes with one random byte.
@mode(controlled) module emulator.tests.validate.mutate;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};

struct Rng { u64 s; }
impl Rng {
    // xorshift64*
    @overflow(wrap) u64 next(Self& self) {
        u64 x = self->s;
        x = x ^ (x >> 12);
        x = x ^ (x << 25);
        x = x ^ (x >> 27);
        self->s = x;
        return x * 0x2545F4914F6CDD1D;
    }
    u64 below(Self& self, u64 n) { return n == 0 ? 0 : self->next() % n; }
}

optional<u64> number(str s) {
    if (s.len == 0) return none;
    u64 v = 0;
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < '0' || s[i] > '9' || v > 100000000000) return none;
        v = v * 10 + u64(s[i] - '0');
    }
    return some(v);
}

void put32(Vec<u8, Heap>& b, usize at, u32 v) {
    for (usize i = 0; i < 4; i++) *b->at_mut(at + i) = u8((v >> u32(8 * i)) & 0xff);
}
u32 get32(const Vec<u8, Heap>& b, usize at) {
    u32 v = 0;
    for (usize i = 0; i < 4; i++) v = v | (u32(*b->at(at + i)) << u32(8 * i));
    return v;
}
void put64(Vec<u8, Heap>& b, usize at, u64 v) {
    for (usize i = 0; i < 8; i++) *b->at_mut(at + i) = u8((v >> u64(8 * i)) & 0xff);
}

@overflow(wrap) u32 boundary32(Rng& r, u32 old, usize size) {
    switch (r->below(7)) {
        case 0: return 0;
        case 1: return 1;
        case 2: return 0x7fffffff;
        case 3: return 0x80000000;
        case 4: return 0xffffffff;
        case 5: return u32(size);
        default: return r->below(2) == 0 ? old + 1 : old - 1;
    }
}

u64 boundary64(Rng& r) {
    switch (r->below(4)) {
        case 0: return 0;
        case 1: return 0x7fffffffffffffff;
        case 2: return 0x8000000000000000;
        default: return 0xffffffffffffffff;
    }
}

// One damaged copy of data.
Vec<u8, Heap> mutate(Rng& r, slice<const u8> data) {
    Vec<u8, Heap> b = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i < data.len; i++) b.push(data[i]);
    usize n = data.len;
    if (n < 8) return b;
    usize head = n < 4096 ? n : 4096;
    switch (r->below(5)) {
        case 0: {
            u64 flips = 1 + r->below(8);
            for (u64 k = 0; k < flips; k++) {
                usize at = usize(r->below(u64(n)));
                *b.at_mut(at) = *b.at(at) ^ u8(1 << u8(r->below(8)));
            }
            break;
        }
        case 1: {
            usize at = usize(r->below(u64(head - 3))) & ~usize(3);
            u32 v = boundary32(r, get32(&b, at), n);
            put32(&mut b, at, v);
            break;
        }
        case 2: {
            if (head < 8) break;
            usize at = usize(r->below(u64(head - 7))) & ~usize(7);
            put64(&mut b, at, boundary64(r));
            break;
        }
        case 3: {
            usize keep = usize(r->below(u64(n)));
            while (b.len() > keep) b.pop();
            break;
        }
        default: {
            usize at = usize(r->below(u64(n)));
            usize len = 1 + usize(r->below(64));
            u8 v = u8(r->below(256));
            for (usize i = at; i < n && i < at + len; i++) *b.at_mut(i) = v;
            break;
        }
    }
    return b;
}

void push_number(String<Heap>& s, u64 v) {
    u8[20] d = {};
    usize n = 0;
    do {
        d[n] = u8(u64('0') + v % 10);
        n++;
        v = v / 10;
    } while (v > 0);
    while (n > 0) {
        n--;
        s->push(d[n]);
    }
}

i32 run() {
    if (env.args_len() != 5) {
        io.eprintln("usage: mutate IN OUTDIR COUNT SEED");
        return 2;
    }
    str input = env.arg(1).unwrap();
    str dir = env.arg(2).unwrap();
    auto count = number(env.arg(3).unwrap());
    auto seed = number(env.arg(4).unwrap());
    if (!count.is_some() || !seed.is_some()) {
        io.eprintln("mutate: COUNT and SEED must be decimal numbers");
        return 2;
    }
    String<Heap> s = String::<Heap>.with(Heap.new());
    if (fs.read_to_string(input) is ok(t)) {
        s = t;
    } else {
        io.eprintln("mutate: cannot read {}", input);
        return 4;
    }
    str bytes = s.as_str();
    Rng r = Rng{.s = seed.unwrap() * 2 + 1};
    for (u64 i = 0; i < count.unwrap(); i++) {
        Vec<u8, Heap> m = mutate(&mut r, bytes);
        String<Heap> out = String::<Heap>.from(dir, Heap.new());
        out.push_str("/m");
        push_number(&mut out, i);
        if (fs.write_file(out.as_str(), m.as_slice()) is err(e)) {
            io.eprintln("mutate: {}: {}", out.as_str(), e);
            return 4;
        }
    }
    return 0;
}

int main(void) {
    return run();
}
