// emulator.objc.fpredicate: NSPredicate, NSComparisonPredicate,
// NSCompoundPredicate and NSExpression (docs/FOUNDATION.md F6c), from
// Apple's "Predicate Programming Guide" (its "Predicate Format String
// Syntax" chapter) and Foundation's documentation.
//
// Format strings: comparisons (=, ==, !=, <>, <, <=, =<, >, >=, =>,
// BETWEEN, BEGINSWITH, ENDSWITH, CONTAINS, LIKE with * and ?, IN), the
// [c], [d] and [cd] options, AND/&&, OR/||, NOT/!, parentheses,
// TRUEPREDICATE and FALSEPREDICATE, the ANY/SOME, ALL and NONE
// modifiers; expressions: key paths (with KVC's collection operators),
// SELF, $variables, nil/NULL, TRUE/YES, FALSE/NO, numbers (decimal,
// 0x hexadecimal, with a fraction or exponent a double), quoted strings
// ('...' or "..." with \ escapes), {aggregates}, + - * / arithmetic, and
// the arguments %@, %K (a key path), %d %i %ld %li %lld %lli %u %lu %llu
// (integers) and %f %lf (doubles), from the variadic list or an argument
// array. A malformed format raises NSInvalidArgumentException ("Unable
// to parse the format string ...").
//
// Evaluation: == and != use isEqual: (nil equals only nil); the
// orderings use compare: (nil never orders); with [c] or [d] both
// strings are folded first (case, diacritics) as
// -[NSString stringByFoldingWithOptions:locale:] does. BEGINSWITH,
// ENDSWITH and LIKE need strings (anything else raises
// NSInvalidArgumentException; nil is false). CONTAINS on a collection is
// membership, on a string a substring test; IN is CONTAINS reversed.
// BETWEEN takes a two-element aggregate {low, high}, inclusive. ANY is
// true when some element of the left collection satisfies the
// comparison, ALL when every one does, NONE when none does. A variable
// without a binding raises NSInvalidArgumentException. Arithmetic on two
// integers stays integral except division, which gives a double.
//
// MATCHES (since F7a) matches the whole string against an ICU pattern
// (libraries/cf/regex.nc); a pattern that does not compile raises
// NSInvalidArgumentException when evaluated.
//
// Planned: FUNCTION(), the aggregate functions (sum:,
// count: ...), SUBQUERY, array indexing ([FIRST], [LAST], [SIZE], [n]),
// the [n] option (accepted, no effect), NSExpression's
// expressionWithFormat:, custom-selector predicates, NSCoding of
// predicates.
@mode(controlled) module emulator.objc.fpredicate;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.regex;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
u64 sel(str s) { return fbase.sel(s); }
u64 retain(u64 o) { return o == 0 ? 0 : arc.quasar_objc_retain(o); }
void release(u64 o) { if (o != 0) arc.quasar_objc_release(o); }

// ---- constants (Apple's documented values) --------------------------------------------------

public constexpr u64 OP_LESS = 0;
public constexpr u64 OP_LESS_EQUAL = 1;
public constexpr u64 OP_GREATER = 2;
public constexpr u64 OP_GREATER_EQUAL = 3;
public constexpr u64 OP_EQUAL = 4;
public constexpr u64 OP_NOT_EQUAL = 5;
public constexpr u64 OP_MATCHES = 6;
public constexpr u64 OP_LIKE = 7;
public constexpr u64 OP_BEGINS = 8;
public constexpr u64 OP_ENDS = 9;
public constexpr u64 OP_IN = 10;
public constexpr u64 OP_CONTAINS = 99;
public constexpr u64 OP_BETWEEN = 100;
public constexpr u64 OPT_CASE = 1;
public constexpr u64 OPT_DIACRITIC = 2;
public constexpr u64 OPT_NORMALIZED = 4;
public constexpr u64 MOD_DIRECT = 0;
public constexpr u64 MOD_ALL = 1;
public constexpr u64 MOD_ANY = 2;
public constexpr u64 NOT_TYPE = 0;
public constexpr u64 AND_TYPE = 1;
public constexpr u64 OR_TYPE = 2;
public constexpr u64 E_CONSTANT = 0;
public constexpr u64 E_SELF = 1;
public constexpr u64 E_VARIABLE = 2;
public constexpr u64 E_KEYPATH = 3;
public constexpr u64 E_FUNCTION = 4;
public constexpr u64 E_AGGREGATE = 14;

// ---- objects --------------------------------------------------------------------------------
//
// NSPredicate (24 bytes): +8 kind (1 true, 2 false, 3 block), +16 the
// block (copied).
// NSComparisonPredicate (64): +24 left, +32 right, +40 operator, +48
// options, +56 modifier.
// NSCompoundPredicate (40): +24 type, +32 subpredicates (an NSArray).
// NSExpression (32): +8 type, +16 the constant, variable name, key path
// or function name (retained), +24 the arguments or aggregate elements
// (an NSArray of expressions, retained).

static u64 C_PRED = 0;
static u64 C_CMP = 0;
static u64 C_COMPOUND = 0;
static u64 C_EXPR = 0;
u64 c_pred() { unsafe { return C_PRED; } }
u64 c_cmp() { unsafe { return C_CMP; } }
u64 c_compound() { unsafe { return C_COMPOUND; } }
u64 c_expr() { unsafe { return C_EXPR; } }

bool is_cmp(u64 p) { return fbase.kind_of(p, c_cmp()); }
bool is_compound(u64 p) { return fbase.kind_of(p, c_compound()); }
bool is_string(u64 o) { return o != 0 && fbase.kind_of(o, fbase.cls(fbase.NSSTRING)); }
bool is_collection(u64 o) {
    return o != 0 && (fbase.kind_of(o, fbase.cls(fbase.NSARRAY)) || fbase.kind_of(o, fbase.cls(fbase.NSSET)) || fbase.kind_of(o, fbase.cls(fbase.NSORDEREDSET)));
}
// The elements of collection o as an NSArray (+0).
u64 elements(u64 o) {
    if (fbase.kind_of(o, fbase.cls(fbase.NSARRAY))) return o;
    return dispatch.send0(dispatch.send0(o, sel("objectEnumerator")), sel("allObjects"));
}

// New objects (+0, autoreleased; holders retain).
u64 new_expr(u64 type, u64 value, u64 args) {
    u64 e = nsobject.create(c_expr(), 0);
    wr(e, 8, type);
    wr(e, 16, retain(value));
    wr(e, 24, retain(args));
    return fbase.ar(e);
}
u64 new_cmp(u64 l, u64 r, u64 op, u64 opts, u64 modifier) {
    u64 p = nsobject.create(c_cmp(), 0);
    wr(p, 24, retain(l));
    wr(p, 32, retain(r));
    wr(p, 40, op);
    wr(p, 48, opts);
    wr(p, 56, modifier);
    return fbase.ar(p);
}
u64 new_compound(u64 type, u64 subs) {
    u64 p = nsobject.create(c_compound(), 0);
    wr(p, 24, type);
    wr(p, 32, dispatch.send0(subs, sel("copy")));
    return fbase.ar(p);
}
u64 new_value(bool v) {
    u64 p = nsobject.create(c_pred(), 0);
    wr(p, 8, v ? 1 : 2);
    return fbase.ar(p);
}
u64 array2(u64 a, u64 b) {
    u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    u64 x = dispatch.send1(m, sel("addObject:"), a);
    if (b != 0) x = dispatch.send1(m, sel("addObject:"), b);
    return m;
}
u64 num_int(i64 v) { return fbase.ar(number.make_int(v)); }
u64 num_double(f64 v) { return fbase.ar(number.make_double(v)); }
u64 str_of(str s) { return fbase.ar(string.from_str(s)); }

