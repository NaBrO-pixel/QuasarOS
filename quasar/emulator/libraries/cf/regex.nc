// emulator.libraries.cf.regex: the regular expression engine behind
// NSRegularExpression (docs/FOUNDATION.md F7a), written from ICU's
// documented regular expression syntax (the "Regular Expressions" page
// of the ICU user guide) and Apple's NSRegularExpression documentation.
//
// Syntax: literals and \Q...\E; escapes \t \n \r \f \a \e \0ooo \xhh
// \x{h...} \uhhhh \Uhhhhhhhh \cX and escaped punctuation; . (no line
// terminator unless dot-all); classes [...] with ranges, negation,
// escapes, nested \p{...} and POSIX [:name:] items; \d \D \w \W \s \S \h
// \H \v \V; \p{...}/\P{...} with General_Category names (short or long,
// loose matching, an optional gc= or General_Category= prefix) and Any,
// ASCII, Alphabetic, White_Space; anchors ^ $ \A \z \Z \b \B; groups
// (...), (?:...), (?<name>...), flag groups (?imsx-imsx) and
// (?imsx-imsx:...), (?#comment), look-ahead (?=...) (?!...), atomic
// (?>...); quantifiers * + ? {n} {n,} {n,m}, each greedy, lazy (?) or
// possessive (+); alternation; back-references \n and \k<name>. Not
// supported (the pattern is refused): look-behind, set operations inside
// classes (&& and --), \N{name}, \X, \G. A { that does not start a valid
// interval is a literal.
//
// Text and positions are UTF-16 units, as in ICU and NSString; a
// surrogate pair is one character for ., classes and case folding.
// Case-insensitive matching compares simple case folds.
//
// Matching is backtracking over a compiled program, leftmost first. A
// search that runs too many steps restarts with a memo of (instruction,
// position) pairs known to fail, which bounds it by the program's size
// times the text's (no exponential blow-up on (a*)*b). Patterns with
// back-references cannot use the memo (a failure there depends on what
// was captured); they, and the inside of look-aheads and atomic groups,
// have a step budget, after which the search stops and reports an
// internal error, as ICU's time limit does.
@mode(controlled) module emulator.libraries.cf.regex;
import emulator.libraries.cf.base;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.unicode;

// NSRegularExpressionOptions.
public constexpr u64 CASE_INSENSITIVE = 1;
public constexpr u64 COMMENTS = 2;
public constexpr u64 LITERAL = 4;
public constexpr u64 DOT_ALL = 8;
public constexpr u64 MULTILINE = 16;
public constexpr u64 UNIX_LINES = 32;
public constexpr u64 UNICODE_WORDS = 64;

// ---- growable arrays of i64 -----------------------------------------------------------------

public struct Arr {
    public u64 p;
    public u64 len;
    public u64 cap;
}
public Arr arr() { return Arr{.p = 0, .len = 0, .cap = 0}; }
public void push(Arr& a, i64 v) {
    if (a->len == a->cap) {
        u64 nc = a->cap == 0 ? 64 : a->cap * 2;
        a->p = a->p == 0 ? base.mem_alloc(usize(nc * 8)) : base.mem_grow(a->p, usize(nc * 8));
        a->cap = nc;
    }
    base.store64(a->p + a->len * 8, bitcast::<u64>(v));
    a->len++;
}
public i64 get(Arr& a, u64 i) { return bitcast::<i64>(base.load64(a->p + i * 8)); }
public void set(Arr& a, u64 i, i64 v) { base.store64(a->p + i * 8, bitcast::<u64>(v)); }
public void drop_arr(Arr& a) {
    if (a->p != 0) base.mem_free(a->p);
    a->p = 0;
    a->len = 0;
    a->cap = 0;
}
i64 ld(u64 p, u64 i) { return bitcast::<i64>(base.load64(p + i * 8)); }

// A malloc'd copy of string s's UTF-16 units (at least 2 bytes).
public u64 units_of(u64 s) {
    i64 n = string.length(s);
    u64 p = base.mem_alloc(usize(n * 2 + 2));
    for (i64 i = 0; i < n; i++) base.store16(p + u64(i) * 2, string.at(s, i));
    return p;
}

// ---- syntax tree ----------------------------------------------------------------------------
//
// Nodes are six i64s: kind, a, b, c, first child, next sibling.

constexpr i64 N_EMPTY = 0;
constexpr i64 N_CHAR = 1;      // a code point, b case-insensitive
constexpr i64 N_ANY = 2;       // b dot-all, c unix lines
constexpr i64 N_CLASS = 3;     // a first item, b items, c negated | ci << 1
constexpr i64 N_CAT = 4;       // a last child
constexpr i64 N_ALT = 5;       // a last child
constexpr i64 N_GROUP = 6;     // a capture number or -1
constexpr i64 N_REPEAT = 7;    // a min, b max (-1 none), c 0 greedy 1 lazy 2 possessive
constexpr i64 N_BOL = 8;       // b multiline, c unix lines
constexpr i64 N_EOL = 9;       // b multiline, c unix lines
constexpr i64 N_BEGIN = 10;
constexpr i64 N_END = 11;
constexpr i64 N_END_NL = 12;   // c unix lines
constexpr i64 N_WORDB = 13;    // a negated
constexpr i64 N_BACKREF = 14;  // a group, b case-insensitive
constexpr i64 N_LOOK = 15;     // a negated
constexpr i64 N_ATOMIC = 16;

// Program instructions are four i64s: op, a, b, c.
constexpr i64 I_CHAR = 1;
constexpr i64 I_ANY = 2;
constexpr i64 I_CLASS = 3;
constexpr i64 I_SPLIT = 4;
constexpr i64 I_JMP = 5;
constexpr i64 I_SAVE = 6;
constexpr i64 I_MATCH = 7;
constexpr i64 I_BOL = 8;
constexpr i64 I_EOL = 9;
constexpr i64 I_BEGIN = 10;
constexpr i64 I_END = 11;
constexpr i64 I_END_NL = 12;
constexpr i64 I_WORDB = 13;
constexpr i64 I_BACKREF = 14;
constexpr i64 I_LOOK = 15;
constexpr i64 I_SUCCEED = 16;
constexpr i64 I_ATOMIC = 17;
constexpr i64 I_MARK = 18;
constexpr i64 I_CHKPROG = 19;

// Class items are three i64s: kind, x, y.
constexpr i64 K_RANGE = 0;     // x..y
constexpr i64 K_CATS = 1;      // x a category mask, y negated
constexpr i64 K_SPECIAL = 2;   // x one of S_*, y negated
constexpr i64 S_WORD = 1;
constexpr i64 S_SPACE = 2;
constexpr i64 S_HSPACE = 3;
constexpr i64 S_VSPACE = 4;
constexpr i64 S_XDIGIT = 5;
constexpr i64 S_ALPHA = 6;
constexpr i64 S_ANY = 7;
constexpr i64 S_ASCII = 8;
constexpr i64 S_DIGIT = 9;

constexpr u64 MAX_PROGRAM = 400000;

struct P {
    u64 pat;
    i64 len;
    i64 pos;
    u64 flags;
    Arr nodes;
    Arr items;
    i64 groups;
    i64 total;
    u64 names;
    bool failed;
    str<'static> why;
    bool backrefs;
}

