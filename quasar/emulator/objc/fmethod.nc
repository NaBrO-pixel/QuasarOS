// emulator.objc.fmethod: NSMethodSignature, NSInvocation and message
// forwarding (docs/OBJC_RUNTIME.md §7, milestone O5).
//
// A method signature is parsed from an Objective-C type encoding
// ("v24@0:8@16"): one record per entry (the return type first, then
// self, _cmd and the arguments), each with its type text, its size and
// alignment on x86_64, and its System V class: one class per eightbyte
// (INTEGER or SSE) for a value of up to 16 bytes, MEMORY for a larger one
// or one with a long double. The parser takes the qualifiers
// (r n N o O R V A j), scalars, pointers, objects and blocks (@?), classes,
// selectors, C strings, bit-fields, arrays, structures and unions; the
// offsets between entries are skipped, as macOS ignores them too.
//
// An invocation keeps each argument in its own 16-byte-aligned cell and
// the return value in a buffer of at least 16 bytes. -invoke places the
// arguments as the System V ABI does (integer eightbytes in rdi..r9, SSE
// ones in xmm0..xmm7, a value that does not fit or is MEMORY on the
// stack, char and short sign- or zero-extended) and calls objc_msgSend,
// or objc_msgSend_stret with the return buffer first for a MEMORY return
// value, through dispatch.call_frame.
//
// Forwarding: a message nothing implements, after
// forwardingTargetForSelector:, reaches quasar_fnd_forward with the
// sender's saved registers (objc.dispatch). It asks the receiver for
// -methodSignatureForSelector:; nil, or a receiver without that method,
// leaves the message to the unknown-selector stop, as macOS does.
// Otherwise it reads the arguments out of the registers and the stack
// into an invocation, sends -forwardInvocation:, and puts the
// invocation's return value back into the registers (or the stret
// buffer). NSObject's -forwardInvocation: is -doesNotRecognizeSelector:.
//
// Differences from macOS: long double arguments and return values (D) are
// passed in memory rather than on the x87 stack; -retainArguments retains
// object arguments and the target but does not copy C strings or blocks;
// -frameLength is the sum of the arguments' sizes rounded to 8.
@mode(controlled) module emulator.objc.fmethod;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

constexpr u64 BAD = 0xffffffffffffffff;
constexpr u64 REC = 48;
constexpr u64 MAX_ENTRIES = 64;
constexpr u64 C_INT = 1;
constexpr u64 C_SSE = 2;
constexpr u64 MEMORY = 0x10000;

// ---- parsing type encodings -------------------------------------------------------------

u8 ch(u64 t, u64 i) { return base.load8(t + i); }
bool is_qual(u8 c) {
    return c == 'r' || c == 'n' || c == 'N' || c == 'o' || c == 'O' || c == 'R' || c == 'V' || c == 'A' || c == 'j' ||
           c == '+' || c == '!';
}
bool is_digit(u8 c) { return c >= '0' && c <= '9'; }
u64 skip_quals(u64 t, u64 i) {
    u64 k = i;
    while (is_qual(ch(t, k))) k++;
    return k;
}
u64 skip_digits(u64 t, u64 i) {
    u64 k = i;
    if (ch(t, k) == '-') k++;
    while (is_digit(ch(t, k))) k++;
    return k;
}
// Past a quoted name ("..."), i at the opening quote.
u64 skip_name(u64 t, u64 i) {
    u64 k = i + 1;
    while (ch(t, k) != 0 && ch(t, k) != '"') k++;
    if (ch(t, k) == '"') k++;
    return k;
}
u64 align_up(u64 v, u64 a) { return a <= 1 ? v : (v + a - 1) / a * a; }

// Records a scalar of class cls at offset off in the classification
// context ctx ({eightbyte 0, eightbyte 1, memory}); ctx 0 records nothing.
void leaf(u64 ctx, u64 off, u64 cls) {
    if (ctx == 0) return;
    if (cls == MEMORY) {
        base.store64(ctx + 16, 1);
        return;
    }
    if (off < 16) {
        u64 k = ctx + off / 8 * 8;
        base.store64(k, base.load64(k) | cls);
    }
}