extern "C" void quasar_NSPredicate_dealloc(u64 p, u64 cmd) {
    if (rd(p, 16) != 0) blocks.quasar_Block_release(rd(p, 16));
    nsobject.dispose(p);
}
extern "C" void quasar_NSComparisonPredicate_dealloc(u64 p, u64 cmd) {
    release(rd(p, 24));
    release(rd(p, 32));
    nsobject.dispose(p);
}
extern "C" void quasar_NSCompoundPredicate_dealloc(u64 p, u64 cmd) {
    release(rd(p, 32));
    nsobject.dispose(p);
}
extern "C" void quasar_NSExpression_dealloc(u64 e, u64 cmd) {
    release(rd(e, 16));
    release(rd(e, 24));
    nsobject.dispose(e);
}
// Immutable: a copy is the object.
extern "C" u64 quasar_NSPredicate_copyWithZone(u64 p, u64 cmd, u64 zone) { return retain(p); }

// ---- the parser -----------------------------------------------------------------------------

struct Parser {
    u64 fmt;
    i64 pos;
    i64 len;
    u64 args;
    i64 argi;
    u64 va;
    bool failed;
}

u32 cur(Parser& p) { return p->pos < p->len ? u32(string.at(p->fmt, p->pos)) : 0; }
u32 ahead(Parser& p, i64 k) { return p->pos + k < p->len ? u32(string.at(p->fmt, p->pos + k)) : 0; }
bool is_space(u32 c) { return c == u32(' ') || c == u32('\t') || c == u32('\n') || c == u32('\r'); }
bool is_alpha(u32 c) { return (c >= u32('a') && c <= u32('z')) || (c >= u32('A') && c <= u32('Z')) || c == u32('_') || c >= 0x80; }
bool is_digit(u32 c) { return c >= u32('0') && c <= u32('9'); }
void skip(Parser& p) { while (is_space(cur(p))) p->pos++; }
u64 fail(Parser& p) {
    p->failed = true;
    return 0;
}
// Consumes the symbol t (after spaces) when it is next.
bool sym(Parser& p, str t) {
    skip(p);
    for (usize i = 0; i < t.len; i++) {
        if (ahead(p, i64(i)) != u32(t[i])) return false;
    }
    p->pos = p->pos + i64(t.len);
    return true;
}
// The length of the word (letters, digits, _) at the position.
i64 word_len(Parser& p) {
    if (!is_alpha(cur(p))) return 0;
    i64 n = 0;
    while (is_alpha(ahead(p, n)) || is_digit(ahead(p, n))) n++;
    return n;
}
u32 upper(u32 c) { return c >= u32('a') && c <= u32('z') ? c - 32 : c; }
// Whether the next word is keyword k (any case).
bool is_kw(Parser& p, str k) {
    skip(p);
    i64 n = word_len(p);
    if (n != i64(k.len)) return false;
    for (usize i = 0; i < k.len; i++) {
        if (upper(ahead(p, i64(i))) != u32(k[i])) return false;
    }
    return true;
}
bool kw(Parser& p, str k) {
    if (!is_kw(p, k)) return false;
    p->pos = p->pos + i64(k.len);
    return true;
}
bool reserved(Parser& p) {
    return is_kw(p, "AND") || is_kw(p, "OR") || is_kw(p, "NOT") || is_kw(p, "IN") || is_kw(p, "LIKE") || is_kw(p, "MATCHES") || is_kw(p, "CONTAINS") || is_kw(p, "BEGINSWITH") || is_kw(p, "ENDSWITH") || is_kw(p, "BETWEEN") || is_kw(p, "ANY") || is_kw(p, "ALL") || is_kw(p, "SOME") || is_kw(p, "NONE") || is_kw(p, "TRUEPREDICATE") || is_kw(p, "FALSEPREDICATE");
}

// The next argument (an object from the array, or a word from the list).
u64 next_arg(Parser& p, bool& ok) {
    if (p->args != 0) {
        u64 n = dispatch.send0(p->args, sel("count"));
        if (u64(p->argi) >= n) {
            *ok = false;
            return 0;
        }
        u64 v = dispatch.send1(p->args, sel("objectAtIndex:"), u64(p->argi));
        p->argi++;
        return v;
    }
    if (p->va == 0) {
        *ok = false;
        return 0;
    }
    return fbase.va_next(p->va);
}
f64 next_double(Parser& p, bool& ok) {
    if (p->args != 0) {
        u64 v = next_arg(p, ok);
        return v == 0 ? 0.0 : number.as_double(v);
    }
    if (p->va == 0) {
        *ok = false;
        return 0.0;
    }
    u64 va = p->va;
    u32 fp = base.load32(va + 4);
    if (fp < 176) {
        base.store32(va + 4, fp + 16);
        return bitcast::<f64>(base.load64(base.load64(va + 16) + u64(fp)));
    }
    u64 o = base.load64(va + 8);
    base.store64(va + 8, o + 8);
    return bitcast::<f64>(base.load64(o));
}

// A % argument.
u64 parse_arg(Parser& p) {
    p->pos++;
    i64 longs = 0;
    while (cur(p) == u32('l') || cur(p) == u32('q')) {
        longs++;
        p->pos++;
    }
    u32 c = cur(p);
    p->pos++;
    bool ok = true;
    if (longs == 0 && c == u32('@')) {
        u64 v = next_arg(p, &mut ok);
        if (!ok) return fail(p);
        return new_expr(E_CONSTANT, v, 0);
    }
    if (longs == 0 && c == u32('K')) {
        u64 v = next_arg(p, &mut ok);
        if (!ok || !is_string(v)) return fail(p);
        return new_expr(E_KEYPATH, v, 0);
    }
    if (c == u32('d') || c == u32('i') || c == u32('u')) {
        if (p->args != 0) {
            u64 v = next_arg(p, &mut ok);
            if (!ok) return fail(p);
            return new_expr(E_CONSTANT, v, 0);
        }
        u64 w = next_arg(p, &mut ok);
        if (!ok) return fail(p);
        i64 v = 0;
        if (longs == 0) {
            v = c == u32('u') ? i64(w & 0xffffffff) : i64(bitcast::<i32>(u32(w & 0xffffffff)));
        } else {
            v = bitcast::<i64>(w);
        }
        return new_expr(E_CONSTANT, num_int(v), 0);
    }
    if (c == u32('f') || c == u32('g') || c == u32('e')) {
        f64 d = next_double(p, &mut ok);
        if (!ok) return fail(p);
        return new_expr(E_CONSTANT, num_double(d), 0);
    }
    return fail(p);
}

// A quoted string.
u64 parse_string(Parser& p) {
    u32 q = cur(p);
    p->pos++;
    buf.Buf b = buf.make();
    bool closed = false;
    while (p->pos < p->len && !closed) {
        u32 c = cur(p);
        p->pos++;
        if (c == q) {
            closed = true;
        } else if (c == u32('\\') && p->pos < p->len) {
            u32 e = cur(p);
            p->pos++;
            if (e == u32('n')) { buf.byte(&mut b, 10); } else if (e == u32('t')) { buf.byte(&mut b, 9); } else if (e == u32('r')) { buf.byte(&mut b, 13); } else { buf.scalar(&mut b, e); }
        } else if (c >= 0xd800 && c < 0xdc00 && p->pos < p->len) {
            u32 lo = cur(p);
            p->pos++;
            buf.scalar(&mut b, 0x10000 + ((c - 0xd800) << 10) + (lo - 0xdc00));
        } else {
            buf.scalar(&mut b, c);
        }
    }
    if (!closed) {
        buf.release(&mut b);
        return fail(p);
    }
    u64 s = fbase.ar(string.from_bytes(b.p, b.len, string.ENC_UTF8));
    buf.release(&mut b);
    return new_expr(E_CONSTANT, s, 0);
}