i64 nk(P& p, i64 n, u64 f) { return get(&mut p->nodes, u64(n) * 6 + f); }
void ns(P& p, i64 n, u64 f, i64 v) { set(&mut p->nodes, u64(n) * 6 + f, v); }
i64 node(P& p, i64 kind, i64 a, i64 b, i64 c) {
    i64 id = i64(p->nodes.len / 6);
    push(&mut p->nodes, kind);
    push(&mut p->nodes, a);
    push(&mut p->nodes, b);
    push(&mut p->nodes, c);
    push(&mut p->nodes, -1);
    push(&mut p->nodes, -1);
    return id;
}
// Appends child to list node n (CAT or ALT; a is its last child).
void add_child(P& p, i64 n, i64 ch) {
    i64 last = nk(p, n, 1);
    if (last < 0) { ns(p, n, 4, ch); } else { ns(p, last, 5, ch); }
    ns(p, n, 1, ch);
}
i64 fail(P& p, str<'static> why) {
    if (!p->failed) {
        p->failed = true;
        p->why = why;
    }
    return -1;
}

u32 unit(P& p, i64 i) { return i < p->len ? u32(base.load16(p->pat + u64(i) * 2)) : 0; }
// The unit k after the position.
u32 peek(P& p, i64 k) {
    i64 i = p->pos + k;
    return i < p->len ? u32(base.load16(p->pat + u64(i) * 2)) : 0;
}
u32 cur(P& p) { return peek(p, 0); }
bool at_end(P& p) { return p->pos >= p->len; }
// The code point at the position, advancing past it.
u32 take(P& p) {
    u32 c = cur(p);
    p->pos++;
    if (c >= 0xd800 && c < 0xdc00 && !at_end(p)) {
        u32 lo = cur(p);
        if (lo >= 0xdc00 && lo < 0xe000) {
            p->pos++;
            return 0x10000 + ((c - 0xd800) << 10) + (lo - 0xdc00);
        }
    }
    return c;
}
bool ci(P& p) { return (p->flags & CASE_INSENSITIVE) != 0; }
// Skips spaces and # comments under the comments flag.
void skip_x(P& p) {
    if ((p->flags & COMMENTS) == 0) return;
    while (!at_end(p)) {
        u32 c = cur(p);
        if (c == 0x20 || c == 9 || c == 10 || c == 13 || c == 12 || c == 11) {
            p->pos++;
        } else if (c == 0x23) {
            while (!at_end(p) && cur(p) != 10) p->pos++;
        } else {
            return;
        }
    }
}
i64 hexval(u32 c) {
    if (c >= 0x30 && c <= 0x39) return i64(c - 0x30);
    if (c >= 0x61 && c <= 0x66) return i64(c - 0x61 + 10);
    if (c >= 0x41 && c <= 0x46) return i64(c - 0x41 + 10);
    return -1;
}
// n hex digits (exactly), or -1.
i64 hex_digits(P& p, i64 n) {
    i64 v = 0;
    for (i64 i = 0; i < n; i++) {
        i64 d = hexval(cur(p));
        if (d < 0) return -1;
        v = v * 16 + d;
        p->pos++;
    }
    return v;
}
bool is_digit(u32 c) { return c >= 0x30 && c <= 0x39; }
bool is_alpha(u32 c) { return (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a); }

// ---- properties -----------------------------------------------------------------------------

// The category mask or special of property name [s, e) of the pattern
// (loose: case, spaces, '_' and '-' ignored); kind 1 mask, 2 special, 0
// unknown.
i64 loose_eq(P& p, i64 s, i64 e, str want) {
    usize k = 0;
    for (i64 i = s; i < e; i++) {
        u32 c = unit(p, i);
        if (c == 0x20 || c == 0x5f || c == 0x2d) continue;
        if (c >= 0x41 && c <= 0x5a) c = c + 32;
        if (k >= want.len) return 0;
        u32 w = u32(want[k]);
        if (w >= 0x41 && w <= 0x5a) w = w + 32;
        if (c != w) return 0;
        k++;
    }
    return k == want.len ? 1 : 0;
}
u64 bit(u8 c) { return u64(1) << u64(c); }
u64 range_mask(u8 lo, u8 hi) {
    u64 m = 0;
    for (u8 c = lo; c <= hi; c++) m = m | bit(c);
    return m;
}
// A property: kind (1 categories, 2 special) and value; kind 0 unknown.
void property(P& p, i64 s, i64 e, i64& kind, i64& value) {
    // An optional gc= or general_category= prefix.
    for (i64 i = s; i < e; i++) {
        if (unit(p, i) == 0x3d) {
            if (loose_eq(p, s, i, "gc") == 1 || loose_eq(p, s, i, "generalcategory") == 1) {
                s = i + 1;
            } else {
                *kind = 0;
                return;
            }
            break;
        }
    }
    *kind = 1;
    str[30] short_names = {"lu", "ll", "lt", "lm", "lo", "mn", "mc", "me", "nd", "nl", "no", "pc", "pd", "ps", "pe", "pi", "pf", "po", "sm", "sc", "sk", "so", "zs", "zl", "zp", "cc", "cf", "cs", "co", "cn"};
    str[30] long_names = {"uppercaseletter", "lowercaseletter", "titlecaseletter", "modifierletter", "otherletter", "nonspacingmark", "spacingmark", "enclosingmark", "decimalnumber", "letternumber", "othernumber", "connectorpunctuation", "dashpunctuation", "openpunctuation", "closepunctuation", "initialpunctuation", "finalpunctuation", "otherpunctuation", "mathsymbol", "currencysymbol", "modifiersymbol", "othersymbol", "spaceseparator", "lineseparator", "paragraphseparator", "control", "format", "surrogate", "privateuse", "unassigned"};
    for (usize i = 0; i < 30; i++) {
        if (loose_eq(p, s, e, short_names[i]) == 1 || loose_eq(p, s, e, long_names[i]) == 1) {
            *value = bitcast::<i64>(bit(u8(i)));
            return;
        }
    }
    if (loose_eq(p, s, e, "l") == 1 || loose_eq(p, s, e, "letter") == 1) { *value = bitcast::<i64>(range_mask(unicode.LU, unicode.LO)); return; }
    if (loose_eq(p, s, e, "lc") == 1 || loose_eq(p, s, e, "casedletter") == 1) { *value = bitcast::<i64>(range_mask(unicode.LU, unicode.LT)); return; }
    if (loose_eq(p, s, e, "m") == 1 || loose_eq(p, s, e, "mark") == 1) { *value = bitcast::<i64>(range_mask(unicode.MN, unicode.ME)); return; }
    if (loose_eq(p, s, e, "n") == 1 || loose_eq(p, s, e, "number") == 1) { *value = bitcast::<i64>(range_mask(unicode.ND, unicode.NO)); return; }
    if (loose_eq(p, s, e, "p") == 1 || loose_eq(p, s, e, "punctuation") == 1) { *value = bitcast::<i64>(range_mask(unicode.PC, unicode.PO)); return; }
    if (loose_eq(p, s, e, "s") == 1 || loose_eq(p, s, e, "symbol") == 1) { *value = bitcast::<i64>(range_mask(unicode.SM, unicode.SO)); return; }
    if (loose_eq(p, s, e, "z") == 1 || loose_eq(p, s, e, "separator") == 1) { *value = bitcast::<i64>(range_mask(unicode.ZS, unicode.ZP)); return; }
    if (loose_eq(p, s, e, "c") == 1 || loose_eq(p, s, e, "other") == 1) { *value = bitcast::<i64>(range_mask(unicode.CC, unicode.CN)); return; }
    *kind = 2;
    if (loose_eq(p, s, e, "any") == 1) { *value = S_ANY; return; }
    if (loose_eq(p, s, e, "ascii") == 1) { *value = S_ASCII; return; }
    if (loose_eq(p, s, e, "alphabetic") == 1 || loose_eq(p, s, e, "alpha") == 1) { *value = S_ALPHA; return; }
    if (loose_eq(p, s, e, "whitespace") == 1 || loose_eq(p, s, e, "space") == 1) { *value = S_SPACE; return; }
    *kind = 0;
}