// Walks the type at index i of t, at offset off of the outermost value:
// stores its size and alignment at out ({size, align}), records its
// scalars in ctx, and returns the index after it (BAD when it is not a
// type).
u64 walk(u64 t, u64 i0, u64 off, u64 ctx, u64 out, u32 depth) {
    if (depth > 32) return BAD;
    u64 i = skip_quals(t, i0);
    u8 c = ch(t, i);
    u64 size = 0;
    u64 al = 1;
    u64 next = i + 1;
    if (c == 'c' || c == 'C' || c == 'B') {
        size = 1;
        leaf(ctx, off, C_INT);
    } else if (c == 's' || c == 'S') {
        size = 2;
        al = 2;
        leaf(ctx, off, C_INT);
    } else if (c == 'i' || c == 'I' || c == 'l' || c == 'L') {
        size = 4;
        al = 4;
        leaf(ctx, off, C_INT);
    } else if (c == 'q' || c == 'Q' || c == '*' || c == '#' || c == ':' || c == '?') {
        size = 8;
        al = 8;
        leaf(ctx, off, C_INT);
    } else if (c == 'f') {
        size = 4;
        al = 4;
        leaf(ctx, off, C_SSE);
    } else if (c == 'd') {
        size = 8;
        al = 8;
        leaf(ctx, off, C_SSE);
    } else if (c == 'D') {
        size = 16;
        al = 16;
        leaf(ctx, off, MEMORY);
    } else if (c == 'v') {
        size = 0;
    } else if (c == '@') {
        size = 8;
        al = 8;
        leaf(ctx, off, C_INT);
        if (ch(t, next) == '?') {
            next++;
        } else if (ch(t, next) == '"') {
            next = skip_name(t, next);
        }
    } else if (c == '^') {
        u64[2] tmp = {};
        unsafe { next = walk(t, i + 1, 0, 0, u64(addr(&mut tmp)), depth + 1); }
        if (next == BAD) return BAD;
        size = 8;
        al = 8;
        leaf(ctx, off, C_INT);
    } else if (c == 'b') {
        next = skip_digits(t, i + 1);
        size = 4;
        al = 4;
        leaf(ctx, off, C_INT);
    } else if (c == '[') {
        u64 k = i + 1;
        u64 n = 0;
        while (is_digit(ch(t, k))) {
            n = n * 10 + u64(ch(t, k) - '0');
            k++;
        }
        u64[2] e = {};
        u64 after = 0;
        unsafe { after = walk(t, k, off, ctx, u64(addr(&mut e)), depth + 1); }
        if (after == BAD || ch(t, after) != ']') return BAD;
        unsafe {
            u64 es = e[0];
            for (u64 j = 1; j < n && es > 0 && off + j * es < 16; j++) {
                u64 again = walk(t, k, off + j * es, ctx, u64(addr(&mut e)), depth + 1);
            }
            size = n * es;
            al = e[1];
        }
        next = after + 1;
    } else if (c == '{' || c == '(') {
        bool uni = c == '(';
        u8 close = uni ? ')' : '}';
        u64 k = i + 1;
        while (ch(t, k) != 0 && ch(t, k) != '=' && ch(t, k) != close) k++;
        if (ch(t, k) == 0) return BAD;
        if (ch(t, k) == '=') k++;
        u64 cur = 0;
        while (ch(t, k) != close) {
            if (ch(t, k) == 0) return BAD;
            if (ch(t, k) == '"') {
                k = skip_name(t, k);
                continue;
            }
            u64[2] f = {};
            u64 after = 0;
            unsafe { after = walk(t, k, 0, 0, u64(addr(&mut f)), depth + 1); }
            if (after == BAD) return BAD;
            unsafe {
                u64 at = uni ? 0 : align_up(cur, f[1]);
                u64 again = walk(t, k, off + at, ctx, u64(addr(&mut f)), depth + 1);
                if (f[1] > al) al = f[1];
                if (uni) {
                    if (f[0] > cur) cur = f[0];
                } else {
                    cur = at + f[0];
                }
            }
            k = after;
        }
        size = align_up(cur, al);
        next = k + 1;
    } else {
        return BAD;
    }
    base.store64(out, size);
    base.store64(out + 8, al);
    return next;
}

// Whether the bytes of a and b (C strings) are equal.
bool same_text(u64 a, u64 b) {
    u64 i = 0;
    while (true) {
        u8 x = base.load8(a + i);
        if (x != base.load8(b + i)) return false;
        if (x == 0) return true;
        i++;
    }
    return true;
}

// ---- NSMethodSignature -------------------------------------------------------------------
//
// An instance: isa, types (a copy), the number of entries (return type
// included), the records ({type text, size, align, classes, first
// character}, REC bytes each), oneway.