// A number.
u64 parse_number(Parser& p) {
    if (cur(p) == u32('0') && (ahead(p, 1) == u32('x') || ahead(p, 1) == u32('X'))) {
        p->pos = p->pos + 2;
        u64 v = 0;
        i64 n = 0;
        while (true) {
            u32 c = cur(p);
            u64 d = 16;
            if (is_digit(c)) d = u64(c - u32('0'));
            if (c >= u32('a') && c <= u32('f')) d = u64(c - u32('a') + 10);
            if (c >= u32('A') && c <= u32('F')) d = u64(c - u32('A') + 10);
            if (d == 16) break;
            if (v > 0x0fffffffffffffff) return fail(p);
            v = v * 16 + d;
            p->pos++;
            n++;
        }
        if (n == 0) return fail(p);
        return new_expr(E_CONSTANT, num_int(bitcast::<i64>(v)), 0);
    }
    i64 start = p->pos;
    bool frac = false;
    while (is_digit(cur(p))) p->pos++;
    if (cur(p) == u32('.') && is_digit(ahead(p, 1))) {
        frac = true;
        p->pos++;
        while (is_digit(cur(p))) p->pos++;
    }
    if ((cur(p) == u32('e') || cur(p) == u32('E')) && (is_digit(ahead(p, 1)) || ((ahead(p, 1) == u32('-') || ahead(p, 1) == u32('+')) && is_digit(ahead(p, 2))))) {
        frac = true;
        p->pos = p->pos + 2;
        while (is_digit(cur(p))) p->pos++;
    }
    u64 s = fbase.ar(string.quasar_CFStringCreateWithSubstring(0, p->fmt, string.Range{.loc = start, .len = p->pos - start}));
    if (frac) return new_expr(E_CONSTANT, num_double(string.quasar_CFStringGetDoubleValue(s)), 0);
    i64 v = 0;
    for (i64 i = start; i < p->pos; i++) {
        i64 d = i64(string.at(p->fmt, i)) - 48;
        if (v > (9223372036854775807 - d) / 10) return fail(p);
        v = v * 10 + d;
    }
    return new_expr(E_CONSTANT, num_int(v), 0);
}

// A key path: words (or @operators) joined by dots.
u64 parse_keypath(Parser& p) {
    i64 start = p->pos;
    while (true) {
        if (cur(p) == u32('@')) p->pos++;
        i64 n = word_len(p);
        if (n == 0) return fail(p);
        p->pos = p->pos + n;
        if (cur(p) == u32('.') && (is_alpha(ahead(p, 1)) || ahead(p, 1) == u32('@'))) {
            p->pos++;
        } else {
            break;
        }
    }
    u64 s = fbase.ar(string.quasar_CFStringCreateWithSubstring(0, p->fmt, string.Range{.loc = start, .len = p->pos - start}));
    return new_expr(E_KEYPATH, s, 0);
}

u64 parse_atom(Parser& p) {
    skip(p);
    u32 c = cur(p);
    if (c == u32('(')) {
        p->pos++;
        u64 e = parse_expr(p);
        if (e == 0 || !sym(p, ")")) return fail(p);
        return e;
    }
    if (c == u32('{')) {
        p->pos++;
        u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
        if (!sym(p, "}")) {
            while (true) {
                u64 e = parse_expr(p);
                if (e == 0) return fail(p);
                u64 x = dispatch.send1(m, sel("addObject:"), e);
                if (sym(p, "}")) break;
                if (!sym(p, ",")) return fail(p);
            }
        }
        return new_expr(E_AGGREGATE, 0, m);
    }
    if (c == u32('\'') || c == u32('"')) return parse_string(p);
    if (is_digit(c)) return parse_number(p);
    if (c == u32('-') && (is_digit(ahead(p, 1)) || ahead(p, 1) == u32('.'))) {
        p->pos++;
        u64 e = parse_atom(p);
        if (e == 0) return 0;
        return new_expr(E_FUNCTION, str_of("multiply:by:"), array2(new_expr(E_CONSTANT, num_int(-1), 0), e));
    }
    if (c == u32('%')) return parse_arg(p);
    if (c == u32('$')) {
        p->pos++;
        i64 n = word_len(p);
        if (n == 0) return fail(p);
        u64 s = fbase.ar(string.quasar_CFStringCreateWithSubstring(0, p->fmt, string.Range{.loc = p->pos, .len = n}));
        p->pos = p->pos + n;
        return new_expr(E_VARIABLE, s, 0);
    }
    if (c == u32('#')) {
        // An escaped reserved word used as a key.
        p->pos++;
        return parse_keypath(p);
    }
    if (is_alpha(c) || c == u32('@')) {
        if (reserved(p)) return fail(p);
        if (kw(p, "SELF")) {
            if (cur(p) == u32('.')) {
                p->pos++;
                return parse_keypath(p);
            }
            return new_expr(E_SELF, 0, 0);
        }
        if (kw(p, "NIL") || kw(p, "NULL")) return new_expr(E_CONSTANT, 0, 0);
        if (kw(p, "TRUE") || kw(p, "YES")) return new_expr(E_CONSTANT, number.true_obj(), 0);
        if (kw(p, "FALSE") || kw(p, "NO")) return new_expr(E_CONSTANT, number.false_obj(), 0);
        return parse_keypath(p);
    }
    return fail(p);
}
u64 parse_term(Parser& p) {
    u64 e = parse_atom(p);
    while (e != 0) {
        skip(p);
        str f = "";
        if (cur(p) == u32('*') && ahead(p, 1) != u32('*')) f = "multiply:by:";
        if (cur(p) == u32('/')) f = "divide:by:";
        if (f.len == 0) break;
        p->pos++;
        u64 r = parse_atom(p);
        if (r == 0) return fail(p);
        e = new_expr(E_FUNCTION, str_of(f), array2(e, r));
    }
    return e;
}
u64 parse_expr(Parser& p) {
    u64 e = parse_term(p);
    while (e != 0) {
        skip(p);
        str f = "";
        if (cur(p) == u32('+')) f = "add:to:";
        if (cur(p) == u32('-')) f = "from:subtract:";
        if (f.len == 0) break;
        p->pos++;
        u64 r = parse_term(p);
        if (r == 0) return fail(p);
        e = new_expr(E_FUNCTION, str_of(f), array2(e, r));
    }
    return e;
}

// The operator and its options; false when none is next.
bool parse_op(Parser& p, u64& op, u64& opts) {
    skip(p);
    *opts = 0;
    if (sym(p, "==") || sym(p, "=<") || sym(p, "=>")) {
        u32 last = string.at(p->fmt, p->pos - 1);
        *op = last == u32('=') ? OP_EQUAL : (last == u32('<') ? OP_LESS_EQUAL : OP_GREATER_EQUAL);
    } else if (sym(p, "!=") || sym(p, "<>")) {
        *op = OP_NOT_EQUAL;
    } else if (sym(p, "<=")) {
        *op = OP_LESS_EQUAL;
    } else if (sym(p, ">=")) {
        *op = OP_GREATER_EQUAL;
    } else if (sym(p, "=")) {
        *op = OP_EQUAL;
    } else if (sym(p, "<")) {
        *op = OP_LESS;
    } else if (sym(p, ">")) {
        *op = OP_GREATER;
    } else if (kw(p, "BEGINSWITH")) {
        *op = OP_BEGINS;
    } else if (kw(p, "ENDSWITH")) {
        *op = OP_ENDS;
    } else if (kw(p, "CONTAINS")) {
        *op = OP_CONTAINS;
    } else if (kw(p, "LIKE")) {
        *op = OP_LIKE;
    } else if (kw(p, "MATCHES")) {
        *op = OP_MATCHES;
    } else if (kw(p, "IN")) {
        *op = OP_IN;
    } else if (kw(p, "BETWEEN")) {
        *op = OP_BETWEEN;
    } else {
        return false;
    }
    if (cur(p) == u32('[')) {
        p->pos++;
        while (cur(p) != u32(']')) {
            u32 c = cur(p);
            if (c == u32('c')) { *opts = *opts | OPT_CASE; } else if (c == u32('d')) { *opts = *opts | OPT_DIACRITIC; } else if (c == u32('n')) { *opts = *opts | OPT_NORMALIZED; } else { return false; }
            p->pos++;
        }
        p->pos++;
    }
    return true;
}