void item(P& p, i64 kind, i64 x, i64 y) {
    push(&mut p->items, kind);
    push(&mut p->items, x);
    push(&mut p->items, y);
}
// \p{..} or \P{..} after the p: adds one item; false on a bad name.
bool parse_property(P& p, bool neg) {
    if (cur(p) != 0x7b) {
        // A one-letter name: \pL.
        i64 s = p->pos;
        if (!is_alpha(cur(p))) return false;
        p->pos++;
        i64 k = 0;
        i64 v = 0;
        i64 e0 = p->pos;
        property(p, s, e0, &mut k, &mut v);
        if (k == 0) return false;
        item(p, k == 1 ? K_CATS : K_SPECIAL, v, neg ? 1 : 0);
        return true;
    }
    p->pos++;
    if (cur(p) == 0x5e) {
        neg = !neg;
        p->pos++;
    }
    i64 s = p->pos;
    while (!at_end(p) && cur(p) != 0x7d) p->pos++;
    if (at_end(p)) return false;
    i64 e = p->pos;
    p->pos++;
    i64 k = 0;
    i64 v = 0;
    property(p, s, e, &mut k, &mut v);
    if (k == 0) return false;
    item(p, k == 1 ? K_CATS : K_SPECIAL, v, neg ? 1 : 0);
    return true;
}

// An escape that names a character (after the backslash); -1 when it is
// not one, -2 on an error.
i64 char_escape(P& p) {
    u32 c = cur(p);
    if (c == 0x74) { p->pos++; return 9; }
    if (c == 0x6e) { p->pos++; return 10; }
    if (c == 0x72) { p->pos++; return 13; }
    if (c == 0x66) { p->pos++; return 12; }
    if (c == 0x61) { p->pos++; return 7; }
    if (c == 0x65) { p->pos++; return 27; }
    if (c == 0x30) {
        p->pos++;
        i64 v = 0;
        for (i64 i = 0; i < 3 && cur(p) >= 0x30 && cur(p) <= 0x37; i++) {
            v = v * 8 + i64(cur(p) - 0x30);
            p->pos++;
        }
        return v;
    }
    if (c == 0x78) {
        p->pos++;
        if (cur(p) == 0x7b) {
            p->pos++;
            i64 v = 0;
            i64 n = 0;
            while (hexval(cur(p)) >= 0) {
                v = v * 16 + hexval(cur(p));
                if (v > 0x10ffff) return -2;
                p->pos++;
                n++;
            }
            if (n == 0 || cur(p) != 0x7d) return -2;
            p->pos++;
            return v;
        }
        i64 v = hex_digits(p, 2);
        return v < 0 ? -2 : v;
    }
    if (c == 0x75) {
        p->pos++;
        i64 v = hex_digits(p, 4);
        return v < 0 ? -2 : v;
    }
    if (c == 0x55) {
        p->pos++;
        i64 v = hex_digits(p, 8);
        return v < 0 || v > 0x10ffff ? -2 : v;
    }
    if (c == 0x63) {
        p->pos++;
        if (at_end(p)) return -2;
        i64 v = i64(take(p) & 0x1f);
        return v;
    }
    if (!is_alpha(c) && !is_digit(c) && !at_end(p)) return i64(take(p));
    return -1;
}
// A class escape (\d \w \s \h \v and their negations, \p, \P): adds an
// item and returns true, or false when the escape is not one.
bool class_escape(P& p) {
    u32 c = cur(p);
    i64 sp = 0;
    bool neg = c >= 0x41 && c <= 0x5a;
    u32 l = neg ? c + 32 : c;
    if (l == 0x64) sp = S_DIGIT;
    if (l == 0x77) sp = S_WORD;
    if (l == 0x73) sp = S_SPACE;
    if (l == 0x68) sp = S_HSPACE;
    if (l == 0x76) sp = S_VSPACE;
    if (sp != 0) {
        p->pos++;
        item(p, K_SPECIAL, sp, neg ? 1 : 0);
        return true;
    }
    if (l == 0x70) {
        p->pos++;
        if (!parse_property(p, neg)) {
            i64 x = fail(p, "an unknown or malformed property name");
        }
        return true;
    }
    return false;
}

// A bracketed class after its '['; the node.
i64 parse_class(P& p) {
    i64 first = i64(p->items.len / 3);
    bool neg = false;
    if (cur(p) == 0x5e) {
        neg = true;
        p->pos++;
    }
    bool started = false;
    while (true) {
        if (at_end(p)) return fail(p, "a class is not closed");
        u32 c = cur(p);
        if (c == 0x5d && started) {
            p->pos++;
            break;
        }
        started = true;
        if (c == 0x5b && peek(p, 1) == 0x3a) {
            // [:name:]
            i64 s = p->pos + 2;
            i64 e = s;
            bool pneg = false;
            if (unit(p, e) == 0x5e) {
                pneg = true;
                s++;
                e++;
            }
            while (e < p->len && unit(p, e) != 0x3a) e++;
            if (unit(p, e) != 0x3a || unit(p, e + 1) != 0x5d) return fail(p, "a malformed [:name:] class");
            i64 k = 0;
            i64 v = 0;
            if (loose_eq(p, s, e, "digit") == 1) { k = 2; v = S_DIGIT; }
            else if (loose_eq(p, s, e, "upper") == 1) { k = 1; v = bitcast::<i64>(bit(unicode.LU)); }
            else if (loose_eq(p, s, e, "lower") == 1) { k = 1; v = bitcast::<i64>(bit(unicode.LL)); }
            else if (loose_eq(p, s, e, "punct") == 1) { k = 1; v = bitcast::<i64>(range_mask(unicode.PC, unicode.PO)); }
            else if (loose_eq(p, s, e, "cntrl") == 1) { k = 1; v = bitcast::<i64>(bit(unicode.CC)); }
            else if (loose_eq(p, s, e, "xdigit") == 1) { k = 2; v = S_XDIGIT; }
            else if (loose_eq(p, s, e, "word") == 1) { k = 2; v = S_WORD; }
            else if (loose_eq(p, s, e, "blank") == 1) { k = 2; v = S_HSPACE; }
            else if (loose_eq(p, s, e, "alnum") == 1) {
                item(p, K_SPECIAL, S_ALPHA, pneg ? 1 : 0);
                k = 2;
                v = S_DIGIT;
                if (pneg) return fail(p, "[:^alnum:] is not supported");
            } else {
                property(p, s, e, &mut k, &mut v);
            }
            if (k == 0) return fail(p, "an unknown [:name:] class");
            item(p, k == 1 ? K_CATS : K_SPECIAL, v, pneg ? 1 : 0);
            p->pos = e + 2;
            continue;
        }
        if (c == 0x5b) return fail(p, "nested classes and set operations are not supported");
        if ((c == 0x26 && peek(p, 1) == 0x26) || (c == 0x2d && peek(p, 1) == 0x2d)) return fail(p, "set operations in classes are not supported");
        i64 lo = -1;
        if (c == 0x5c) {
            p->pos++;
            if (at_end(p)) return fail(p, "a pattern ends with a backslash");
            if (class_escape(p)) {
                if (p->failed) return -1;
                continue;
            }
            if (cur(p) == 0x62) {
                p->pos++;
                lo = 8;
            } else {
                lo = char_escape(p);
                if (lo < 0) return fail(p, "an unknown escape in a class");
            }
        } else {
            lo = i64(take(p));
        }
        i64 hi = lo;
        if (cur(p) == 0x2d && peek(p, 1) != 0x5d && p->pos + 1 < p->len) {
            p->pos++;
            u32 d = cur(p);
            if (d == 0x5c) {
                p->pos++;
                hi = char_escape(p);
                if (hi < 0) return fail(p, "a range ends with a class or a bad escape");
            } else {
                hi = i64(take(p));
            }
            if (hi < lo) return fail(p, "a range is out of order");
        }
        item(p, K_RANGE, lo, hi);
    }
    i64 n = i64(p->items.len / 3) - first;
    i64 fl = (neg ? 1 : 0) | (ci(p) ? 2 : 0);
    return node(p, N_CLASS, first, n, fl);
}