u64 sig_types(u64 s) { return classes.rd(s + 8); }
u64 entries(u64 s) { return classes.rd(s + 16); }
u64 rec(u64 s, u64 k) { return classes.rd(s + 24) + k * REC; }
u64 rec_text(u64 r) { return classes.rd(r); }
u64 rec_size(u64 r) { return classes.rd(r + 8); }
u64 rec_classes(u64 r) { return classes.rd(r + 24); }
u8 rec_first(u64 r) { return u8(classes.rd(r + 32)); }
bool rec_memory(u64 r) { return (rec_classes(r) & MEMORY) != 0; }
u64 rec_class(u64 r, u64 e) { return (rec_classes(r) >> (e * 8)) & 0xff; }

u64 copy_bytes(u64 src, u64 n) {
    u64 p = base.mem_zalloc(usize(n + 1));
    base.copy(p, src, usize(n));
    return p;
}

// A new signature (+1) of class c for types, or 0 when they do not parse.
public u64 make_signature(u64 c, u64 types) {
    if (types == 0) return 0;
    u64 recs = base.mem_zalloc(usize(REC * MAX_ENTRIES));
    u64 n = 0;
    u64 i = 0;
    bool ok = true;
    u64 oneway = 0;
    while (ch(types, i) != 0) {
        if (n >= MAX_ENTRIES) {
            ok = false;
            break;
        }
        u64 q = skip_quals(types, i);
        if (n == 0) {
            for (u64 k = i; k < q; k++) {
                if (ch(types, k) == 'V') oneway = 1;
            }
        }
        u64[3] ctx = {};
        u64[2] out = {};
        u64 j = 0;
        unsafe { j = walk(types, q, 0, u64(addr(&mut ctx)), u64(addr(&mut out)), 0); }
        if (j == BAD) {
            ok = false;
            break;
        }
        u64 r = recs + n * REC;
        unsafe {
            u64 cw = ctx[0] | (ctx[1] << 8);
            if (ctx[2] != 0 || out[0] > 16) cw = MEMORY;
            classes.wr(r, copy_bytes(types + i, j - i));
            classes.wr(r + 8, out[0]);
            classes.wr(r + 16, out[1]);
            classes.wr(r + 24, cw);
            classes.wr(r + 32, u64(ch(types, q)));
        }
        i = skip_digits(types, j);
        n++;
    }
    if (!ok || n == 0) {
        for (u64 k = 0; k < n; k++) base.mem_free(classes.rd(recs + k * REC));
        base.mem_free(recs);
        return 0;
    }
    u64 len = 0;
    while (ch(types, len) != 0) len++;
    u64 s = nsobject.create(c, 0);
    classes.wr(s + 8, copy_bytes(types, len));
    classes.wr(s + 16, n);
    classes.wr(s + 24, recs);
    classes.wr(s + 32, oneway);
    return s;
}

void need_index(u64 s, u64 i, str what) {
    if (i < entries(s) - 1) return;
    buf.Buf t = buf.make();
    buf.text(&mut t, "-[NSMethodSignature ");
    buf.text(&mut t, what);
    buf.text(&mut t, "]: index (");
    buf.unsigned(&mut t, i);
    buf.text(&mut t, ") out of bounds [0, ");
    buf.signed(&mut t, i64(entries(s)) - 2);
    buf.byte(&mut t, ']');
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
}

