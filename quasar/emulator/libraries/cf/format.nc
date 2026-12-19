// emulator.libraries.cf.format: format strings with %@, for
// CFStringCreateWithFormat, CFStringAppendFormat and NSLog
// (docs/FRAMEWORKS.md §4).
//
// Arguments are read from a System V x86_64 va_list, which macOS uses on
// x86_64 too: {u32 gp_offset, u32 fp_offset, u64 overflow_arg_area, u64
// reg_save_area}. The variadic entry points (libraries.variadic) build one
// from their registers; CFStringCreateWithFormatAndArguments and NSLogv
// receive the guest's.
//
// Conversions:
// - %@: the object's description (CFCopyDescription); "(null)" for NULL;
//   width and precision are ignored.
// - %p: "0x" and lowercase hex digits ("0x0" for NULL), as on Darwin.
// - %d %i %u %o %x %X %D %U %O %c %s %e %E %f %F %g %G %a %A with
//   flags, width, precision (also '*') and the length modifiers hh h l ll
//   q z t j: formatted by glibc's snprintf, one conversion at a time, with
//   the argument narrowed to the size its modifier gives.
// - %C (unichar) and %S (NUL-terminated UTF-16): Unicode text.
// - %%: '%'.
// - Not supported: positional arguments (%1$@), %n (nothing is written)
//   and long double (%Lf, which prints "<long double>"); each is reported
//   once on standard error.
@mode(controlled) module emulator.libraries.cf.format;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_int snprintf(u8* out, usize n, const u8* fmt, ...);
}

// ---- va_list ----------------------------------------------------------------------------

public u64 next_gp(u64 va) {
    u32 gp = base.load32(va);
    if (gp < 48) {
        base.store32(va, gp + 8);
        return base.load64(base.load64(va + 16) + u64(gp));
    }
    u64 ov = base.load64(va + 8);
    base.store64(va + 8, ov + 8);
    return base.load64(ov);
}

public f64 next_fp(u64 va) {
    u32 fp = base.load32(va + 4);
    if (fp < 176) {
        base.store32(va + 4, fp + 16);
        return bitcast::<f64>(base.load64(base.load64(va + 16) + u64(fp)));
    }
    u64 ov = base.load64(va + 8);
    base.store64(va + 8, ov + 8);
    return bitcast::<f64>(base.load64(ov));
}

// A long double argument: always in memory, 16-byte aligned.
void skip_long_double(u64 va) {
    u64 ov = (base.load64(va + 8) + 15) & ~u64(15);
    base.store64(va + 8, ov + 16);
}

// ---- formatting --------------------------------------------------------------------------

static bool WARNED = false;

void unsupported(str what) {
    unsafe {
        if (WARNED) return;
        WARNED = true;
    }
    log.warn("format strings: {} is not supported (docs/FRAMEWORKS.md §4)", what);
}

bool is_digit(u8 c) { return c >= '0' && c <= '9'; }

// Runs snprintf with the single-conversion format in spec (NUL-terminated)
// and appends the result.
void emit_int(buf.Buf& out, const buf.Buf& spec, i64 v) {
    unsafe {
        const u8* f = ptr_from_addr::<u8>(usize(spec->p));
        c_int n = snprintf(null, 0, f, v);
        if (n < 0) return;
        buf.reserve(out, usize(n) + 1);
        c_int k = snprintf(ptr_from_addr::<u8>(usize(out->p + u64(out->len))), usize(n) + 1, f, v);
        out->len = out->len + usize(n);
    }
}

void emit_u64(buf.Buf& out, const buf.Buf& spec, u64 v) {
    unsafe {
        const u8* f = ptr_from_addr::<u8>(usize(spec->p));
        c_int n = snprintf(null, 0, f, v);
        if (n < 0) return;
        buf.reserve(out, usize(n) + 1);
        c_int k = snprintf(ptr_from_addr::<u8>(usize(out->p + u64(out->len))), usize(n) + 1, f, v);
        out->len = out->len + usize(n);
    }
}