// A group name after (?< or \k<; the name string (+1), or 0.
u64 group_name(P& p) {
    i64 s = p->pos;
    while (is_alpha(cur(p)) || (p->pos > s && is_digit(cur(p)))) p->pos++;
    if (p->pos == s || cur(p) != 0x3e) return 0;
    u64 r = string.from_units(p->pat + u64(s) * 2, p->pos - s);
    p->pos++;
    return r;
}

// Flag letters up to ')' or ':'; false on a bad letter.
bool parse_flags(P& p) {
    bool on = true;
    while (!at_end(p) && cur(p) != 0x29 && cur(p) != 0x3a) {
        u32 c = cur(p);
        u64 f = 0;
        if (c == 0x2d) {
            on = false;
        } else if (c == 0x69) {
            f = CASE_INSENSITIVE;
        } else if (c == 0x73) {
            f = DOT_ALL;
        } else if (c == 0x6d) {
            f = MULTILINE;
        } else if (c == 0x78) {
            f = COMMENTS;
        } else if (c == 0x77) {
            f = UNICODE_WORDS;
        } else {
            return false;
        }
        if (on) { p->flags = p->flags | f; } else { p->flags = p->flags & ~f; }
        p->pos++;
    }
    return !at_end(p);
}

// After '(': a group node, or -2 for a flag setting that is not a node.
i64 parse_group(P& p) {
    u64 saved = p->flags;
    i64 cap = -1;
    i64 kind = N_GROUP;
    i64 neg = 0;
    if (cur(p) == 0x3f) {
        p->pos++;
        u32 c = cur(p);
        if (c == 0x3a) {
            p->pos++;
        } else if (c == 0x3d || c == 0x21) {
            p->pos++;
            kind = N_LOOK;
            neg = c == 0x21 ? 1 : 0;
        } else if (c == 0x3e) {
            p->pos++;
            kind = N_ATOMIC;
        } else if (c == 0x23) {
            while (!at_end(p) && cur(p) != 0x29) p->pos++;
            if (at_end(p)) return fail(p, "a comment is not closed");
            p->pos++;
            return -2;
        } else if (c == 0x3c) {
            p->pos++;
            if (cur(p) == 0x3d || cur(p) == 0x21) return fail(p, "look-behind is not supported yet");
            u64 name = group_name(p);
            if (name == 0) return fail(p, "a malformed group name");
            p->groups++;
            cap = p->groups;
            if (dictionary.quasar_CFDictionaryGetValue(p->names, name) != 0) {
                object.release(name);
                return fail(p, "a group name is used twice");
            }
            dictionary.quasar_CFDictionarySetValue(p->names, name, u64(cap));
            object.release(name);
        } else {
            if (!parse_flags(p)) return fail(p, "an unknown flag");
            if (cur(p) == 0x29) {
                // (?i): the flags hold to the end of the enclosing group.
                p->pos++;
                return -2;
            }
            p->pos++;
        }
    } else {
        p->groups++;
        cap = p->groups;
    }
    i64 body = parse_alt(p);
    if (p->failed) return -1;
    if (cur(p) != 0x29) return fail(p, "a group is not closed");
    p->pos++;
    p->flags = saved;
    i64 g = node(p, kind, kind == N_GROUP ? cap : neg, 0, 0);
    ns(p, g, 4, body);
    return g;
}

i64 parse_escape(P& p) {
    if (at_end(p)) return fail(p, "a pattern ends with a backslash");
    u32 c = cur(p);
    i64 m = (p->flags & MULTILINE) != 0 ? 1 : 0;
    i64 ux = (p->flags & UNIX_LINES) != 0 ? 1 : 0;
    if (c == 0x41) { p->pos++; return node(p, N_BEGIN, 0, 0, 0); }
    if (c == 0x7a) { p->pos++; return node(p, N_END, 0, 0, 0); }
    if (c == 0x5a) { p->pos++; return node(p, N_END_NL, 0, 0, ux); }
    if (c == 0x62) { p->pos++; return node(p, N_WORDB, 0, 0, 0); }
    if (c == 0x42) { p->pos++; return node(p, N_WORDB, 1, 0, 0); }
    if (c == 0x47 || c == 0x58 || c == 0x4e) return fail(p, "\\G, \\X and \\N{...} are not supported");
    if (c == 0x6b) {
        p->pos++;
        if (cur(p) != 0x3c) return fail(p, "\\k needs <name>");
        p->pos++;
        u64 name = group_name(p);
        if (name == 0) return fail(p, "a malformed group name");
        i64 g = bitcast::<i64>(dictionary.quasar_CFDictionaryGetValue(p->names, name));
        object.release(name);
        if (g == 0) return fail(p, "a back-reference to an unknown group name");
        p->backrefs = true;
        i64 cf = ci(p) ? 1 : 0;
        return node(p, N_BACKREF, g, cf, 0);
    }
    if (c >= 0x31 && c <= 0x39) {
        i64 g = i64(c - 0x30);
        p->pos++;
        while (is_digit(cur(p)) && g * 10 + i64(cur(p) - 0x30) <= p->total) {
            g = g * 10 + i64(cur(p) - 0x30);
            p->pos++;
        }
        if (g > p->total) return fail(p, "a back-reference to a group that does not exist");
        p->backrefs = true;
        i64 cf = ci(p) ? 1 : 0;
        return node(p, N_BACKREF, g, cf, 0);
    }
    i64 first = i64(p->items.len / 3);
    if (class_escape(p)) {
        if (p->failed) return -1;
        i64 cf = ci(p) ? 2 : 0;
        return node(p, N_CLASS, first, 1, cf);
    }
    i64 v = char_escape(p);
    if (v == -2) return fail(p, "a malformed escape");
    if (v < 0) return fail(p, "an unknown escape");
    u32 ch = u32(v);
    bool fc = ci(p);
    return node(p, N_CHAR, i64(fc ? unicode.simple_fold(ch) : ch), fc ? 1 : 0, 0);
}

// {n}, {n,}, {n,m} at the position: true with the bounds, else false
// (the position unchanged).
bool interval(P& p, i64& lo, i64& hi) {
    i64 at = p->pos;
    if (cur(p) != 0x7b) return false;
    p->pos++;
    if (!is_digit(cur(p))) {
        p->pos = at;
        return false;
    }
    i64 a = 0;
    while (is_digit(cur(p))) {
        a = a * 10 + i64(cur(p) - 0x30);
        if (a > 100000) a = 100000;
        p->pos++;
    }
    i64 b = a;
    if (cur(p) == 0x2c) {
        p->pos++;
        if (is_digit(cur(p))) {
            b = 0;
            while (is_digit(cur(p))) {
                b = b * 10 + i64(cur(p) - 0x30);
                if (b > 100000) b = 100000;
                p->pos++;
            }
        } else {
            b = -1;
        }
    }
    if (cur(p) != 0x7d) {
        p->pos = at;
        return false;
    }
    p->pos++;
    *lo = a;
    *hi = b;
    return true;
}