extern "C" u64 quasar_NSMethodSignature_signatureWithObjCTypes(u64 c, u64 cmd, u64 types) {
    if (types == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSMethodSignature signatureWithObjCTypes:]: type signature is empty.");
    u64 s = make_signature(c, types);
    if (s == 0) {
        buf.Buf t = buf.make();
        buf.text(&mut t, "+[NSMethodSignature signatureWithObjCTypes:]: unsupported type encoding spec '");
        buf.text(&mut t, classes.cstr(types));
        buf.byte(&mut t, '\'');
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
    }
    return fbase.ar(s);
}
extern "C" u64 quasar_NSMethodSignature_numberOfArguments(u64 s, u64 cmd) { return entries(s) - 1; }
extern "C" u64 quasar_NSMethodSignature_getArgumentTypeAtIndex(u64 s, u64 cmd, u64 i) {
    need_index(s, i, "getArgumentTypeAtIndex:");
    return rec_text(rec(s, i + 1));
}
extern "C" u64 quasar_NSMethodSignature_methodReturnType(u64 s, u64 cmd) { return rec_text(rec(s, 0)); }
extern "C" u64 quasar_NSMethodSignature_methodReturnLength(u64 s, u64 cmd) { return rec_size(rec(s, 0)); }
extern "C" u64 quasar_NSMethodSignature_frameLength(u64 s, u64 cmd) {
    u64 n = 0;
    for (u64 k = 1; k < entries(s); k++) n = n + align_up(rec_size(rec(s, k)), 8);
    return n;
}
extern "C" u8 quasar_NSMethodSignature_isOneway(u64 s, u64 cmd) { return classes.rd(s + 32) != 0 ? 1 : 0; }
extern "C" u8 quasar_NSMethodSignature_isEqual(u64 s, u64 cmd, u64 o) {
    if (o == s) return 1;
    if (o == 0 || !fbase.kind_of(o, fbase.cls(fbase.NSMETHODSIGNATURE))) return 0;
    return same_text(sig_types(s), sig_types(o)) ? 1 : 0;
}
extern "C" u64 quasar_NSMethodSignature_hash(u64 s, u64 cmd) { return entries(s); }
extern "C" u64 quasar_NSMethodSignature_description(u64 s, u64 cmd) {
    buf.Buf t = buf.make();
    buf.text(&mut t, "<NSMethodSignature: 0x");
    buf.hex(&mut t, s);
    buf.text(&mut t, " types=\"");
    buf.text(&mut t, classes.cstr(sig_types(s)));
    buf.text(&mut t, "\">");
    return fbase.ar(string.from_ascii(t.p, t.len));
}
extern "C" void quasar_NSMethodSignature_dealloc(u64 s, u64 cmd) {
    for (u64 k = 0; k < entries(s); k++) base.mem_free(rec_text(rec(s, k)));
    base.mem_free(classes.rd(s + 24));
    base.mem_free(sig_types(s));
    nsobject.dispose(s);
}

// NSObject's -methodSignatureForSelector: (and the class method: a class's
// isa is its metaclass) and +instanceMethodSignatureForSelector:.
u64 signature_of(u64 c, u64 sel) {
    if (c == 0 || sel == 0) return 0;
    classes.LOCK.lock();
    u64 m = classes.find_method(c, sel);
    classes.LOCK.unlock();
    if (m == 0) return 0;
    u64 s = make_signature(fbase.cls(fbase.NSMETHODSIGNATURE), classes.rd(m + 8));
    return s != 0 ? fbase.ar(s) : 0;
}
extern "C" u64 quasar_NSObject_methodSignatureForSelector(u64 o, u64 cmd, u64 sel) { return signature_of(classes.isa(o), sel); }
extern "C" u64 quasar_NSObject_instanceMethodSignatureForSelector(u64 c, u64 cmd, u64 sel) { return signature_of(c, sel); }

// ---- NSInvocation ------------------------------------------------------------------------
//
// An instance: isa, signature (retained), argument cells, return buffer,
// whether the arguments are retained, the cells' offsets.

constexpr u32 INVOCATION_SIZE = 48;

u64 inv_sig(u64 v) { return classes.rd(v + 8); }
u64 cell(u64 v, u64 k) { return classes.rd(v + 16) + base.load64(classes.rd(v + 40) + k * 8); }
u64 ret_buf(u64 v) { return classes.rd(v + 24); }
bool retained(u64 v) { return classes.rd(v + 32) != 0; }

// A new invocation (+1) for signature s.
public u64 make_invocation(u64 s) {
    u64 v = nsobject.create(fbase.cls(fbase.NSINVOCATION), 0);
    u64 n = entries(s) - 1;
    u64 offs = base.mem_zalloc(usize(8 * (n + 1)));
    u64 total = 0;
    for (u64 k = 0; k < n; k++) {
        base.store64(offs + k * 8, total);
        u64 sz = rec_size(rec(s, k + 1));
        total = total + align_up(sz < 16 ? 16 : sz, 16);
    }
    u64 rs = rec_size(rec(s, 0));
    classes.wr(v + 8, fbase.retain(s));
    classes.wr(v + 16, base.mem_zalloc(usize(total + 16)));
    classes.wr(v + 24, base.mem_zalloc(usize(align_up(rs < 16 ? 16 : rs, 16))));
    classes.wr(v + 32, 0);
    classes.wr(v + 40, offs);
    return v;
}