void emit_double(buf.Buf& out, const buf.Buf& spec, f64 v) {
    unsafe {
        const u8* f = ptr_from_addr::<u8>(usize(spec->p));
        c_int n = snprintf(null, 0, f, v);
        if (n < 0) return;
        buf.reserve(out, usize(n) + 1);
        c_int k = snprintf(ptr_from_addr::<u8>(usize(out->p + u64(out->len))), usize(n) + 1, f, v);
        out->len = out->len + usize(n);
    }
}

// Appends the description of object o (a CF object Quasar made, else its
// address).
public void object_text(u64 o, buf.Buf& out) {
    if (o == 0) {
        buf.text(out, "(null)");
        return;
    }
    if (base.type_of(o) == 0 && !base.is_objc(o)) {
        buf.text(out, "<0x");
        buf.hex(out, o);
        buf.byte(out, '>');
        return;
    }
    u64 d = object.describe(o);
    string.utf8(d, out);
    object.release(d);
}

// Formats the UTF-8 format f with the arguments in va, appending to out.
public void run(str f, u64 va, buf.Buf& out) {
    usize i = 0;
    while (i < f.len) {
        u8 c = f[i];
        if (c != '%') {
            buf.byte(out, c);
            i++;
            continue;
        }
        usize start = i;
        i++;
        if (i >= f.len) {
            buf.byte(out, '%');
            break;
        }
        // flags
        buf.Buf spec = buf.make();
        buf.byte(&mut spec, '%');
        while (i < f.len && (f[i] == '-' || f[i] == '+' || f[i] == ' ' || f[i] == '#' || f[i] == '0' || f[i] == '\'')) {
            if (f[i] != '\'') buf.byte(&mut spec, f[i]);
            i++;
        }
        // width
        if (i < f.len && f[i] == '*') {
            buf.signed(&mut spec, i64(base.int32(next_gp(va))));
            i++;
        } else {
            usize ds = i;
            while (i < f.len && is_digit(f[i])) {
                buf.byte(&mut spec, f[i]);
                i++;
            }
            if (i < f.len && f[i] == '$' && i > ds) {
                unsupported("a positional argument (%n$)");
                for (usize k = start; k <= i; k++) buf.byte(out, f[k]);
                i++;
                buf.release(&mut spec);
                continue;
            }
        }
        // precision
        if (i < f.len && f[i] == '.') {
            buf.byte(&mut spec, '.');
            i++;
            if (i < f.len && f[i] == '*') {
                i64 p = i64(base.int32(next_gp(va)));
                if (p >= 0) buf.signed(&mut spec, p);
                i++;
            } else {
                while (i < f.len && is_digit(f[i])) {
                    buf.byte(&mut spec, f[i]);
                    i++;
                }
            }
        }
        // length: 1 hh, 2 h, 0 none, 8 l/ll/q/z/t/j, 16 L
        u32 size = 0;
        while (i < f.len) {
            u8 m = f[i];
            if (m == 'h') {
                size = size == 2 ? 1 : 2;
            } else if (m == 'l' || m == 'q' || m == 'z' || m == 't' || m == 'j') {
                size = 8;
            } else if (m == 'L') {
                size = 16;
            } else {
                break;
            }
            i++;
        }
        if (i >= f.len) {
            for (usize k = start; k < f.len; k++) buf.byte(out, f[k]);
            buf.release(&mut spec);
            break;
        }
        u8 conv = f[i];
        i++;
        if (conv == 'D' || conv == 'U' || conv == 'O') {
            size = 8;
            conv = conv == 'D' ? 'd' : (conv == 'U' ? 'u' : 'o');
        }
        if (conv == '%') {
            buf.byte(out, '%');
        } else if (conv == '@') {
            object_text(next_gp(va), out);
        } else if (conv == 'd' || conv == 'i') {
            u64 raw = next_gp(va);
            i64 v = base.int64(raw);
            if (size == 0) v = i64(base.int32(raw));
            if (size == 2) v = i64(bitcast::<i16>(u16(raw & 0xffff)));
            if (size == 1) v = i64(bitcast::<i8>(u8(raw & 0xff)));
            buf.text(&mut spec, "lld");
            buf.byte(&mut spec, 0);
            emit_int(out, &spec, v);
        } else if (conv == 'u' || conv == 'o' || conv == 'x' || conv == 'X') {
            u64 v = next_gp(va);
            if (size == 0) v = v & 0xffffffff;
            if (size == 2) v = v & 0xffff;
            if (size == 1) v = v & 0xff;
            buf.text(&mut spec, "ll");
            buf.byte(&mut spec, conv);
            buf.byte(&mut spec, 0);
            emit_u64(out, &spec, v);
        } else if (conv == 'c') {
            u64 v = next_gp(va) & 0xff;
            if (v < 0x80) { buf.byte(out, u8(v)); } else { buf.scalar(out, u32(v)); }
        } else if (conv == 'C') {
            buf.scalar(out, u32(next_gp(va) & 0xffff));
        } else if (conv == 's') {
            u64 p = next_gp(va);
            if (p == 0) {
                buf.text(out, "(null)");
            } else {
                buf.byte(&mut spec, 's');
                buf.byte(&mut spec, 0);
                emit_u64(out, &spec, p);
            }
        } else if (conv == 'S') {
            u64 p = next_gp(va);
            if (p == 0) {
                buf.text(out, "(null)");
            } else {
                usize n = 0;
                while (base.load16(p + u64(n) * 2) != 0) n++;
                u64 s = string.from_units(p, i64(n));
                string.utf8(s, out);
                object.release(s);
            }
        } else if (conv == 'p') {
            // Darwin's form, "0x0" for NULL too (glibc's would be "(nil)");
            // width and flags are ignored.
            buf.text(out, "0x");
            buf.hex(out, next_gp(va));
        } else if (conv == 'e' || conv == 'E' || conv == 'f' || conv == 'F' || conv == 'g' || conv == 'G' || conv == 'a' || conv == 'A') {
            if (size == 16) {
                skip_long_double(va);
                unsupported("long double (%L)");
                buf.text(out, "<long double>");
            } else {
                buf.byte(&mut spec, conv);
                buf.byte(&mut spec, 0);
                emit_double(out, &spec, next_fp(va));
            }
        } else if (conv == 'n') {
            u64 ignored = next_gp(va);
            unsupported("%n");
        } else {
            // Unknown conversion: copied as written, no argument consumed.
            for (usize k = start; k < i; k++) buf.byte(out, f[k]);
        }
        buf.release(&mut spec);
    }
}