i64 parse_atom(P& p) {
    skip_x(p);
    u32 c = cur(p);
    i64 m = (p->flags & MULTILINE) != 0 ? 1 : 0;
    i64 ux = (p->flags & UNIX_LINES) != 0 ? 1 : 0;
    if (c == 0x28) {
        p->pos++;
        return parse_group(p);
    }
    if (c == 0x5b) {
        p->pos++;
        return parse_class(p);
    }
    if (c == 0x2e) {
        p->pos++;
        i64 da = (p->flags & DOT_ALL) != 0 ? 1 : 0;
        return node(p, N_ANY, 0, da, ux);
    }
    if (c == 0x5e) {
        p->pos++;
        return node(p, N_BOL, 0, m, ux);
    }
    if (c == 0x24) {
        p->pos++;
        return node(p, N_EOL, 0, m, ux);
    }
    if (c == 0x5c) {
        p->pos++;
        return parse_escape(p);
    }
    if (c == 0x2a || c == 0x2b || c == 0x3f) return fail(p, "a quantifier with nothing to repeat");
    if (c == 0x7b) {
        i64 a = 0;
        i64 b = 0;
        if (interval(p, &mut a, &mut b)) return fail(p, "a quantifier with nothing to repeat");
    }
    u32 ch = take(p);
    bool fc = ci(p);
    return node(p, N_CHAR, i64(fc ? unicode.simple_fold(ch) : ch), fc ? 1 : 0, 0);
}

i64 parse_seq(P& p) {
    i64 cat = node(p, N_CAT, -1, 0, 0);
    while (true) {
        skip_x(p);
        if (at_end(p) || cur(p) == 0x7c || cur(p) == 0x29) break;
        i64 a = -2;
        if (cur(p) == 0x5c && peek(p, 1) == 0x51) {
            // \Q...\E: literal characters; a quantifier after it binds to
            // the last one.
            p->pos = p->pos + 2;
            bool fc = ci(p);
            while (!at_end(p) && !(cur(p) == 0x5c && peek(p, 1) == 0x45)) {
                u32 ch = take(p);
                if (a >= 0) add_child(p, cat, a);
                a = node(p, N_CHAR, i64(fc ? unicode.simple_fold(ch) : ch), fc ? 1 : 0, 0);
            }
            if (!at_end(p)) p->pos = p->pos + 2;
        } else {
            a = parse_atom(p);
        }
        if (p->failed) return -1;
        if (a == -2) continue;
        bool quantified = false;
        while (true) {
            skip_x(p);
            i64 lo = 0;
            i64 hi = 0;
            u32 q = cur(p);
            if (q == 0x2a) {
                p->pos++;
                lo = 0;
                hi = -1;
            } else if (q == 0x2b) {
                p->pos++;
                lo = 1;
                hi = -1;
            } else if (q == 0x3f) {
                p->pos++;
                lo = 0;
                hi = 1;
            } else if (!interval(p, &mut lo, &mut hi)) {
                break;
            }
            if (quantified) return fail(p, "a quantifier follows a quantifier");
            quantified = true;
            if (hi >= 0 && hi < lo) return fail(p, "an interval's maximum is below its minimum");
            i64 mode = 0;
            if (cur(p) == 0x3f) {
                mode = 1;
                p->pos++;
            } else if (cur(p) == 0x2b) {
                mode = 2;
                p->pos++;
            }
            i64 r = node(p, N_REPEAT, lo, hi, mode);
            ns(p, r, 4, a);
            a = r;
        }
        add_child(p, cat, a);
    }
    return cat;
}
i64 parse_alt(P& p) {
    i64 first = parse_seq(p);
    if (p->failed || cur(p) != 0x7c) return first;
    i64 alt = node(p, N_ALT, -1, 0, 0);
    add_child(p, alt, first);
    while (cur(p) == 0x7c) {
        p->pos++;
        i64 s = parse_seq(p);
        if (p->failed) return -1;
        add_child(p, alt, s);
    }
    return alt;
}

// The number of capturing groups (a first pass for multi-digit
// back-references).
i64 count_groups(P& p) {
    i64 n = 0;
    bool in_class = false;
    i64 i = 0;
    while (i < p->len) {
        u32 c = unit(p, i);
        if (c == 0x5c) {
            i = i + 2;
            continue;
        }
        if (in_class) {
            if (c == 0x5d) in_class = false;
        } else if (c == 0x5b) {
            in_class = true;
        } else if (c == 0x28) {
            if (unit(p, i + 1) != 0x3f) {
                n++;
            } else if (unit(p, i + 2) == 0x3c && unit(p, i + 3) != 0x3d && unit(p, i + 3) != 0x21) {
                n++;
            }
        }
        i++;
    }
    return n;
}

// ---- emitting -------------------------------------------------------------------------------

struct E {
    Arr prog;
    i64 marks;
    bool backrefs;
    bool big;
}
i64 pc(E& e) { return i64(e->prog.len / 4); }
i64 emit(E& e, i64 op, i64 a, i64 b, i64 c) {
    i64 at = pc(e);
    if (e->prog.len / 4 > MAX_PROGRAM) {
        e->big = true;
        return at;
    }
    push(&mut e->prog, op);
    push(&mut e->prog, a);
    push(&mut e->prog, b);
    push(&mut e->prog, c);
    return at;
}
// Sets field of instruction at to the next instruction's index.
void patch_here(E& e, i64 at, u64 field) {
    i64 v = pc(e);
    if (at < v) set(&mut e->prog, u64(at) * 4 + field, v);
}
void patch(E& e, i64 at, u64 field, i64 v) {
    if (at < pc(e)) set(&mut e->prog, u64(at) * 4 + field, v);
}