void need_arg(u64 v, i64 i, str what) {
    i64 n = i64(entries(inv_sig(v))) - 1;
    if (i >= -1 && i < n) return;
    buf.Buf t = buf.make();
    buf.text(&mut t, "-[NSInvocation ");
    buf.text(&mut t, what);
    buf.text(&mut t, "]: index (");
    buf.signed(&mut t, i);
    buf.text(&mut t, ") out of bounds [-1, ");
    buf.signed(&mut t, n - 1);
    buf.byte(&mut t, ']');
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
}

// Where argument i lives (-1: the return value) and its record.
u64 slot_of(u64 v, i64 i) { return i < 0 ? ret_buf(v) : cell(v, u64(i)); }
u64 rec_of(u64 v, i64 i) { return rec(inv_sig(v), u64(i + 1)); }

bool is_object(u64 r) { return rec_first(r) == '@'; }

extern "C" u64 quasar_NSInvocation_invocationWithMethodSignature(u64 c, u64 cmd, u64 s) {
    if (s == 0 || !fbase.kind_of(s, fbase.cls(fbase.NSMETHODSIGNATURE)))
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSInvocation invocationWithMethodSignature:]: method signature argument cannot be nil");
    return fbase.ar(make_invocation(s));
}
extern "C" u64 quasar_NSInvocation_methodSignature(u64 v, u64 cmd) { return inv_sig(v); }
extern "C" void quasar_NSInvocation_getArgument(u64 v, u64 cmd, u64 p, i64 i) {
    need_arg(v, i, "getArgument:atIndex:");
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSInvocation getArgument:atIndex:]: NULL address argument");
    base.copy(p, slot_of(v, i), usize(rec_size(rec_of(v, i))));
}
extern "C" void quasar_NSInvocation_setArgument(u64 v, u64 cmd, u64 p, i64 i) {
    need_arg(v, i, "setArgument:atIndex:");
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSInvocation setArgument:atIndex:]: NULL address argument");
    u64 r = rec_of(v, i);
    u64 at = slot_of(v, i);
    if (retained(v) && is_object(r)) {
        u64 old = classes.rd(at);
        u64 now = classes.rd(p);
        if (now != 0) u64 kept = fbase.retain(now);
        classes.wr(at, now);
        if (old != 0) fbase.release(old);
        return;
    }
    base.copy(at, p, usize(rec_size(r)));
}
extern "C" void quasar_NSInvocation_getReturnValue(u64 v, u64 cmd, u64 p) {
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSInvocation getReturnValue:]: NULL address argument");
    base.copy(p, ret_buf(v), usize(rec_size(rec_of(v, -1))));
}
extern "C" void quasar_NSInvocation_setReturnValue(u64 v, u64 cmd, u64 p) {
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSInvocation setReturnValue:]: NULL address argument");
    base.copy(ret_buf(v), p, usize(rec_size(rec_of(v, -1))));
}
extern "C" u64 quasar_NSInvocation_target(u64 v, u64 cmd) { return entries(inv_sig(v)) > 1 ? classes.rd(cell(v, 0)) : 0; }
extern "C" void quasar_NSInvocation_setTarget(u64 v, u64 cmd, u64 t) {
    if (entries(inv_sig(v)) < 2) return;
    u64 at = cell(v, 0);
    if (retained(v)) {
        u64 old = classes.rd(at);
        if (t != 0) u64 kept = fbase.retain(t);
        classes.wr(at, t);
        if (old != 0) fbase.release(old);
        return;
    }
    classes.wr(at, t);
}
extern "C" u64 quasar_NSInvocation_selector(u64 v, u64 cmd) { return entries(inv_sig(v)) > 2 ? classes.rd(cell(v, 1)) : 0; }
extern "C" void quasar_NSInvocation_setSelector(u64 v, u64 cmd, u64 sel) {
    if (entries(inv_sig(v)) > 2) classes.wr(cell(v, 1), sel);
}
extern "C" void quasar_NSInvocation_retainArguments(u64 v, u64 cmd) {
    if (retained(v)) return;
    classes.wr(v + 32, 1);
    u64 s = inv_sig(v);
    for (u64 k = 0; k + 1 < entries(s); k++) {
        if (is_object(rec(s, k + 1))) {
            u64 o = classes.rd(cell(v, k));
            if (o != 0) u64 kept = fbase.retain(o);
        }
    }
}
extern "C" u8 quasar_NSInvocation_argumentsRetained(u64 v, u64 cmd) { return retained(v) ? 1 : 0; }
extern "C" void quasar_NSInvocation_dealloc(u64 v, u64 cmd) {
    u64 s = inv_sig(v);
    if (retained(v)) {
        for (u64 k = 0; k + 1 < entries(s); k++) {
            if (is_object(rec(s, k + 1))) {
                u64 o = classes.rd(cell(v, k));
                if (o != 0) fbase.release(o);
            }
        }
    }
    base.mem_free(classes.rd(v + 16));
    base.mem_free(classes.rd(v + 24));
    base.mem_free(classes.rd(v + 40));
    fbase.release(s);
    nsobject.dispose(v);
}