u64 parse_comparison(Parser& p) {
    u64 modifier = MOD_DIRECT;
    bool negate = false;
    if (kw(p, "ANY") || kw(p, "SOME")) {
        modifier = MOD_ANY;
    } else if (kw(p, "ALL")) {
        modifier = MOD_ALL;
    } else if (kw(p, "NONE")) {
        modifier = MOD_ANY;
        negate = true;
    }
    u64 l = parse_expr(p);
    if (l == 0) return fail(p);
    u64 op = 0;
    u64 opts = 0;
    if (!parse_op(p, &mut op, &mut opts)) return fail(p);
    u64 r = parse_expr(p);
    if (r == 0) return fail(p);
    // BETWEEN takes {low, high}, a variable, or an argument that is a
    // collection.
    if (op == OP_BETWEEN) {
        u64 t = rd(r, 8);
        bool ok = (t == E_AGGREGATE && dispatch.send0(rd(r, 24), sel("count")) == 2) || t == E_VARIABLE || (t == E_CONSTANT && is_collection(rd(r, 16)));
        if (!ok) return fail(p);
    }
    u64 c = new_cmp(l, r, op, opts, modifier);
    if (negate) return new_compound(NOT_TYPE, array2(c, 0));
    return c;
}
u64 parse_primary(Parser& p) {
    skip(p);
    if (kw(p, "TRUEPREDICATE")) return new_value(true);
    if (kw(p, "FALSEPREDICATE")) return new_value(false);
    if (cur(p) == u32('(')) {
        // A parenthesized predicate, or an expression starting a
        // comparison: try the first.
        i64 at = p->pos;
        p->pos++;
        u64 inner = parse_or(p);
        if (inner != 0 && !p->failed && sym(p, ")")) return inner;
        p->pos = at;
        p->failed = false;
    }
    return parse_comparison(p);
}
u64 parse_not(Parser& p) {
    skip(p);
    if (kw(p, "NOT") || (cur(p) == u32('!') && ahead(p, 1) != u32('=') && sym(p, "!"))) {
        u64 s = parse_not(p);
        if (s == 0) return fail(p);
        return new_compound(NOT_TYPE, array2(s, 0));
    }
    return parse_primary(p);
}
u64 parse_junction(Parser& p, bool and_level) {
    u64 first = and_level ? parse_not(p) : parse_junction(p, true);
    if (first == 0) return 0;
    u64 m = 0;
    while (true) {
        bool more = and_level ? (kw(p, "AND") || sym(p, "&&")) : (kw(p, "OR") || sym(p, "||"));
        if (!more) break;
        u64 next = and_level ? parse_not(p) : parse_junction(p, true);
        if (next == 0) return fail(p);
        if (m == 0) m = array2(first, 0);
        u64 x = dispatch.send1(m, sel("addObject:"), next);
    }
    if (m == 0) return first;
    return new_compound(and_level ? AND_TYPE : OR_TYPE, m);
}
u64 parse_or(Parser& p) { return parse_junction(p, false); }

// The predicate of format fmt (+0), or a raise.
u64 parse(u64 fmt, u64 args, u64 va) {
    if (!is_string(fmt)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSPredicate predicateWithFormat:]: the format is not a string");
    Parser p = Parser{.fmt = fmt, .pos = 0, .len = string.length(fmt), .args = args, .argi = 0, .va = va, .failed = false};
    u64 r = parse_or(&mut p);
    skip(&mut p);
    if (r == 0 || p.failed || p.pos != p.len) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "Unable to parse the format string \"");
        string.utf8(fmt, &mut b);
        buf.text(&mut b, "\"");
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, s);
    }
    return r;
}

// ---- evaluation -----------------------------------------------------------------------------

void raise_text(str a, u64 obj, str b) {
    buf.Buf t = buf.make();
    buf.text(&mut t, a);
    if (obj != 0) string.utf8(dispatch.send0(obj, sel("description")), &mut t);
    buf.text(&mut t, b);
    u64 s = string.from_bytes(t.p, t.len, string.ENC_UTF8);
    buf.release(&mut t);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, s);
}

bool is_number(u64 v) { return v != 0 && base.type_of(v) == base.TYPE_NUMBER; }
u64 arith(u64 f, u64 a, u64 b) {
    if (!is_number(a) || !is_number(b)) raise_text("Arithmetic needs numbers: ", f, "");
    bool ints = !number.is_float(a) && !number.is_float(b);
    if (string.equal(f, str_of("add:to:"))) return ints ? num_int(number.int_value(a) + number.int_value(b)) : num_double(number.as_double(a) + number.as_double(b));
    if (string.equal(f, str_of("from:subtract:"))) return ints ? num_int(number.int_value(a) - number.int_value(b)) : num_double(number.as_double(a) - number.as_double(b));
    if (string.equal(f, str_of("multiply:by:"))) return ints ? num_int(number.int_value(a) * number.int_value(b)) : num_double(number.as_double(a) * number.as_double(b));
    return num_double(number.as_double(a) / number.as_double(b));
}

// The value of expression e for object o with bindings b (+0).
u64 value(u64 e, u64 o, u64 b) {
    u64 t = rd(e, 8);
    switch (t) {
        case E_CONSTANT: return rd(e, 16);
        case E_SELF: return o;
        case E_KEYPATH: return o == 0 ? 0 : dispatch.send1(o, sel("valueForKeyPath:"), rd(e, 16));
        case E_VARIABLE: {
            u64 v = b == 0 ? 0 : dispatch.send1(b, sel("objectForKey:"), rd(e, 16));
            if (v == 0) {
                buf.Buf m = buf.make();
                buf.text(&mut m, "Can't get value for '");
                string.utf8(rd(e, 16), &mut m);
                buf.text(&mut m, "' in bindings");
                u64 s = string.from_bytes(m.p, m.len, string.ENC_UTF8);
                buf.release(&mut m);
                fbase.raise_cf(fbase.INVALID_ARGUMENT, s);
            }
            return v;
        }
        case E_AGGREGATE: {
            u64 a = rd(e, 24);
            u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
            u64 n = dispatch.send0(a, sel("count"));
            for (u64 i = 0; i < n; i++) {
                u64 v = value(dispatch.send1(a, sel("objectAtIndex:"), i), o, b);
                u64 x = dispatch.send1(m, sel("addObject:"), v == 0 ? number.null_obj() : v);
            }
            return m;
        }
        case E_FUNCTION: {
            u64 a = rd(e, 24);
            u64 x = value(dispatch.send1(a, sel("objectAtIndex:"), 0), o, b);
            u64 y = value(dispatch.send1(a, sel("objectAtIndex:"), 1), o, b);
            return arith(rd(e, 16), x, y);
        }
        default: break;
    }
    return 0;
}

// s folded for options (+0).
u64 folded(u64 s, u64 opts) {
    if ((opts & (OPT_CASE | OPT_DIACRITIC)) == 0) return s;
    u64 f = 0;
    if ((opts & OPT_CASE) != 0) f = f | string.COMPARE_CASE_INSENSITIVE;
    if ((opts & OPT_DIACRITIC) != 0) f = f | string.COMPARE_DIACRITIC_INSENSITIVE;
    u64 m = string.quasar_CFStringCreateMutableCopy(0, 0, s);
    string.quasar_CFStringFold(m, f, 0);
    return fbase.ar(m);
}
bool equal(u64 a, u64 b, u64 opts) {
    if (a == 0 || b == 0) return a == b;
    if (is_string(a) && is_string(b)) return string.equal(folded(a, opts), folded(b, opts));
    return (dispatch.send1(a, sel("isEqual:"), b) & 0xff) != 0;
}
// LIKE: * any run, ? one character, \ escapes; s and pat folded.
bool like(u64 s, i64 si, u64 pat, i64 pi) {
    i64 sn = string.length(s);
    i64 pn = string.length(pat);
    while (pi < pn) {
        u32 c = u32(string.at(pat, pi));
        if (c == u32('*')) {
            while (pi < pn && string.at(pat, pi) == 0x2a) pi++;
            if (pi == pn) return true;
            for (i64 k = si; k <= sn; k++) {
                if (like(s, k, pat, pi)) return true;
            }
            return false;
        }
        if (si >= sn) return false;
        if (c == u32('?')) {
            si++;
            pi++;
        } else {
            if (c == u32('\\') && pi + 1 < pn) {
                pi++;
                c = u32(string.at(pat, pi));
            }
            if (u32(string.at(s, si)) != c) return false;
            si++;
            pi++;
        }
    }
    return si == sn;
}
i64 order(u64 a, u64 b, u64 opts) {
    if (is_string(a) && is_string(b)) {
        a = folded(a, opts);
        b = folded(b, opts);
    }
    return bitcast::<i64>(dispatch.send1(a, sel("compare:"), b));
}
bool contains_element(u64 coll, u64 v, u64 opts) {
    u64 a = elements(coll);
    u64 n = dispatch.send0(a, sel("count"));
    for (u64 i = 0; i < n; i++) {
        if (equal(dispatch.send1(a, sel("objectAtIndex:"), i), v, opts)) return true;
    }
    return false;
}
void need_strings(u64 l, u64 r) {
    if (!is_string(l)) raise_text("Can't do a substring operation with something that isn't a string (lhs = ", l, ")");
    if (!is_string(r)) raise_text("Can't do a substring operation with something that isn't a string (rhs = ", r, ")");
}
bool substring(u64 hay, u64 needle, u64 opts, u64 kind) {
    u64 h = folded(hay, opts);
    u64 n = folded(needle, opts);
    i64 hn = string.length(h);
    i64 nn = string.length(n);
    if (nn > hn) return false;
    if (kind == OP_BEGINS) return string.equal(fbase.ar(string.quasar_CFStringCreateWithSubstring(0, h, string.Range{.loc = 0, .len = nn})), n);
    if (kind == OP_ENDS) return string.equal(fbase.ar(string.quasar_CFStringCreateWithSubstring(0, h, string.Range{.loc = hn - nn, .len = nn})), n);
    if (nn == 0) return true;
    return string.find(h, n, 0, hn, 0).len != 0;
}