void gen(P& p, E& e, i64 n) {
    if (n < 0 || e->big) return;
    i64 k = nk(p, n, 0);
    i64 a = nk(p, n, 1);
    i64 b = nk(p, n, 2);
    i64 c = nk(p, n, 3);
    i64 ch = nk(p, n, 4);
    switch (k) {
        case N_CHAR: {
            i64 x = emit(e, I_CHAR, a, b, 0);
            break;
        }
        case N_ANY: {
            i64 x = emit(e, I_ANY, 0, b, c);
            break;
        }
        case N_CLASS: {
            i64 x = emit(e, I_CLASS, a, b, c);
            break;
        }
        case N_CAT: {
            i64 it = ch;
            while (it >= 0) {
                gen(p, e, it);
                it = nk(p, it, 5);
            }
            break;
        }
        case N_ALT: {
            // SPLIT alt, next; alt; JMP end; next: ...
            Arr jumps = arr();
            i64 it = ch;
            while (it >= 0) {
                i64 nx = nk(p, it, 5);
                if (nx >= 0) {
                    i64 sp = emit(e, I_SPLIT, 0, 0, 0);
                    i64 here = pc(e);
                    patch(e, sp, 1, here);
                    gen(p, e, it);
                    push(&mut jumps, emit(e, I_JMP, 0, 0, 0));
                    i64 here2 = pc(e);
                    patch(e, sp, 2, here2);
                } else {
                    gen(p, e, it);
                }
                it = nx;
            }
            i64 end = pc(e);
            for (u64 i = 0; i < jumps.len; i++) {
                i64 j = get(&mut jumps, i);
                patch(e, j, 1, end);
            }
            drop_arr(&mut jumps);
            break;
        }
        case N_GROUP: {
            if (a >= 0) {
                i64 x = emit(e, I_SAVE, a * 2, 0, 0);
            }
            gen(p, e, ch);
            if (a >= 0) {
                i64 y = emit(e, I_SAVE, a * 2 + 1, 0, 0);
            }
            break;
        }
        case N_LOOK: {
            i64 at = emit(e, I_LOOK, 0, a, 0);
            gen(p, e, ch);
            i64 x = emit(e, I_SUCCEED, 0, 0, 0);
            patch_here(e, at, 1);
            break;
        }
        case N_ATOMIC: {
            i64 at = emit(e, I_ATOMIC, 0, 0, 0);
            gen(p, e, ch);
            i64 x = emit(e, I_SUCCEED, 0, 0, 0);
            patch_here(e, at, 1);
            break;
        }
        case N_REPEAT: {
            if (c == 2) {
                // Possessive: the greedy loop, atomic.
                i64 at = emit(e, I_ATOMIC, 0, 0, 0);
                gen_repeat(p, e, ch, a, b, false);
                i64 x = emit(e, I_SUCCEED, 0, 0, 0);
                patch_here(e, at, 1);
            } else {
                gen_repeat(p, e, ch, a, b, c == 1);
            }
            break;
        }
        case N_BOL: {
            i64 x = emit(e, I_BOL, b, 0, c);
            break;
        }
        case N_EOL: {
            i64 x = emit(e, I_EOL, b, 0, c);
            break;
        }
        case N_BEGIN: {
            i64 x = emit(e, I_BEGIN, 0, 0, 0);
            break;
        }
        case N_END: {
            i64 x = emit(e, I_END, 0, 0, 0);
            break;
        }
        case N_END_NL: {
            i64 x = emit(e, I_END_NL, 0, 0, c);
            break;
        }
        case N_WORDB: {
            i64 x = emit(e, I_WORDB, a, 0, 0);
            break;
        }
        case N_BACKREF: {
            i64 x = emit(e, I_BACKREF, a, b, 0);
            break;
        }
        default: break;
    }
}
void gen_repeat(P& p, E& e, i64 body, i64 lo, i64 hi, bool lazy) {
    for (i64 i = 0; i < lo && !e->big; i++) gen(p, e, body);
    if (hi < 0) {
        // L: SPLIT body, out; body: [MARK k]; ...; [CHKPROG k]; JMP L
        i64 l = emit(e, I_SPLIT, 0, 0, 0);
        i64 k = e->marks;
        if (e->backrefs) {
            e->marks++;
            i64 x = emit(e, I_MARK, k, 0, 0);
        }
        i64 start = l + 1;
        gen(p, e, body);
        if (e->backrefs) {
            i64 y = emit(e, I_CHKPROG, k, 0, 0);
        }
        i64 j = emit(e, I_JMP, l, 0, 0);
        if (lazy) {
            patch_here(e, l, 1);
            patch(e, l, 2, start);
        } else {
            patch(e, l, 1, start);
            patch_here(e, l, 2);
        }
        return;
    }
    Arr splits = arr();
    for (i64 i = lo; i < hi && !e->big; i++) {
        i64 sp = emit(e, I_SPLIT, 0, 0, 0);
        push(&mut splits, sp);
        if (lazy) { patch_here(e, sp, 2); } else { patch_here(e, sp, 1); }
        gen(p, e, body);
    }
    for (u64 i = 0; i < splits.len; i++) {
        i64 sp = get(&mut splits, i);
        if (lazy) { patch_here(e, sp, 1); } else { patch_here(e, sp, 2); }
    }
    drop_arr(&mut splits);
}

// ---- the compiled expression ----------------------------------------------------------------
//
// A malloc'd block: +0 program, +8 its instructions, +16 class items, +24
// the number of capturing groups, +32 names (a CFDictionary name -> group,
// +1), +40 marks, +48 has back-references.

public u64 compile(u64 pattern, u64 options, str<'static>& why) {
    u64 units = units_of(pattern);
    P p = P{.pat = units, .len = string.length(pattern), .pos = 0, .flags = options, .nodes = arr(), .items = arr(), .groups = 0, .total = 0, .names = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), 0), .failed = false, .why = "", .backrefs = false};
    i64 root = -1;
    if ((options & LITERAL) != 0) {
        root = node(&mut p, N_CAT, -1, 0, 0);
        while (!at_end(&mut p)) {
            u32 ch = take(&mut p);
            bool c = (options & CASE_INSENSITIVE) != 0;
            i64 nd = node(&mut p, N_CHAR, i64(c ? unicode.simple_fold(ch) : ch), c ? 1 : 0, 0);
            add_child(&mut p, root, nd);
        }
    } else {
        p.total = count_groups(&mut p);
        root = parse_alt(&mut p);
        if (!p.failed && !at_end(&mut p)) {
            i64 x = fail(&mut p, "an unmatched closing parenthesis");
        }
    }
    base.mem_free(units);
    if (p.failed) {
        *why = p.why;
        drop_arr(&mut p.nodes);
        drop_arr(&mut p.items);
        object.release(p.names);
        return 0;
    }
    E e = E{.prog = arr(), .marks = 0, .backrefs = p.backrefs, .big = false};
    i64 s0 = emit(&mut e, I_SAVE, 0, 0, 0);
    gen(&mut p, &mut e, root);
    i64 s1 = emit(&mut e, I_SAVE, 1, 0, 0);
    i64 mt = emit(&mut e, I_MATCH, 0, 0, 0);
    drop_arr(&mut p.nodes);
    if (e.big) {
        *why = "the pattern is too large";
        drop_arr(&mut e.prog);
        drop_arr(&mut p.items);
        object.release(p.names);
        return 0;
    }
    u64 re = base.mem_zalloc(56);
    base.store64(re, e.prog.p);
    base.store64(re + 8, e.prog.len / 4);
    base.store64(re + 16, p.items.p);
    base.store64(re + 24, u64(p.groups));
    base.store64(re + 32, p.names);
    base.store64(re + 40, u64(e.marks));
    base.store64(re + 48, p.backrefs ? 1 : 0);
    return re;
}
public void release(u64 re) {
    if (re == 0) return;
    if (base.load64(re) != 0) base.mem_free(base.load64(re));
    if (base.load64(re + 16) != 0) base.mem_free(base.load64(re + 16));
    object.release(base.load64(re + 32));
    base.mem_free(re);
}
public u64 groups(u64 re) { return base.load64(re + 24); }
// The group named name, or 0.
public u64 group_named(u64 re, u64 name) {
    if (name == 0) return 0;
    return dictionary.quasar_CFDictionaryGetValue(base.load64(re + 32), name);
}

// ---- matching -------------------------------------------------------------------------------

public constexpr u64 ST_OK = 0;
public constexpr u64 ST_ABORTED = 1;

public struct M {
    public u64 re;
    public u64 text;
    public i64 len;
    // The region searched, the anchoring bounds and the bounds that look-
    // aheads and \b see.
    public i64 rs;
    public i64 re_end;
    public i64 as_;
    public i64 ae;
    public i64 ls;
    public i64 le;
    // The registers: 2 per group (and the whole match), then the marks.
    public u64 regs;
    public u64 nregs;
    public Arr trail;
    public Arr stack;
    public u64 memo;
    public u64 stride;
    public u64 steps;
    public u64 budget;
    public i64 need_end;
    public u64 status;
    public bool restart;
    public bool can_memo;
}