// n bytes (at most 8) at p as a little-endian word.
u64 load_n(u64 p, u64 n) {
    u64 v = 0;
    for (u64 k = 0; k < n && k < 8; k++) v = v | (u64(base.load8(p + k)) << (k * 8));
    return v;
}
void store_n(u64 p, u64 v, u64 n) {
    for (u64 k = 0; k < n && k < 8; k++) base.store8(p + k, u8((v >> (k * 8)) & 0xff));
}
// A char or short argument extended to a full register, as callers do.
u64 extend(u64 r, u64 v) {
    u8 f = rec_first(r);
    if (f == 'c' && (v & 0x80) != 0) return v | 0xffffffffffffff00;
    if (f == 's' && (v & 0x8000) != 0) return v | 0xffffffffffff0000;
    return v;
}
u64 eightbytes(u64 size) { return size > 8 ? 2 : 1; }
// Whether a value of record r fits the registers left (gp integer, sse
// SSE ones used so far).
bool fits(u64 r, u64 gp, u64 sse) {
    if (rec_memory(r)) return false;
    u64 ni = 0;
    u64 ns = 0;
    for (u64 e = 0; e < eightbytes(rec_size(r)); e++) {
        if ((rec_class(r, e) & C_INT) != 0) {
            ni++;
        } else {
            ns++;
        }
    }
    return gp + ni <= 6 && sse + ns <= 8;
}

constexpr u64 MAX_STACK = 512;

// -invoke: sends the message the invocation describes.
public void invoke(u64 v) {
    u64 s = inv_sig(v);
    u64 blk = base.mem_zalloc(160);
    u64 stack = base.mem_zalloc(usize(8 * MAX_STACK));
    u64 rr = rec(s, 0);
    bool stret = rec_memory(rr) && rec_size(rr) > 0;
    u64 gp = 0;
    u64 sse = 0;
    u64 sw = 0;
    if (stret) {
        base.store64(blk, ret_buf(v));
        gp = 1;
    }
    for (u64 k = 0; k + 1 < entries(s); k++) {
        u64 r = rec(s, k + 1);
        u64 size = rec_size(r);
        u64 p = cell(v, k);
        if (size == 0) continue;
        if (fits(r, gp, sse)) {
            for (u64 e = 0; e < eightbytes(size); e++) {
                u64 n = size - e * 8;
                u64 w = extend(r, load_n(p + e * 8, n > 8 ? 8 : n));
                if ((rec_class(r, e) & C_INT) != 0) {
                    base.store64(blk + gp * 8, w);
                    gp++;
                } else {
                    base.store64(blk + 48 + sse * 8, w);
                    sse++;
                }
            }
        } else {
            u64 words = align_up(size, 8) / 8;
            if (sw + words > MAX_STACK) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSInvocation invoke]: arguments too large");
            base.copy(stack + sw * 8, p, usize(size));
            sw = sw + words;
        }
    }
    base.store64(blk + 112, sw);
    base.store64(blk + 120, stack);
    dispatch.call_frame(stret ? dispatch.msgSend_stret() : dispatch.msgSend(), blk);
    if (!stret && rec_size(rr) > 0) {
        u64 ni = 0;
        u64 ns = 0;
        u64 size = rec_size(rr);
        for (u64 e = 0; e < eightbytes(size); e++) {
            u64 w = 0;
            if ((rec_class(rr, e) & C_INT) != 0) {
                w = base.load64(blk + 128 + ni * 8);
                ni++;
            } else {
                w = base.load64(blk + 144 + ns * 8);
                ns++;
            }
            u64 n = size - e * 8;
            store_n(ret_buf(v) + e * 8, w, n > 8 ? 8 : n);
        }
    }
    base.mem_free(stack);
    base.mem_free(blk);
}
extern "C" void quasar_NSInvocation_invoke(u64 v, u64 cmd) { invoke(v); }
extern "C" void quasar_NSInvocation_invokeWithTarget(u64 v, u64 cmd, u64 t) {
    quasar_NSInvocation_setTarget(v, cmd, t);
    invoke(v);
}