// MATCHES: the whole of s matches pattern pat (ICU syntax, F7a); [c]
// matches case-insensitively, [d] folds s's diacritics first.
bool matches(u64 s, u64 pat, u64 opts) {
    str<'static> why = "";
    u64 re = regex.compile(pat, (opts & OPT_CASE) != 0 ? regex.CASE_INSENSITIVE : 0, &mut why);
    if (re == 0) {
        buf.Buf t = buf.make();
        buf.text(&mut t, "Can't do regex matching, reason: ");
        buf.text(&mut t, why);
        buf.text(&mut t, " (pattern ");
        string.utf8(pat, &mut t);
        buf.text(&mut t, ")");
        u64 m = string.from_bytes(t.p, t.len, string.ENC_UTF8);
        buf.release(&mut t);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    u64 subject = folded(s, opts & OPT_DIACRITIC);
    i64 n = string.length(subject);
    u64 u = regex.units_of(subject);
    regex.M m = regex.matcher(re, u, n);
    m.need_end = n;
    bool ok = regex.find(&mut m, 0, true);
    regex.done(&mut m);
    base.mem_free(u);
    regex.release(re);
    return ok;
}

bool compare_values(u64 l, u64 r, u64 op, u64 opts) {
    switch (op) {
        case OP_EQUAL: return equal(l, r, opts);
        case OP_NOT_EQUAL: return !equal(l, r, opts);
        case OP_LESS: return l != 0 && r != 0 && order(l, r, opts) < 0;
        case OP_LESS_EQUAL: return l != 0 && r != 0 && order(l, r, opts) <= 0;
        case OP_GREATER: return l != 0 && r != 0 && order(l, r, opts) > 0;
        case OP_GREATER_EQUAL: return l != 0 && r != 0 && order(l, r, opts) >= 0;
        case OP_BEGINS: {
            if (l == 0 || r == 0) return false;
            need_strings(l, r);
            return substring(l, r, opts, op);
        }
        case OP_ENDS: {
            if (l == 0 || r == 0) return false;
            need_strings(l, r);
            return substring(l, r, opts, op);
        }
        case OP_MATCHES: {
            if (l == 0 || r == 0) return false;
            need_strings(l, r);
            return matches(l, r, opts);
        }
        case OP_LIKE: {
            if (l == 0 || r == 0) return false;
            need_strings(l, r);
            return like(folded(l, opts), 0, folded(r, opts), 0);
        }
        case OP_CONTAINS: {
            if (l == 0 || r == 0) return false;
            if (is_collection(l)) return contains_element(l, r, opts);
            need_strings(l, r);
            return substring(l, r, opts, OP_CONTAINS);
        }
        case OP_IN: {
            if (l == 0 || r == 0) return false;
            if (is_collection(r)) return contains_element(r, l, opts);
            if (is_string(r) && is_string(l)) return substring(r, l, opts, OP_CONTAINS);
            raise_text("Can't use in/contains operator with collection ", r, " (not a collection)");
            return false;
        }
        case OP_BETWEEN: {
            if (l == 0 || !is_collection(r) || dispatch.send0(r, sel("count")) != 2) return false;
            u64 a = elements(r);
            u64 lo = dispatch.send1(a, sel("objectAtIndex:"), 0);
            u64 hi = dispatch.send1(a, sel("objectAtIndex:"), 1);
            return order(l, lo, opts) >= 0 && order(l, hi, opts) <= 0;
        }
        default: break;
    }
    return false;
}

bool eval(u64 p, u64 o, u64 b) {
    if (is_cmp(p)) {
        u64 l = value(rd(p, 24), o, b);
        u64 r = value(rd(p, 32), o, b);
        if (l == number.null_obj()) l = 0;
        if (r == number.null_obj()) r = 0;
        u64 m = rd(p, 56);
        if (m == MOD_DIRECT) return compare_values(l, r, rd(p, 40), rd(p, 48));
        if (l == 0) return m == MOD_ALL;
        if (!is_collection(l)) fbase.raise(fbase.INVALID_ARGUMENT, "The left hand side for an ALL or ANY operator must be either an NSArray or an NSSet.");
        u64 a = elements(l);
        u64 n = dispatch.send0(a, sel("count"));
        for (u64 i = 0; i < n; i++) {
            bool hit = compare_values(dispatch.send1(a, sel("objectAtIndex:"), i), r, rd(p, 40), rd(p, 48));
            if (m == MOD_ANY && hit) return true;
            if (m == MOD_ALL && !hit) return false;
        }
        return m == MOD_ALL;
    }
    if (is_compound(p)) {
        u64 t = rd(p, 24);
        u64 subs = rd(p, 32);
        u64 n = dispatch.send0(subs, sel("count"));
        if (t == NOT_TYPE) return !eval(dispatch.send1(subs, sel("objectAtIndex:"), 0), o, b);
        for (u64 i = 0; i < n; i++) {
            bool v = eval(dispatch.send1(subs, sel("objectAtIndex:"), i), o, b);
            if (t == AND_TYPE && !v) return false;
            if (t == OR_TYPE && v) return true;
        }
        return t == AND_TYPE;
    }
    if (classes.isa(p) == c_pred()) {
        u64 k = rd(p, 8);
        if (k == 1) return true;
        if (k == 2) return false;
        if (k == 3) {
            u64 blk = rd(p, 16);
            return (base.call3(base.load64(blk + 16), blk, o, b) & 0xff) != 0;
        }
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSPredicate evaluateWithObject:]: an NSPredicate made with init has nothing to evaluate");
    }
    return (dispatch.send2(p, sel("evaluateWithObject:substitutionVariables:"), o, b) & 0xff) != 0;
}

// ---- substitution ---------------------------------------------------------------------------

u64 subst_expr(u64 e, u64 b) {
    u64 t = rd(e, 8);
    if (t == E_VARIABLE) {
        u64 v = dispatch.send1(b, sel("objectForKey:"), rd(e, 16));
        if (v == 0) return e;
        return new_expr(E_CONSTANT, v == number.null_obj() ? 0 : v, 0);
    }
    if (t == E_AGGREGATE || t == E_FUNCTION) {
        u64 a = rd(e, 24);
        u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
        u64 n = dispatch.send0(a, sel("count"));
        for (u64 i = 0; i < n; i++) {
            u64 x = dispatch.send1(m, sel("addObject:"), subst_expr(dispatch.send1(a, sel("objectAtIndex:"), i), b));
        }
        return new_expr(t, rd(e, 16), m);
    }
    return e;
}
u64 subst(u64 p, u64 b) {
    if (is_cmp(p)) return new_cmp(subst_expr(rd(p, 24), b), subst_expr(rd(p, 32), b), rd(p, 40), rd(p, 48), rd(p, 56));
    if (is_compound(p)) {
        u64 subs = rd(p, 32);
        u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
        u64 n = dispatch.send0(subs, sel("count"));
        for (u64 i = 0; i < n; i++) {
            u64 x = dispatch.send1(m, sel("addObject:"), subst(dispatch.send1(subs, sel("objectAtIndex:"), i), b));
        }
        return new_compound(rd(p, 24), m);
    }
    return p;
}