public M matcher(u64 re, u64 text, i64 len) {
    u64 ncap = (groups(re) + 1) * 2;
    u64 n = ncap + base.load64(re + 40);
    u64 regs = base.mem_alloc(usize(n * 8 + 8));
    return M{.re = re, .text = text, .len = len, .rs = 0, .re_end = len, .as_ = 0, .ae = len, .ls = 0, .le = len, .regs = regs, .nregs = n, .trail = arr(), .stack = arr(), .memo = 0, .stride = 0, .steps = 0, .budget = 0, .need_end = -1, .status = ST_OK, .restart = false, .can_memo = base.load64(re + 48) == 0};
}
public void done(M& m) {
    base.mem_free(m->regs);
    drop_arr(&mut m->trail);
    drop_arr(&mut m->stack);
    if (m->memo != 0) base.mem_free(m->memo);
    m->memo = 0;
}
public i64 reg(M& m, u64 i) { return ld(m->regs, i); }
void set_reg(M& m, u64 i, i64 v) {
    push(&mut m->trail, i64(i));
    push(&mut m->trail, ld(m->regs, i));
    base.store64(m->regs + i * 8, bitcast::<u64>(v));
}
void undo_to(M& m, u64 tl) {
    while (m->trail.len > tl) {
        u64 top = m->trail.len;
        i64 old = get(&mut m->trail, top - 1);
        i64 i = get(&mut m->trail, top - 2);
        base.store64(m->regs + u64(i) * 8, bitcast::<u64>(old));
        m->trail.len = m->trail.len - 2;
    }
}

u32 tu(M& m, i64 i) { return u32(base.load16(m->text + u64(i) * 2)); }
// The code point at i (below hi) and its width.
u32 cp_at(M& m, i64 i, i64 hi, i64& w) {
    u32 c = tu(m, i);
    *w = 1;
    if (c >= 0xd800 && c < 0xdc00 && i + 1 < hi) {
        u32 lo = tu(m, i + 1);
        if (lo >= 0xdc00 && lo < 0xe000) {
            *w = 2;
            return 0x10000 + ((c - 0xd800) << 10) + (lo - 0xdc00);
        }
    }
    return c;
}
// The code point before i (not below lo).
u32 cp_before(M& m, i64 i, i64 lo) {
    u32 c = tu(m, i - 1);
    if (c >= 0xdc00 && c < 0xe000 && i - 2 >= lo) {
        u32 h = tu(m, i - 2);
        if (h >= 0xd800 && h < 0xdc00) return 0x10000 + ((h - 0xd800) << 10) + (c - 0xdc00);
    }
    return c;
}
bool is_terminator(u32 c, bool unix) {
    if (unix) return c == 10;
    return c == 10 || c == 13 || c == 11 || c == 12 || c == 0x85 || c == 0x2028 || c == 0x2029;
}
public bool is_word(u32 c) {
    u8 g = unicode.category(c);
    return g <= unicode.ME || g == unicode.ND || g == unicode.PC || c == 0x200c || c == 0x200d;
}
bool special(i64 s, u32 c) {
    switch (s) {
        case S_WORD: return is_word(c);
        case S_DIGIT: return unicode.category(c) == unicode.ND;
        case S_SPACE: {
            u8 g = unicode.category(c);
            return (c >= 9 && c <= 13) || c == 0x20 || c == 0x85 || (g >= unicode.ZS && g <= unicode.ZP);
        }
        case S_HSPACE: return c == 9 || unicode.category(c) == unicode.ZS;
        case S_VSPACE: return (c >= 10 && c <= 13) || c == 0x85 || c == 0x2028 || c == 0x2029;
        case S_XDIGIT: return hexval(c) >= 0;
        case S_ALPHA: {
            u8 g = unicode.category(c);
            return g <= unicode.LO || g == unicode.NL;
        }
        case S_ANY: return true;
        case S_ASCII: return c < 0x80;
        default: break;
    }
    return false;
}
bool in_items(M& m, i64 first, i64 n, u32 c) {
    u64 items = base.load64(m->re + 16);
    for (i64 i = first; i < first + n; i++) {
        i64 k = ld(items, u64(i) * 3);
        i64 x = ld(items, u64(i) * 3 + 1);
        i64 y = ld(items, u64(i) * 3 + 2);
        bool hit = false;
        if (k == K_RANGE) {
            hit = i64(c) >= x && i64(c) <= y;
        } else if (k == K_CATS) {
            hit = ((bitcast::<u64>(x) >> u64(unicode.category(c))) & 1) != 0;
            if (y != 0) hit = !hit;
        } else {
            hit = special(x, c);
            if (y != 0) hit = !hit;
        }
        if (hit) return true;
    }
    return false;
}
bool in_class(M& m, i64 first, i64 n, i64 flags, u32 c) {
    bool hit = in_items(m, first, n, c);
    if (!hit && (flags & 2) != 0) {
        hit = in_items(m, first, n, unicode.simple_fold(c)) || in_items(m, first, n, unicode.simple_lower(c)) || in_items(m, first, n, unicode.simple_upper(c));
    }
    return (flags & 1) != 0 ? !hit : hit;
}
bool word_before(M& m, i64 pos) {
    i64 lo = m->ls;
    return pos > lo && is_word(cp_before(m, pos, lo));
}
bool word_after(M& m, i64 pos) {
    if (pos >= m->le) return false;
    i64 w = 0;
    i64 hb_w = m->le;
    return is_word(cp_at(m, pos, hb_w, &mut w));
}

void push_choice(M& m, i64 pc, i64 pos) {
    push(&mut m->stack, pc);
    push(&mut m->stack, pos);
    push(&mut m->stack, i64(m->trail.len));
}