// Formats the CFString format with the arguments in va, appending UTF-8.
public void format(u64 fmt, u64 va, buf.Buf& out) {
    buf.Buf f = buf.make();
    string.utf8(fmt, &mut f);
    run(buf.view(&f), va, out);
    buf.release(&mut f);
}

// ---- the C interface ------------------------------------------------------------------

public extern "C" u64 quasar_CFStringCreateWithFormatAndArguments(u64 alloc, u64 options, u64 fmt, u64 va) {
    string.check(fmt, "CFStringCreateWithFormat");
    buf.Buf b = buf.make();
    format(fmt, va, &mut b);
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    if (s == 0) s = string.from_bytes(b.p, b.len, string.ENC_LATIN1);
    buf.release(&mut b);
    return s;
}

public extern "C" void quasar_CFStringAppendFormatAndArguments(u64 m, u64 options, u64 fmt, u64 va) {
    string.check(fmt, "CFStringAppendFormat");
    if (!string.is_mutable(m)) base.fatal_in("CFStringAppendFormat", "the string is not mutable");
    buf.Buf b = buf.make();
    format(fmt, va, &mut b);
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    if (s == 0) s = string.from_bytes(b.p, b.len, string.ENC_LATIN1);
    string.append(m, s);
    object.release(s);
    buf.release(&mut b);
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 2;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFStringCreateWithFormatAndArguments";
        case 1: return "_CFStringAppendFormatAndArguments";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFStringCreateWithFormatAndArguments);
        case 1: return base.fn_addr(quasar_CFStringAppendFormatAndArguments);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