// ---- forwarding --------------------------------------------------------------------------

static u64 SEL_SIGNATURE = 0;
static u64 SEL_FORWARD_INVOCATION = 0;

// The forwarding handler (dispatch.set_forwarding): frame holds the
// sender's registers (rdi..r9 at 0..40, xmm0..xmm7 at 64..176, 16 bytes
// apart) and its stack arguments start at frame + 208.
public extern "C" u64 quasar_fnd_forward(u64 frame, u64 stret_call) {
    bool stret = stret_call != 0;
    u64 receiver = classes.rd(frame + (stret ? 8 : 0));
    u64 sel = classes.rd(frame + (stret ? 16 : 8));
    u64 ssig = 0;
    u64 sfwd = 0;
    unsafe {
        if (SEL_SIGNATURE == 0) {
            SEL_SIGNATURE = fbase.sel("methodSignatureForSelector:");
            SEL_FORWARD_INVOCATION = fbase.sel("forwardInvocation:");
        }
        ssig = SEL_SIGNATURE;
        sfwd = SEL_FORWARD_INVOCATION;
    }
    if (sel == ssig || sel == sfwd) return 0;
    if (dispatch.responds(receiver, ssig) == 0 || dispatch.responds(receiver, sfwd) == 0) return 0;
    u64 s = fbase.send1(receiver, ssig, sel);
    if (s == 0 || !fbase.kind_of(s, fbase.cls(fbase.NSMETHODSIGNATURE))) return 0;
    u64 v = make_invocation(s);
    u64 gp = stret ? 1 : 0;
    u64 sse = 0;
    u64 sw = 0;
    for (u64 k = 0; k + 1 < entries(s); k++) {
        u64 r = rec(s, k + 1);
        u64 size = rec_size(r);
        u64 p = cell(v, k);
        if (size == 0) continue;
        if (fits(r, gp, sse)) {
            for (u64 e = 0; e < eightbytes(size); e++) {
                u64 src = 0;
                if ((rec_class(r, e) & C_INT) != 0) {
                    src = frame + gp * 8;
                    gp++;
                } else {
                    src = frame + 64 + sse * 16;
                    sse++;
                }
                u64 n = size - e * 8;
                base.copy(p + e * 8, src, usize(n > 8 ? 8 : n));
            }
        } else {
            base.copy(p, frame + 208 + sw * 8, usize(size));
            sw = sw + align_up(size, 8) / 8;
        }
    }
    u64 ignored = fbase.send1(receiver, sfwd, v);
    u64 rr = rec(s, 0);
    u64 size = rec_size(rr);
    if (stret) {
        if (rec_memory(rr)) base.copy(classes.rd(frame), ret_buf(v), usize(size));
    } else if (size > 0 && !rec_memory(rr)) {
        u64 ni = 0;
        u64 ns = 0;
        for (u64 e = 0; e < eightbytes(size); e++) {
            u64 n = size - e * 8;
            u64 w = load_n(ret_buf(v) + e * 8, n > 8 ? 8 : n);
            if ((rec_class(rr, e) & C_INT) != 0) {
                base.store64(frame + (ni == 0 ? 0 : 16), w);
                ni++;
            } else {
                base.store64(frame + 64 + ns * 16, w);
                base.store64(frame + 72 + ns * 16, 0);
                ns++;
            }
        }
    } else {
        base.store64(frame, 0);
        base.store64(frame + 16, 0);
        base.store64(frame + 64, 0);
        base.store64(frame + 80, 0);
    }
    fbase.release(v);
    return 1;
}

// NSObject's -forwardInvocation:: the unknown-selector stop.
extern "C" void quasar_NSObject_forwardInvocation(u64 o, u64 cmd, u64 v) {
    dispatch.not_recognized(o, v != 0 ? quasar_NSInvocation_selector(v, 0) : cmd);
}