// ---- the format, written back ---------------------------------------------------------------

void write_quoted(buf.Buf& t, u64 s) {
    buf.byte(t, '"');
    buf.Buf raw = buf.make();
    string.utf8(s, &mut raw);
    for (usize i = 0; i < raw.len; i++) {
        u8 c = base.load8(raw.p + u64(i));
        if (c == '"' || c == '\\') buf.byte(t, '\\');
        buf.byte(t, c);
    }
    buf.release(&mut raw);
    buf.byte(t, '"');
}
str<'static> function_symbol(u64 f) {
    if (string.equal(f, str_of("add:to:"))) return " + ";
    if (string.equal(f, str_of("from:subtract:"))) return " - ";
    if (string.equal(f, str_of("multiply:by:"))) return " * ";
    return " / ";
}
void write_expr(buf.Buf& t, u64 e) {
    u64 v = rd(e, 16);
    switch (rd(e, 8)) {
        case E_CONSTANT: {
            if (v == 0) {
                buf.text(t, "nil");
            } else if (is_string(v)) {
                write_quoted(t, v);
            } else if (is_collection(v)) {
                u64 a = elements(v);
                buf.byte(t, '{');
                for (u64 i = 0; i < dispatch.send0(a, sel("count")); i++) {
                    if (i > 0) buf.text(t, ", ");
                    u64 x = dispatch.send1(a, sel("objectAtIndex:"), i);
                    if (is_string(x)) { write_quoted(t, x); } else { string.utf8(dispatch.send0(x, sel("description")), t); }
                }
                buf.byte(t, '}');
            } else {
                string.utf8(dispatch.send0(v, sel("description")), t);
            }
            break;
        }
        case E_SELF: {
            buf.text(t, "SELF");
            break;
        }
        case E_VARIABLE: {
            buf.byte(t, '$');
            string.utf8(v, t);
            break;
        }
        case E_KEYPATH: {
            string.utf8(v, t);
            break;
        }
        case E_AGGREGATE: {
            u64 a = rd(e, 24);
            buf.byte(t, '{');
            for (u64 i = 0; i < dispatch.send0(a, sel("count")); i++) {
                if (i > 0) buf.text(t, ", ");
                write_expr(t, dispatch.send1(a, sel("objectAtIndex:"), i));
            }
            buf.byte(t, '}');
            break;
        }
        case E_FUNCTION: {
            u64 a = rd(e, 24);
            write_expr(t, dispatch.send1(a, sel("objectAtIndex:"), 0));
            buf.text(t, function_symbol(v));
            write_expr(t, dispatch.send1(a, sel("objectAtIndex:"), 1));
            break;
        }
        default: break;
    }
}
str<'static> op_text(u64 op) {
    switch (op) {
        case OP_LESS: return "<";
        case OP_LESS_EQUAL: return "<=";
        case OP_GREATER: return ">";
        case OP_GREATER_EQUAL: return ">=";
        case OP_EQUAL: return "==";
        case OP_NOT_EQUAL: return "!=";
        case OP_MATCHES: return "MATCHES";
        case OP_LIKE: return "LIKE";
        case OP_BEGINS: return "BEGINSWITH";
        case OP_ENDS: return "ENDSWITH";
        case OP_IN: return "IN";
        case OP_CONTAINS: return "CONTAINS";
        default: break;
    }
    return "BETWEEN";
}
void write_pred(buf.Buf& t, u64 p, bool nested) {
    if (is_cmp(p)) {
        if (rd(p, 56) == MOD_ANY) buf.text(t, "ANY ");
        if (rd(p, 56) == MOD_ALL) buf.text(t, "ALL ");
        write_expr(t, rd(p, 24));
        buf.byte(t, ' ');
        buf.text(t, op_text(rd(p, 40)));
        u64 o = rd(p, 48);
        if ((o & (OPT_CASE | OPT_DIACRITIC | OPT_NORMALIZED)) != 0) {
            buf.byte(t, '[');
            if ((o & OPT_CASE) != 0) buf.byte(t, 'c');
            if ((o & OPT_DIACRITIC) != 0) buf.byte(t, 'd');
            if ((o & OPT_NORMALIZED) != 0) buf.byte(t, 'n');
            buf.byte(t, ']');
        }
        buf.byte(t, ' ');
        write_expr(t, rd(p, 32));
        return;
    }
    if (is_compound(p)) {
        u64 subs = rd(p, 32);
        u64 n = dispatch.send0(subs, sel("count"));
        if (rd(p, 24) == NOT_TYPE) {
            buf.text(t, "NOT ");
            write_pred(t, dispatch.send1(subs, sel("objectAtIndex:"), 0), true);
            return;
        }
        if (nested) buf.byte(t, '(');
        for (u64 i = 0; i < n; i++) {
            if (i > 0) buf.text(t, rd(p, 24) == AND_TYPE ? " AND " : " OR ");
            write_pred(t, dispatch.send1(subs, sel("objectAtIndex:"), i), true);
        }
        if (nested) buf.byte(t, ')');
        return;
    }
    if (classes.isa(p) == c_pred()) {
        u64 k = rd(p, 8);
        if (k == 1) buf.text(t, "TRUEPREDICATE");
        if (k == 2) buf.text(t, "FALSEPREDICATE");
        if (k == 3) {
            buf.text(t, "BLOCKPREDICATE(0x");
            buf.hex(t, rd(p, 16));
            buf.byte(t, ')');
        }
        return;
    }
    string.utf8(dispatch.send0(p, sel("predicateFormat")), t);
}
u64 text_of(buf.Buf& t) {
    u64 s = string.from_bytes(t->p, t->len, string.ENC_UTF8);
    buf.release(t);
    return fbase.ar(s);
}

// ---- NSPredicate ----------------------------------------------------------------------------

public extern "C" u64 quasar_NSPredicate_predicateWithFormatv(u64 c, u64 cmd, u64 fmt, u64 va) { return parse(fmt, 0, va); }
extern "C" u64 quasar_NSPredicate_predicateWithFormatArguments(u64 c, u64 cmd, u64 fmt, u64 va) { return parse(fmt, 0, va); }
extern "C" u64 quasar_NSPredicate_predicateWithFormatArray(u64 c, u64 cmd, u64 fmt, u64 args) {
    u64 a = args != 0 ? args : dispatch.send0(fbase.cls(fbase.NSARRAY), sel("array"));
    return parse(fmt, a, 0);
}
extern "C" u64 quasar_NSPredicate_predicateWithValue(u64 c, u64 cmd, u8 v) { return new_value(v != 0); }
extern "C" u64 quasar_NSPredicate_predicateWithBlock(u64 c, u64 cmd, u64 blk) {
    if (blk == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSPredicate predicateWithBlock:]: nil block");
    u64 p = nsobject.create(c_pred(), 0);
    wr(p, 8, 3);
    wr(p, 16, blocks.quasar_Block_copy(blk));
    return fbase.ar(p);
}
extern "C" u8 quasar_NSPredicate_evaluateWithObject(u64 p, u64 cmd, u64 o) {
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    bool r = eval(p, o, 0);
    arc.quasar_objc_autoreleasePoolPop(pool);
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSPredicate_evaluateWithObjectVariables(u64 p, u64 cmd, u64 o, u64 b) {
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    bool r = eval(p, o, b);
    arc.quasar_objc_autoreleasePoolPop(pool);
    return r ? 1 : 0;
}
extern "C" u64 quasar_NSPredicate_withSubstitutionVariables(u64 p, u64 cmd, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSPredicate predicateWithSubstitutionVariables:]: nil bindings");
    return subst(p, b);
}
extern "C" u64 quasar_NSPredicate_predicateFormat(u64 p, u64 cmd) {
    buf.Buf t = buf.make();
    write_pred(&mut t, p, false);
    return text_of(&mut t);
}
extern "C" u8 quasar_NSPredicate_isEqual(u64 p, u64 cmd, u64 o) {
    if (o == p) return 1;
    if (o == 0 || !fbase.kind_of(o, c_pred())) return 0;
    u64 a = quasar_NSPredicate_predicateFormat(p, 0);
    u64 b = dispatch.send0(o, sel("predicateFormat"));
    return string.equal(a, b) ? 1 : 0;
}
extern "C" u64 quasar_NSPredicate_hash(u64 p, u64 cmd) { return object.hash(quasar_NSPredicate_predicateFormat(p, 0)); }