// Runs from pc at pos; the end position, or -1. sub: the inside of a
// look-ahead or atomic group (no memo).
i64 run(M& m, i64 pc0, i64 pos0, bool sub) {
    u64 prog = base.load64(m->re);
    u64 floor = m->stack.len;
    push_choice(m, pc0, pos0);
    while (m->stack.len > floor) {
        u64 top = m->stack.len;
        i64 pc = get(&mut m->stack, top - 3);
        i64 pos = get(&mut m->stack, top - 2);
        u64 tl = u64(get(&mut m->stack, top - 1));
        m->stack.len = m->stack.len - 3;
        undo_to(m, tl);
        bool alive = true;
        while (alive) {
            m->steps++;
            if (m->steps > m->budget) {
                if (m->memo == 0 && m->can_memo && !sub) {
                    m->restart = true;
                } else {
                    m->status = ST_ABORTED;
                }
                m->stack.len = floor;
                return -1;
            }
            if (m->memo != 0 && !sub) {
                u64 bitno = u64(pc) * m->stride + u64(pos - m->rs);
                u64 word = m->memo + (bitno >> 6) * 8;
                u64 mask = u64(1) << (bitno & 63);
                if ((base.load64(word) & mask) != 0) {
                    alive = false;
                    break;
                }
                base.store64(word, base.load64(word) | mask);
            }
            u64 ip = prog + u64(pc) * 32;
            i64 op = ld(ip, 0);
            i64 a = ld(ip, 1);
            i64 b = ld(ip, 2);
            i64 c = ld(ip, 3);
            switch (op) {
                case I_CHAR: {
                    if (pos >= m->re_end) {
                        alive = false;
                        break;
                    }
                    i64 w = 0;
                    i64 hb_w = m->re_end;
                    u32 ch = cp_at(m, pos, hb_w, &mut w);
                    if (b != 0) ch = unicode.simple_fold(ch);
                    if (i64(ch) != a) {
                        alive = false;
                        break;
                    }
                    pos = pos + w;
                    pc++;
                    break;
                }
                case I_ANY: {
                    if (pos >= m->re_end) {
                        alive = false;
                        break;
                    }
                    i64 w = 0;
                    i64 hb_w = m->re_end;
                    u32 ch = cp_at(m, pos, hb_w, &mut w);
                    if (b == 0 && is_terminator(ch, c != 0)) {
                        alive = false;
                        break;
                    }
                    pos = pos + w;
                    pc++;
                    break;
                }
                case I_CLASS: {
                    if (pos >= m->re_end) {
                        alive = false;
                        break;
                    }
                    i64 w = 0;
                    i64 hb_w = m->re_end;
                    u32 ch = cp_at(m, pos, hb_w, &mut w);
                    if (!in_class(m, a, b, c, ch)) {
                        alive = false;
                        break;
                    }
                    pos = pos + w;
                    pc++;
                    break;
                }
                case I_SPLIT: {
                    push_choice(m, b, pos);
                    pc = a;
                    break;
                }
                case I_JMP: {
                    pc = a;
                    break;
                }
                case I_SAVE: {
                    set_reg(m, u64(a), pos);
                    pc++;
                    break;
                }
                case I_MARK: {
                    u64 slot = (groups(m->re) + 1) * 2 + u64(a);
                    set_reg(m, slot, pos);
                    pc++;
                    break;
                }
                case I_CHKPROG: {
                    u64 slot2 = (groups(m->re) + 1) * 2 + u64(a);
                    if (reg(m, slot2) == pos) {
                        alive = false;
                        break;
                    }
                    pc++;
                    break;
                }
                case I_MATCH: {
                    if (m->need_end >= 0 && pos != m->need_end) {
                        alive = false;
                        break;
                    }
                    m->stack.len = floor;
                    return pos;
                }
                case I_SUCCEED: {
                    m->stack.len = floor;
                    return pos;
                }
                case I_BEGIN: {
                    if (pos != m->as_) { alive = false; } else { pc++; }
                    break;
                }
                case I_END: {
                    if (pos != m->ae) { alive = false; } else { pc++; }
                    break;
                }
                case I_END_NL: {
                    bool ok = pos == m->ae;
                    if (!ok && pos < m->ae) {
                        i64 w = 0;
                        i64 hb_w = m->ae;
                        u32 ch = cp_at(m, pos, hb_w, &mut w);
                        if (is_terminator(ch, c != 0)) {
                            i64 after = pos + w;
                            if (ch == 13 && after < m->ae && tu(m, after) == 10 && c == 0) after++;
                            ok = after == m->ae;
                        }
                    }
                    if (!ok) { alive = false; } else { pc++; }
                    break;
                }
                case I_BOL: {
                    bool ok = pos == m->as_;
                    if (!ok && a != 0 && pos > m->as_ && pos < m->ae) {
                        u32 prev = tu(m, pos - 1);
                        ok = is_terminator(prev, c != 0) && !(prev == 13 && tu(m, pos) == 10 && c == 0);
                    }
                    if (!ok) { alive = false; } else { pc++; }
                    break;
                }
                case I_EOL: {
                    bool ok = pos == m->ae;
                    if (!ok && pos < m->ae) {
                        i64 w = 0;
                        i64 hb_w = m->ae;
                        u32 ch = cp_at(m, pos, hb_w, &mut w);
                        if (is_terminator(ch, c != 0)) {
                            if (a != 0) {
                                ok = !(ch == 10 && pos > m->as_ && tu(m, pos - 1) == 13 && c == 0);
                            } else {
                                i64 after = pos + w;
                                if (ch == 13 && after < m->ae && tu(m, after) == 10 && c == 0) after++;
                                ok = after == m->ae;
                            }
                        }
                    }
                    if (!ok) { alive = false; } else { pc++; }
                    break;
                }
                case I_WORDB: {
                    bool at_b = word_before(m, pos) != word_after(m, pos);
                    if (at_b == (a != 0)) { alive = false; } else { pc++; }
                    break;
                }
                case I_BACKREF: {
                    i64 s = reg(m, u64(a) * 2);
                    i64 e = reg(m, u64(a) * 2 + 1);
                    if (s < 0 || e < 0) {
                        alive = false;
                        break;
                    }
                    i64 i = s;
                    i64 q = pos;
                    while (i < e && alive) {
                        if (q >= m->re_end) {
                            alive = false;
                            break;
                        }
                        i64 w1 = 0;
                        i64 w2 = 0;
                        u32 x = cp_at(m, i, e, &mut w1);
                        i64 hb_w2 = m->re_end;
                        u32 y = cp_at(m, q, hb_w2, &mut w2);
                        if (b != 0) {
                            x = unicode.simple_fold(x);
                            y = unicode.simple_fold(y);
                        }
                        if (x != y) alive = false;
                        i = i + w1;
                        q = q + w2;
                    }
                    if (alive) {
                        pos = q;
                        pc++;
                    }
                    break;
                }
                case I_LOOK: {
                    u64 tl0 = m->trail.len;
                    i64 save_end = m->re_end;
                    m->re_end = m->le;
                    i64 save_need = m->need_end;
                    m->need_end = -1;
                    i64 r = run(m, pc + 1, pos, true);
                    m->re_end = save_end;
                    m->need_end = save_need;
                    if (m->status != ST_OK || m->restart) {
                        m->stack.len = floor;
                        return -1;
                    }
                    if ((r >= 0) == (b != 0)) {
                        undo_to(m, tl0);
                        alive = false;
                        break;
                    }
                    if (b != 0) undo_to(m, tl0);
                    pc = a;
                    break;
                }
                case I_ATOMIC: {
                    i64 save_need = m->need_end;
                    m->need_end = -1;
                    i64 r = run(m, pc + 1, pos, true);
                    m->need_end = save_need;
                    if (m->status != ST_OK || m->restart) {
                        m->stack.len = floor;
                        return -1;
                    }
                    if (r < 0) {
                        alive = false;
                        break;
                    }
                    pos = r;
                    pc = a;
                    break;
                }
                default: {
                    alive = false;
                    break;
                }
            }
        }
    }
    return -1;
}

// Searches for the leftmost match starting at from or later (only at
// from when anchored), within the region; need_end >= 0 requires the
// match to end there. True with the registers set.
public bool find(M& m, i64 from, bool anchored) {
    u64 n = base.load64(m->re + 8);
    u64 positions = u64(m->re_end - m->rs + 1);
    u64 bits = n * positions;
    m->can_memo = base.load64(m->re + 48) == 0 && bits <= 67108864;
    m->stride = positions;
    m->steps = 0;
    m->budget = m->can_memo ? 100000 + 64 * positions : 50000000;
    m->status = ST_OK;
    m->restart = false;
    if (m->memo != 0) {
        base.mem_free(m->memo);
        m->memo = 0;
    }
    i64 s = from;
    while (s <= m->re_end) {
        for (u64 i = 0; i < m->nregs; i++) base.store64(m->regs + i * 8, bitcast::<u64>(-1));
        m->trail.len = 0;
        m->stack.len = 0;
        i64 r = run(m, 0, s, false);
        if (m->restart) {
            // Too many steps: again from here, with the memo.
            m->restart = false;
            m->memo = base.mem_zalloc(usize((bits + 63) / 64 * 8));
            m->budget = bits * 4 + 1000000;
            m->steps = 0;
            continue;
        }
        if (m->status != ST_OK) return false;
        if (r >= 0) return true;
        if (anchored || s >= m->re_end) break;
        i64 w = 0;
        i64 hb_w = m->re_end;
        u32 ch = cp_at(m, s, hb_w, &mut w);
        s = s + w;
    }
    return false;
}