// ---- the classes (classes.LOCK held) -----------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    fbase.im(root, "methodSignatureForSelector:", "@24@0:8:16", base.fn_addr(quasar_NSObject_methodSignatureForSelector));
    fbase.cm(root, "methodSignatureForSelector:", "@24@0:8:16", base.fn_addr(quasar_NSObject_methodSignatureForSelector));
    fbase.cm(root, "instanceMethodSignatureForSelector:", "@24@0:8:16", base.fn_addr(quasar_NSObject_instanceMethodSignatureForSelector));
    fbase.im(root, "forwardInvocation:", "v24@0:8@16", base.fn_addr(quasar_NSObject_forwardInvocation));
    fbase.cm(root, "forwardInvocation:", "v24@0:8@16", base.fn_addr(quasar_NSObject_forwardInvocation));

    u64 ms = fbase.define("NSMethodSignature", root, 0, 40);
    fbase.set_cls(fbase.NSMETHODSIGNATURE, ms);
    fbase.cm(ms, "signatureWithObjCTypes:", "@24@0:8r*16", base.fn_addr(quasar_NSMethodSignature_signatureWithObjCTypes));
    fbase.im(ms, "numberOfArguments", "Q16@0:8", base.fn_addr(quasar_NSMethodSignature_numberOfArguments));
    fbase.im(ms, "getArgumentTypeAtIndex:", "r*24@0:8Q16", base.fn_addr(quasar_NSMethodSignature_getArgumentTypeAtIndex));
    fbase.im(ms, "methodReturnType", "r*16@0:8", base.fn_addr(quasar_NSMethodSignature_methodReturnType));
    fbase.im(ms, "methodReturnLength", "Q16@0:8", base.fn_addr(quasar_NSMethodSignature_methodReturnLength));
    fbase.im(ms, "frameLength", "Q16@0:8", base.fn_addr(quasar_NSMethodSignature_frameLength));
    fbase.im(ms, "isOneway", "c16@0:8", base.fn_addr(quasar_NSMethodSignature_isOneway));
    fbase.im(ms, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSMethodSignature_isEqual));
    fbase.im(ms, "hash", "Q16@0:8", base.fn_addr(quasar_NSMethodSignature_hash));
    fbase.im(ms, "description", "@16@0:8", base.fn_addr(quasar_NSMethodSignature_description));
    fbase.im(ms, "dealloc", "v16@0:8", base.fn_addr(quasar_NSMethodSignature_dealloc));

    u64 iv = fbase.define("NSInvocation", root, 0, INVOCATION_SIZE);
    fbase.set_cls(fbase.NSINVOCATION, iv);
    fbase.cm(iv, "invocationWithMethodSignature:", "@24@0:8@16", base.fn_addr(quasar_NSInvocation_invocationWithMethodSignature));
    fbase.im(iv, "methodSignature", "@16@0:8", base.fn_addr(quasar_NSInvocation_methodSignature));
    fbase.im(iv, "getArgument:atIndex:", "v32@0:8^v16q24", base.fn_addr(quasar_NSInvocation_getArgument));
    fbase.im(iv, "setArgument:atIndex:", "v32@0:8^v16q24", base.fn_addr(quasar_NSInvocation_setArgument));
    fbase.im(iv, "getReturnValue:", "v24@0:8^v16", base.fn_addr(quasar_NSInvocation_getReturnValue));
    fbase.im(iv, "setReturnValue:", "v24@0:8^v16", base.fn_addr(quasar_NSInvocation_setReturnValue));
    fbase.im(iv, "target", "@16@0:8", base.fn_addr(quasar_NSInvocation_target));
    fbase.im(iv, "setTarget:", "v24@0:8@16", base.fn_addr(quasar_NSInvocation_setTarget));
    fbase.im(iv, "selector", ":16@0:8", base.fn_addr(quasar_NSInvocation_selector));
    fbase.im(iv, "setSelector:", "v24@0:8:16", base.fn_addr(quasar_NSInvocation_setSelector));
    fbase.im(iv, "retainArguments", "v16@0:8", base.fn_addr(quasar_NSInvocation_retainArguments));
    fbase.im(iv, "argumentsRetained", "c16@0:8", base.fn_addr(quasar_NSInvocation_argumentsRetained));
    fbase.im(iv, "invoke", "v16@0:8", base.fn_addr(quasar_NSInvocation_invoke));
    fbase.im(iv, "invokeWithTarget:", "v24@0:8@16", base.fn_addr(quasar_NSInvocation_invokeWithTarget));
    fbase.im(iv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSInvocation_dealloc));
}

// The size of the single type encoded at t (a C string), or BAD when t is
// not exactly one type (NSValue, docs/FOUNDATION.md F1).
public u64 type_size(u64 t) {
    if (t == 0) return BAD;
    u64[2] out = {};
    u64 stop = 0;
    unsafe { stop = walk(t, 0, 0, 0, u64(addr(&mut out[0])), 0); }
    if (stop == BAD || ch(t, stop) != 0) return BAD;
    return out[0];
}
public u64 bad() { return BAD; }