// ---- NSComparisonPredicate, NSCompoundPredicate ---------------------------------------------

extern "C" u64 quasar_NSComparisonPredicate_make(u64 c, u64 cmd, u64 l, u64 r, u64 modifier, u64 type, u64 opts) {
    if (l == 0 || r == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSComparisonPredicate predicateWithLeftExpression:rightExpression:modifier:type:options:]: nil expression");
    return new_cmp(l, r, type, opts, modifier);
}
extern "C" u64 quasar_NSComparisonPredicate_left(u64 p, u64 cmd) { return rd(p, 24); }
extern "C" u64 quasar_NSComparisonPredicate_right(u64 p, u64 cmd) { return rd(p, 32); }
extern "C" u64 quasar_NSComparisonPredicate_type(u64 p, u64 cmd) { return rd(p, 40); }
extern "C" u64 quasar_NSComparisonPredicate_options(u64 p, u64 cmd) { return rd(p, 48); }
extern "C" u64 quasar_NSComparisonPredicate_modifier(u64 p, u64 cmd) { return rd(p, 56); }

u64 compound_of(u64 type, u64 subs) {
    if (subs == 0) fbase.raise(fbase.INVALID_ARGUMENT, "NSCompoundPredicate: nil subpredicates");
    if (type == NOT_TYPE && dispatch.send0(subs, sel("count")) != 1) fbase.raise(fbase.INVALID_ARGUMENT, "NSCompoundPredicate: a NOT predicate takes exactly one subpredicate");
    return new_compound(type, subs);
}
extern "C" u64 quasar_NSCompoundPredicate_and(u64 c, u64 cmd, u64 subs) { return compound_of(AND_TYPE, subs); }
extern "C" u64 quasar_NSCompoundPredicate_or(u64 c, u64 cmd, u64 subs) { return compound_of(OR_TYPE, subs); }
extern "C" u64 quasar_NSCompoundPredicate_not(u64 c, u64 cmd, u64 sub) {
    if (sub == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSCompoundPredicate notPredicateWithSubpredicate:]: nil subpredicate");
    return new_compound(NOT_TYPE, array2(sub, 0));
}
extern "C" u64 quasar_NSCompoundPredicate_initWithType(u64 o, u64 cmd, u64 type, u64 subs) {
    fbase.drop(o);
    if (type > OR_TYPE) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSCompoundPredicate initWithType:subpredicates:]: unknown type");
    return retain(compound_of(type, subs));
}
extern "C" u64 quasar_NSCompoundPredicate_type(u64 p, u64 cmd) { return rd(p, 24); }
extern "C" u64 quasar_NSCompoundPredicate_subpredicates(u64 p, u64 cmd) { return rd(p, 32); }

// ---- NSExpression ---------------------------------------------------------------------------

extern "C" u64 quasar_NSExpression_constant(u64 c, u64 cmd, u64 v) { return new_expr(E_CONSTANT, v, 0); }
extern "C" u64 quasar_NSExpression_self(u64 c, u64 cmd) { return new_expr(E_SELF, 0, 0); }
extern "C" u64 quasar_NSExpression_keyPath(u64 c, u64 cmd, u64 k) {
    if (!is_string(k)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSExpression expressionForKeyPath:]: the key path is not a string");
    return new_expr(E_KEYPATH, fbase.ar(string.quasar_CFStringCreateCopy(0, k)), 0);
}
extern "C" u64 quasar_NSExpression_variable(u64 c, u64 cmd, u64 k) {
    if (!is_string(k)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSExpression expressionForVariable:]: the name is not a string");
    return new_expr(E_VARIABLE, fbase.ar(string.quasar_CFStringCreateCopy(0, k)), 0);
}
extern "C" u64 quasar_NSExpression_aggregate(u64 c, u64 cmd, u64 a) {
    if (a == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSExpression expressionForAggregate:]: nil collection");
    return new_expr(E_AGGREGATE, 0, fbase.ar(dispatch.send0(a, sel("copy"))));
}
extern "C" u64 quasar_NSExpression_type(u64 e, u64 cmd) { return rd(e, 8); }
u64 need_type(u64 e, u64 t, str what) {
    if (rd(e, 8) != t) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, " is not defined for this expression type");
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, s);
    }
    return rd(e, 16);
}
extern "C" u64 quasar_NSExpression_constantValue(u64 e, u64 cmd) { return need_type(e, E_CONSTANT, "constantValue"); }
extern "C" u64 quasar_NSExpression_keyPathValue(u64 e, u64 cmd) { return need_type(e, E_KEYPATH, "keyPath"); }
extern "C" u64 quasar_NSExpression_variableValue(u64 e, u64 cmd) { return need_type(e, E_VARIABLE, "variable"); }
extern "C" u64 quasar_NSExpression_collection(u64 e, u64 cmd) {
    u64 x = need_type(e, E_AGGREGATE, "collection");
    return rd(e, 24);
}
extern "C" u64 quasar_NSExpression_valueWithObject(u64 e, u64 cmd, u64 o, u64 ctx) { return value(e, o, ctx); }
extern "C" u64 quasar_NSExpression_description(u64 e, u64 cmd) {
    buf.Buf t = buf.make();
    write_expr(&mut t, e);
    return text_of(&mut t);
}

// ---- filtering ------------------------------------------------------------------------------

void need_predicate(u64 p, str what) {
    if (p == 0) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": nil predicate");
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, s);
    }
}
bool test(u64 p, u64 o) { return (dispatch.send1(p, sel("evaluateWithObject:"), o) & 0xff) != 0; }
// The elements of a (an NSArray) that p accepts, in an NSMutableArray (+0).
u64 kept(u64 a, u64 p) {
    u64 m = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    u64 n = dispatch.send0(a, sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 o = dispatch.send1(a, sel("objectAtIndex:"), i);
        if (test(p, o)) {
            u64 x = dispatch.send1(m, sel("addObject:"), o);
        }
    }
    return m;
}
extern "C" u64 quasar_NSArray_filteredArrayUsingPredicate(u64 a, u64 cmd, u64 p) {
    need_predicate(p, "-[NSArray filteredArrayUsingPredicate:]");
    return dispatch.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), kept(a, p));
}
extern "C" void quasar_NSMutableArray_filterUsingPredicate(u64 a, u64 cmd, u64 p) {
    need_predicate(p, "-[NSMutableArray filterUsingPredicate:]");
    u64 n = dispatch.send0(a, sel("count"));
    u64 i = n;
    while (i > 0) {
        i--;
        if (!test(p, dispatch.send1(a, sel("objectAtIndex:"), i))) {
            u64 x = dispatch.send1(a, sel("removeObjectAtIndex:"), i);
        }
    }
}
extern "C" u64 quasar_NSSet_filteredSetUsingPredicate(u64 s, u64 cmd, u64 p) {
    need_predicate(p, "-[NSSet filteredSetUsingPredicate:]");
    return dispatch.send1(fbase.cls(fbase.NSSET), sel("setWithArray:"), kept(dispatch.send0(s, sel("allObjects")), p));
}
extern "C" void quasar_NSMutableSet_filterUsingPredicate(u64 s, u64 cmd, u64 p) {
    need_predicate(p, "-[NSMutableSet filterUsingPredicate:]");
    u64 a = dispatch.send0(s, sel("allObjects"));
    u64 n = dispatch.send0(a, sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 o = dispatch.send1(a, sel("objectAtIndex:"), i);
        if (!test(p, o)) {
            u64 x = dispatch.send1(s, sel("removeObject:"), o);
        }
    }
}
extern "C" u64 quasar_NSOrderedSet_filteredOrderedSetUsingPredicate(u64 s, u64 cmd, u64 p) {
    need_predicate(p, "-[NSOrderedSet filteredOrderedSetUsingPredicate:]");
    return dispatch.send1(fbase.cls(fbase.NSORDEREDSET), sel("orderedSetWithArray:"), kept(dispatch.send0(s, sel("array")), p));
}

public void install(u64 format_entry) {
    u64 root = nsobject.class_object();
    u64 pr = fbase.define("NSPredicate", root, 0, 24);
    u64 cp = fbase.define("NSComparisonPredicate", pr, 0, 64);
    u64 kp = fbase.define("NSCompoundPredicate", pr, 0, 40);
    u64 ex = fbase.define("NSExpression", root, 0, 32);
    unsafe {
        C_PRED = pr;
        C_CMP = cp;
        C_COMPOUND = kp;
        C_EXPR = ex;
    }
    fbase.set_cls(fbase.NSPREDICATE, pr);
    fbase.set_cls(fbase.NSCOMPARISONPREDICATE, cp);
    fbase.set_cls(fbase.NSCOMPOUNDPREDICATE, kp);
    fbase.set_cls(fbase.NSEXPRESSION, ex);

    fbase.cm(pr, "predicateWithFormat:", "@24@0:8@16", format_entry);
    fbase.cm(pr, "predicateWithFormat:arguments:", "@32@0:8@16[1{__va_list_tag=II^v^v}]24", base.fn_addr(quasar_NSPredicate_predicateWithFormatArguments));
    fbase.cm(pr, "predicateWithFormat:argumentArray:", "@32@0:8@16@24", base.fn_addr(quasar_NSPredicate_predicateWithFormatArray));
    fbase.cm(pr, "predicateWithValue:", "@20@0:8c16", base.fn_addr(quasar_NSPredicate_predicateWithValue));
    fbase.cm(pr, "predicateWithBlock:", "@24@0:8@?16", base.fn_addr(quasar_NSPredicate_predicateWithBlock));
    fbase.im(pr, "evaluateWithObject:", "c24@0:8@16", base.fn_addr(quasar_NSPredicate_evaluateWithObject));
    fbase.im(pr, "evaluateWithObject:substitutionVariables:", "c32@0:8@16@24", base.fn_addr(quasar_NSPredicate_evaluateWithObjectVariables));
    fbase.im(pr, "predicateWithSubstitutionVariables:", "@24@0:8@16", base.fn_addr(quasar_NSPredicate_withSubstitutionVariables));
    fbase.im(pr, "predicateFormat", "@16@0:8", base.fn_addr(quasar_NSPredicate_predicateFormat));
    fbase.im(pr, "description", "@16@0:8", base.fn_addr(quasar_NSPredicate_predicateFormat));
    fbase.im(pr, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSPredicate_isEqual));
    fbase.im(pr, "hash", "Q16@0:8", base.fn_addr(quasar_NSPredicate_hash));
    fbase.im(pr, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSPredicate_copyWithZone));
    fbase.im(pr, "dealloc", "v16@0:8", base.fn_addr(quasar_NSPredicate_dealloc));

    fbase.cm(cp, "predicateWithLeftExpression:rightExpression:modifier:type:options:", "@56@0:8@16@24Q32Q40Q48", base.fn_addr(quasar_NSComparisonPredicate_make));
    fbase.im(cp, "leftExpression", "@16@0:8", base.fn_addr(quasar_NSComparisonPredicate_left));
    fbase.im(cp, "rightExpression", "@16@0:8", base.fn_addr(quasar_NSComparisonPredicate_right));
    fbase.im(cp, "predicateOperatorType", "Q16@0:8", base.fn_addr(quasar_NSComparisonPredicate_type));
    fbase.im(cp, "options", "Q16@0:8", base.fn_addr(quasar_NSComparisonPredicate_options));
    fbase.im(cp, "comparisonPredicateModifier", "Q16@0:8", base.fn_addr(quasar_NSComparisonPredicate_modifier));
    fbase.im(cp, "dealloc", "v16@0:8", base.fn_addr(quasar_NSComparisonPredicate_dealloc));

    fbase.cm(kp, "andPredicateWithSubpredicates:", "@24@0:8@16", base.fn_addr(quasar_NSCompoundPredicate_and));
    fbase.cm(kp, "orPredicateWithSubpredicates:", "@24@0:8@16", base.fn_addr(quasar_NSCompoundPredicate_or));
    fbase.cm(kp, "notPredicateWithSubpredicate:", "@24@0:8@16", base.fn_addr(quasar_NSCompoundPredicate_not));
    fbase.im(kp, "initWithType:subpredicates:", "@32@0:8Q16@24", base.fn_addr(quasar_NSCompoundPredicate_initWithType));
    fbase.im(kp, "compoundPredicateType", "Q16@0:8", base.fn_addr(quasar_NSCompoundPredicate_type));
    fbase.im(kp, "subpredicates", "@16@0:8", base.fn_addr(quasar_NSCompoundPredicate_subpredicates));
    fbase.im(kp, "dealloc", "v16@0:8", base.fn_addr(quasar_NSCompoundPredicate_dealloc));

    fbase.cm(ex, "expressionForConstantValue:", "@24@0:8@16", base.fn_addr(quasar_NSExpression_constant));
    fbase.cm(ex, "expressionForEvaluatedObject", "@16@0:8", base.fn_addr(quasar_NSExpression_self));
    fbase.cm(ex, "expressionForKeyPath:", "@24@0:8@16", base.fn_addr(quasar_NSExpression_keyPath));
    fbase.cm(ex, "expressionForVariable:", "@24@0:8@16", base.fn_addr(quasar_NSExpression_variable));
    fbase.cm(ex, "expressionForAggregate:", "@24@0:8@16", base.fn_addr(quasar_NSExpression_aggregate));
    fbase.im(ex, "expressionType", "Q16@0:8", base.fn_addr(quasar_NSExpression_type));
    fbase.im(ex, "constantValue", "@16@0:8", base.fn_addr(quasar_NSExpression_constantValue));
    fbase.im(ex, "keyPath", "@16@0:8", base.fn_addr(quasar_NSExpression_keyPathValue));
    fbase.im(ex, "variable", "@16@0:8", base.fn_addr(quasar_NSExpression_variableValue));
    fbase.im(ex, "collection", "@16@0:8", base.fn_addr(quasar_NSExpression_collection));
    fbase.im(ex, "expressionValueWithObject:context:", "@32@0:8@16@24", base.fn_addr(quasar_NSExpression_valueWithObject));
    fbase.im(ex, "description", "@16@0:8", base.fn_addr(quasar_NSExpression_description));
    fbase.im(ex, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSPredicate_copyWithZone));
    fbase.im(ex, "dealloc", "v16@0:8", base.fn_addr(quasar_NSExpression_dealloc));

    fbase.im(fbase.cls(fbase.NSARRAY), "filteredArrayUsingPredicate:", "@24@0:8@16", base.fn_addr(quasar_NSArray_filteredArrayUsingPredicate));
    fbase.im(fbase.cls(fbase.NSMUTABLEARRAY), "filterUsingPredicate:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_filterUsingPredicate));
    fbase.im(fbase.cls(fbase.NSSET), "filteredSetUsingPredicate:", "@24@0:8@16", base.fn_addr(quasar_NSSet_filteredSetUsingPredicate));
    fbase.im(fbase.cls(fbase.NSMUTABLESET), "filterUsingPredicate:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_filterUsingPredicate));
    fbase.im(fbase.cls(fbase.NSORDEREDSET), "filteredOrderedSetUsingPredicate:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_filteredOrderedSetUsingPredicate));
}
