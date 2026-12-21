// emulator.objc.unwind: Objective-C exceptions (docs/OBJC_RUNTIME.md §7,
// milestone O6; LANGUAGE_DECISIONS.md LD-004).
//
// The unwinder is written for Quasar from the public descriptions of the
// formats: the Itanium C++ ABI's two-phase exception handling and its
// LSDA (the call-site, action and type tables of __gcc_except_tab), DWARF
// call-frame information (.eh_frame and .eh_frame_hdr, as the System V
// AMD64 ABI and the LSB describe them) and the Mach-O compact unwind
// format (__unwind_info, LLVM's documentation of compact unwinding).
//
// Frames are found in three kinds of code:
// - guest images (registered by the loader, register_image): their
//   __unwind_info, whose entries are compact encodings (RBP frames,
//   frameless with an immediate or indirect stack size) or point into
//   __eh_frame (DWARF mode), with each function's personality and LSDA;
// - Quasar itself and the host's shared libraries: .eh_frame, found with
//   glibc's _dl_find_object and the .eh_frame_hdr search table. Quasar is
//   built with NovaC's -funwind-tables (D-098) so that its frames are
//   described; its hand-written assembly carries CFI directives;
// - anything else (no description): the walk stops there, and an
//   exception that found no handler before it is uncaught.
//
// Throwing (objc_exception_throw, objc_exception_rethrow, _Unwind_Resume)
// goes through a few instructions of assembly that record the caller's
// callee-saved registers, stack pointer and return address. Phase 1 walks
// the frames from there, asking each guest frame whose personality is
// ___objc_personality_v0 (Quasar's own: no other personality is served)
// whether its LSDA has a @catch for the exception's class; the first one
// that does is the handler. No handler: the uncaught-exception stop of
// OD-7. Phase 2 walks again and lands in every cleanup on the way
// (@finally, ARC's releases, @synchronized's exit), each of which ends in
// _Unwind_Resume, and then in the handler, with rax the exception record
// and edx the handler's selector; the handler calls objc_begin_catch and,
// at the end of the @catch, objc_end_catch.
//
// Frames of Quasar's own NovaC code between a throw and a guest handler
// are discarded: NovaC has no cleanups (D-015). A lock such code held, or
// a class whose +initialize threw, stays as it was.
@mode(kernel) module emulator.objc.unwind;
import std.io;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.macho.bytes;
import emulator.macho.format;
import emulator.macho.parse;
import emulator.objc.classes;

// ---- assembly: capturing the caller's context, and landing -----------------------------
//
// A context is 17 words, indexed by DWARF register number: rax 0, rdx 1,
// rcx 2, rbx 3, rsi 4, rdi 5, rbp 6, rsp 7, r8-r15 8-15, the return
// address 16.

asm(".macro QUASAR_UW_CAPTURE name, target\n.text\n.globl \\name\n.type \\name, @function\n.p2align 4\n\\name:\n  .cfi_startproc\n  sub $136, %rsp\n  .cfi_def_cfa_offset 144\n  mov %rbx, 24(%rsp)\n  mov %rbp, 48(%rsp)\n  mov %r12, 96(%rsp)\n  mov %r13, 104(%rsp)\n  mov %r14, 112(%rsp)\n  mov %r15, 120(%rsp)\n  lea 144(%rsp), %rax\n  mov %rax, 56(%rsp)\n  mov 136(%rsp), %rax\n  mov %rax, 128(%rsp)\n  mov %rsp, %rsi\n  call \\target\n  ud2\n  .cfi_endproc\n.size \\name, . - \\name\n.endm\nQUASAR_UW_CAPTURE quasar_uw_throw_entry, quasar_uw_throw\nQUASAR_UW_CAPTURE quasar_uw_resume_entry, quasar_uw_resume\nQUASAR_UW_CAPTURE quasar_uw_rethrow_entry, quasar_uw_rethrow\n");
asm(".text\n.globl quasar_uw_jump\n.type quasar_uw_jump, @function\n.p2align 4\nquasar_uw_jump:\n  mov 24(%rdi), %rbx\n  mov 48(%rdi), %rbp\n  mov 96(%rdi), %r12\n  mov 104(%rdi), %r13\n  mov 112(%rdi), %r14\n  mov 120(%rdi), %r15\n  mov 0(%rdi), %rax\n  mov 8(%rdi), %rdx\n  mov 128(%rdi), %rcx\n  mov 56(%rdi), %rsp\n  jmp *%rcx\n.size quasar_uw_jump, . - quasar_uw_jump\n");

extern "C" {
    static u8 quasar_uw_throw_entry;
    static u8 quasar_uw_resume_entry;
    static u8 quasar_uw_rethrow_entry;
    static u8 quasar_uw_jump;
    c_int _dl_find_object(u64 pc, u64 result);
    void abort();
}

constexpr u64 NREGS = 17;
constexpr u64 RSP = 7;
constexpr u64 RA = 16;

// The entry points libobjc and libSystem export.
public u64 throw_entry() { unsafe { return u64(addr(&quasar_uw_throw_entry)); } }
public u64 resume_entry() { unsafe { return u64(addr(&quasar_uw_resume_entry)); } }
public u64 rethrow_entry() { unsafe { return u64(addr(&quasar_uw_rethrow_entry)); } }

extern "C" void quasar_uw_type1(u64 a) {}
void call_entry(u64 f, u64 a) {
    @callconv(c) void fn(u64) p = quasar_uw_type1;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = f;
        p(a);
    }
}
void jump(u64 regs) { call_entry(u64(addr(&quasar_uw_jump)), regs); }

// objc_exception_throw from Quasar's own code (Foundation's raises).
public void raise_object(u64 o) {
    call_entry(throw_entry(), o);
    unsafe { abort(); }
}

// ---- reading -----------------------------------------------------------------------------

struct Cur { u64 p; }

u64 uleb(Cur& c) {
    u64 r = 0;
    u64 shift = 0;
    while (true) {
        u8 b = base.load8(c->p);
        c->p = c->p + 1;
        if (shift < 64) r = r | (u64(b & 0x7f) << shift);
        shift = shift + 7;
        if ((b & 0x80) == 0) break;
    }
    return r;
}
// A signed LEB128, as its two's complement.
u64 sleb(Cur& c) {
    u64 r = 0;
    u64 shift = 0;
    u8 b = 0;
    while (true) {
        b = base.load8(c->p);
        c->p = c->p + 1;
        if (shift < 64) r = r | (u64(b & 0x7f) << shift);
        shift = shift + 7;
        if ((b & 0x80) == 0) break;
    }
    if (shift < 64 && (b & 0x40) != 0) r = r | (0xffffffffffffffff << shift);
    return r;
}
u64 sx16(u64 v) { return (v & 0x8000) != 0 ? v | 0xffffffffffff0000 : v; }
u64 sx32(u64 v) { return (v & 0x80000000) != 0 ? v | 0xffffffff00000000 : v; }

constexpr u8 OMIT = 0xff;

// A pointer in DWARF exception-header encoding enc; base for datarel.
@overflow(wrap) u64 read_enc(Cur& c, u8 enc, u64 datarel) {
    if (enc == OMIT) return 0;
    u64 start = c->p;
    u64 v = 0;
    u8 low = enc & 0x0f;
    if (low == 0x00 || low == 0x04 || low == 0x0c) {
        v = base.load64(c->p);
        c->p = c->p + 8;
    } else if (low == 0x01) {
        v = uleb(c);
    } else if (low == 0x09) {
        v = sleb(c);
    } else if (low == 0x02) {
        v = u64(base.load16(c->p));
        c->p = c->p + 2;
    } else if (low == 0x0a) {
        v = sx16(u64(base.load16(c->p)));
        c->p = c->p + 2;
    } else if (low == 0x03) {
        v = u64(base.load32(c->p));
        c->p = c->p + 4;
    } else if (low == 0x0b) {
        v = sx32(u64(base.load32(c->p)));
        c->p = c->p + 4;
    } else {
        return 0;
    }
    // A zero stays a null pointer, whatever the application.
    if (v == 0) return 0;
    u8 app = enc & 0x70;
    if (app == 0x10) v = v + start;
    if (app == 0x30) v = v + datarel;
    if ((enc & 0x80) != 0) v = base.load64(v);
    return v;
}
// The size of an encoded value that is not LEB128.
u64 enc_size(u8 enc) {
    u8 low = enc & 0x0f;
    if (low == 0x02 || low == 0x0a) return 2;
    if (low == 0x03 || low == 0x0b) return 4;
    return 8;
}

// ---- guest images -----------------------------------------------------------------------

constexpr u64 MAX_IMAGES = 64;
constexpr u64 IMG = 7;   // lo, hi, header, unwind_info, its size, eh_frame, its size
static u64[448] IMAGES = {};
static u64 NIMAGES = 0;

public void add_image(u64 lo, u64 hi, u64 header, u64 ui, u64 uis, u64 eh, u64 ehs) {
    unsafe {
        if (NIMAGES >= MAX_IMAGES) return;
        usize k = usize(NIMAGES * IMG);
        IMAGES[k] = lo;
        IMAGES[k + 1] = hi;
        IMAGES[k + 2] = header;
        IMAGES[k + 3] = ui;
        IMAGES[k + 4] = uis;
        IMAGES[k + 5] = eh;
        IMAGES[k + 6] = ehs;
        NIMAGES = NIMAGES + 1;
    }
}
u64 img(u64 i, u64 f) { unsafe { return IMAGES[usize(i * IMG + f)]; } }

// Records the unwind sections of image im of file f, mapped at
// [lo, lo + span) with its Mach header at header and the given slide.
public void register_image(slice<const u8> f, const parse.Image& im, u64 slide, u64 header, u64 lo, u64 span) {
    u64 ui = 0;
    u64 uis = 0;
    u64 eh = 0;
    u64 ehs = 0;
    u64 off = im->cmds;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (c.cmd != format.LC_SEGMENT_64) continue;
        if (parse.segment(f, im, &c) is ok(g)) {
            for (u32 k = 0; k < g.nsects; k++) {
                parse.Section s = parse.section(f, im, &g, k);
                str n = bytes.name16(f, usize(s.name));
                if (text.equals(n, "__unwind_info")) {
                    ui = s.addr + slide;
                    uis = s.size;
                } else if (text.equals(n, "__eh_frame")) {
                    eh = s.addr + slide;
                    ehs = s.size;
                }
            }
        }
    }
    add_image(lo, lo + span, header, ui, uis, eh, ehs);
}

// ---- finding a frame's description -------------------------------------------------------
//
// A frame record (8 words): function start, LSDA, personality, kind
// (KIND_COMPACT or KIND_DWARF), compact encoding, FDE address, the
// function's image header (compact), 0.

constexpr u64 KIND_COMPACT = 1;
constexpr u64 KIND_DWARF = 2;

// Compact encodings (x86_64).
constexpr u64 MODE_MASK = 0x0f000000;
constexpr u64 MODE_RBP = 0x01000000;
constexpr u64 MODE_IMMD = 0x02000000;
constexpr u64 MODE_IND = 0x03000000;
constexpr u64 MODE_DWARF = 0x04000000;

// Looks pc up in guest image i's __unwind_info; fills fr.
@overflow(wrap) bool compact_lookup(u64 i, u64 pc, u64 fr) {
    u64 ui = img(i, 3);
    u64 header = img(i, 2);
    if (ui == 0 || base.load32(ui) != 1) return false;
    u64 common_off = u64(base.load32(ui + 4));
    u64 common_n = u64(base.load32(ui + 8));
    u64 pers_off = u64(base.load32(ui + 12));
    u64 pers_n = u64(base.load32(ui + 16));
    u64 index_off = u64(base.load32(ui + 20));
    u64 index_n = u64(base.load32(ui + 24));
    if (index_n < 2) return false;
    u64 target = pc - header;
    // The first-level index: entries of 12 bytes; the last is a sentinel.
    u64 lo = 0;
    u64 hi = index_n - 1;
    while (lo + 1 < hi) {
        u64 mid = (lo + hi) / 2;
        if (u64(base.load32(ui + index_off + mid * 12)) <= target) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    u64 ie = ui + index_off + lo * 12;
    u64 first_fn = u64(base.load32(ie));
    u64 next_fn = u64(base.load32(ie + 12));
    u64 page_off = u64(base.load32(ie + 4));
    u64 lsda_off = u64(base.load32(ie + 8));
    u64 lsda_end = u64(base.load32(ie + 12 + 8));
    if (target < first_fn || target >= next_fn || page_off == 0) return false;
    u64 page = ui + page_off;
    u64 kind = u64(base.load32(page));
    u64 fn_start = 0;
    u64 enc = 0;
    if (kind == 2) {
        u64 eoff = u64(base.load16(page + 4));
        u64 n = u64(base.load16(page + 6));
        if (n == 0) return false;
        u64 a = 0;
        u64 b = n;
        while (a + 1 < b) {
            u64 m = (a + b) / 2;
            if (u64(base.load32(page + eoff + m * 8)) <= target) {
                a = m;
            } else {
                b = m;
            }
        }
        fn_start = u64(base.load32(page + eoff + a * 8));
        enc = u64(base.load32(page + eoff + a * 8 + 4));
    } else if (kind == 3) {
        u64 eoff = u64(base.load16(page + 4));
        u64 n = u64(base.load16(page + 6));
        u64 encs_off = u64(base.load16(page + 8));
        if (n == 0) return false;
        u64 a = 0;
        u64 b = n;
        while (a + 1 < b) {
            u64 m = (a + b) / 2;
            if (first_fn + (u64(base.load32(page + eoff + m * 4)) & 0x00ffffff) <= target) {
                a = m;
            } else {
                b = m;
            }
        }
        u64 e = u64(base.load32(page + eoff + a * 4));
        fn_start = first_fn + (e & 0x00ffffff);
        u64 ei = e >> 24;
        if (ei < common_n) {
            enc = u64(base.load32(ui + common_off + ei * 4));
        } else {
            enc = u64(base.load32(page + encs_off + (ei - common_n) * 4));
        }
    } else {
        return false;
    }
    base.store64(fr, header + fn_start);
    base.store64(fr + 8, 0);
    base.store64(fr + 16, 0);
    base.store64(fr + 32, enc);
    base.store64(fr + 48, header);
    // The LSDA: the index entry's range of the LSDA array, searched for the
    // function's start.
    if ((enc & 0x40000000) != 0) {
        for (u64 k = lsda_off; k < lsda_end; k = k + 8) {
            if (u64(base.load32(ui + k)) == fn_start) {
                base.store64(fr + 8, header + u64(base.load32(ui + k + 4)));
                break;
            }
        }
    }
    u64 pi = (enc >> 28) & 3;
    if (pi != 0 && pi <= pers_n) {
        u64 slot = header + u64(base.load32(ui + pers_off + (pi - 1) * 4));
        base.store64(fr + 16, base.load64(slot));
    }
    if ((enc & MODE_MASK) == MODE_DWARF) {
        u64 eh = img(i, 5);
        if (eh == 0) return false;
        base.store64(fr + 24, KIND_DWARF);
        base.store64(fr + 40, eh + (enc & 0x00ffffff));
        return fde_info(fr + 40, pc, fr);
    }
    base.store64(fr + 24, KIND_COMPACT);
    base.store64(fr + 40, 0);
    return enc != 0;
}

// A CIE's fields: code alignment, data alignment, return-address column,
// FDE pointer encoding, LSDA encoding, personality, initial instructions
// and their end, whether the augmentation has 'z'.
struct Cie {
    u64 code_align;
    u64 data_align;
    u64 ra;
    u8 fde_enc;
    u8 lsda_enc;
    u64 personality;
    u64 insns;
    u64 end;
    bool aug_z;
}

@overflow(wrap) bool parse_cie(u64 cie, Cie& out) {
    u64 len = u64(base.load32(cie));
    if (len == 0 || len == 0xffffffff) return false;
    out->end = cie + 4 + len;
    if (base.load32(cie + 4) != 0) return false;
    Cur c = Cur{.p = cie + 9};
    u64 aug = c.p;
    while (base.load8(c.p) != 0) c.p = c.p + 1;
    c.p = c.p + 1;
    if (base.load8(aug) == 'e' && base.load8(aug + 1) == 'h') c.p = c.p + 8;
    out->code_align = uleb(&mut c);
    out->data_align = sleb(&mut c);
    u8 version = base.load8(cie + 8);
    if (version == 1) {
        out->ra = u64(base.load8(c.p));
        c.p = c.p + 1;
    } else {
        out->ra = uleb(&mut c);
    }
    out->fde_enc = 0;
    out->lsda_enc = OMIT;
    out->personality = 0;
    out->aug_z = false;
    u64 a = aug;
    if (base.load8(a) == 'z') {
        out->aug_z = true;
        u64 alen = uleb(&mut c);
        u64 after = c.p + alen;
        a = a + 1;
        while (base.load8(a) != 0) {
            u8 ch = base.load8(a);
            if (ch == 'R') {
                out->fde_enc = base.load8(c.p);
                c.p = c.p + 1;
            } else if (ch == 'L') {
                out->lsda_enc = base.load8(c.p);
                c.p = c.p + 1;
            } else if (ch == 'P') {
                u8 pe = base.load8(c.p);
                c.p = c.p + 1;
                out->personality = read_enc(&mut c, pe, 0);
            } else if (ch == 'S' || ch == 'B') {
            } else {
                break;
            }
            a = a + 1;
        }
        c.p = after;
    }
    out->insns = c.p;
    return true;
}

// Fills the frame record fr from the FDE whose address is at fde_cell, for
// pc: function start, LSDA, personality, kind. False when pc is outside it.
@overflow(wrap) bool fde_info(u64 fde_cell, u64 pc, u64 fr) {
    u64 fde = base.load64(fde_cell);
    u64 len = u64(base.load32(fde));
    if (len == 0 || len == 0xffffffff) return false;
    u64 cie_ptr = u64(base.load32(fde + 4));
    if (cie_ptr == 0) return false;
    Cie cie = Cie{.code_align = 0, .data_align = 0, .ra = 16, .fde_enc = 0, .lsda_enc = OMIT, .personality = 0,
                  .insns = 0, .end = 0, .aug_z = false};
    if (!parse_cie(fde + 4 - cie_ptr, &mut cie)) return false;
    Cur c = Cur{.p = fde + 8};
    u64 start = read_enc(&mut c, cie.fde_enc, 0);
    u64 range = read_enc(&mut c, cie.fde_enc & 0x0f, 0);
    if (pc < start || pc >= start + range) return false;
    u64 lsda = 0;
    if (cie.aug_z) {
        u64 alen = uleb(&mut c);
        u64 after = c.p + alen;
        if (cie.lsda_enc != OMIT && alen > 0) lsda = read_enc(&mut c, cie.lsda_enc, 0);
        c.p = after;
    }
    base.store64(fr, start);
    base.store64(fr + 8, lsda);
    base.store64(fr + 16, cie.personality);
    base.store64(fr + 24, KIND_DWARF);
    return true;
}

// A linear search of an __eh_frame section for pc's FDE.
@overflow(wrap) bool eh_scan(u64 eh, u64 size, u64 pc, u64 fr) {
    u64 p = eh;
    while (p + 8 <= eh + size) {
        u64 len = u64(base.load32(p));
        if (len == 0 || len == 0xffffffff) return false;
        if (base.load32(p + 4) != 0) {
            base.store64(fr + 40, p);
            if (fde_info(fr + 40, pc, fr)) return true;
        }
        p = p + 4 + len;
    }
    return false;
}

// Host code: glibc's _dl_find_object gives the object's .eh_frame_hdr.
@overflow(wrap) bool host_lookup(u64 pc, u64 fr) {
    u64[12] res = {};
    c_int r = 0;
    unsafe { r = _dl_find_object(pc, u64(addr(&mut res))); }
    if (r != 0) return false;
    u64 hdr = 0;
    unsafe { hdr = res[4]; }
    if (hdr == 0 || base.load8(hdr) != 1) return false;
    u8 ptr_enc = base.load8(hdr + 1);
    u8 count_enc = base.load8(hdr + 2);
    u8 table_enc = base.load8(hdr + 3);
    Cur c = Cur{.p = hdr + 4};
    u64 eh = read_enc(&mut c, ptr_enc, hdr);
    u64 n = read_enc(&mut c, count_enc, hdr);
    if (table_enc != 0x3b || n == 0) return false;
    u64 table = c.p;
    // Entries of two sdata4 values, relative to hdr, sorted by location.
    u64 lo = 0;
    u64 hi = n;
    if (hdr + sx32(u64(base.load32(table))) > pc) return false;
    while (lo + 1 < hi) {
        u64 mid = (lo + hi) / 2;
        if (hdr + sx32(u64(base.load32(table + mid * 8))) <= pc) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    base.store64(fr + 40, hdr + sx32(u64(base.load32(table + lo * 8 + 4))));
    if (eh == 0) return false;
    return fde_info(fr + 40, pc, fr);
}

// Finds the description of the code at pc (a return address minus 1).
bool lookup(u64 pc, u64 fr) {
    u64 n = 0;
    unsafe { n = NIMAGES; }
    for (u64 i = 0; i < n; i++) {
        if (pc >= img(i, 0) && pc < img(i, 1)) {
            if (img(i, 3) != 0 && compact_lookup(i, pc, fr)) return true;
            if (img(i, 5) != 0) {
                base.store64(fr + 24, KIND_DWARF);
                return eh_scan(img(i, 5), img(i, 6), pc, fr);
            }
            return false;
        }
    }
    return host_lookup(pc, fr);
}

// ---- stepping: from a frame's registers to its caller's ----------------------------------

// Compact encodings.
@overflow(wrap) bool step_compact(u64 regs, u64 fr) {
    u64 enc = base.load64(fr + 32);
    u64 mode = enc & MODE_MASK;
    if (mode == MODE_RBP) {
        u64 rbp = base.load64(regs + 6 * 8);
        u64 off = (enc >> 16) & 0xff;
        u64 saved = rbp - off * 8;
        u64 rl = enc & 0x7fff;
        for (u64 i = 0; i < 5; i++) {
            u64 r = rl & 7;
            if (r != 0) {
                u64 v = base.load64(saved);
                if (!set_compact(regs, r, v)) return false;
            }
            saved = saved + 8;
            rl = rl >> 3;
        }
        base.store64(regs + RA * 8, base.load64(rbp + 8));
        base.store64(regs + RSP * 8, rbp + 16);
        base.store64(regs + 6 * 8, base.load64(rbp));
        return true;
    }
    if (mode == MODE_IMMD || mode == MODE_IND) {
        u64 rsp = base.load64(regs + RSP * 8);
        u64 size = ((enc >> 16) & 0xff) * 8;
        if (mode == MODE_IND) {
            u64 at = base.load64(fr) + ((enc >> 16) & 0xff);
            size = u64(base.load32(at)) + ((enc >> 13) & 7) * 8;
        }
        u64 count = (enc >> 10) & 7;
        u64 perm = enc & 0x3ff;
        u64[6] p = {};
        unsafe {
            if (count == 6 || count == 5) {
                p[0] = perm / 120;
                perm = perm - p[0] * 120;
                p[1] = perm / 24;
                perm = perm - p[1] * 24;
                p[2] = perm / 6;
                perm = perm - p[2] * 6;
                p[3] = perm / 2;
                perm = perm - p[3] * 2;
                p[4] = perm;
            } else if (count == 4) {
                p[0] = perm / 60;
                perm = perm - p[0] * 60;
                p[1] = perm / 12;
                perm = perm - p[1] * 12;
                p[2] = perm / 3;
                perm = perm - p[2] * 3;
                p[3] = perm;
            } else if (count == 3) {
                p[0] = perm / 20;
                perm = perm - p[0] * 20;
                p[1] = perm / 4;
                perm = perm - p[1] * 4;
                p[2] = perm;
            } else if (count == 2) {
                p[0] = perm / 5;
                perm = perm - p[0] * 5;
                p[1] = perm;
            } else if (count == 1) {
                p[0] = perm;
            }
            // Each permutation digit indexes the registers not yet used.
            bool[7] used = {};
            u64 saved = rsp + size - 8 - 8 * count;
            for (u64 i = 0; i < count; i++) {
                u64 seen = 0;
                u64 reg = 0;
                for (u64 u = 1; u < 7; u++) {
                    if (!used[usize(u)]) {
                        if (seen == p[usize(i)]) {
                            reg = u;
                            used[usize(u)] = true;
                            break;
                        }
                        seen++;
                    }
                }
                if (reg == 0) return false;
                if (!set_compact(regs, reg, base.load64(saved))) return false;
                saved = saved + 8;
            }
        }
        base.store64(regs + RA * 8, base.load64(rsp + size - 8));
        base.store64(regs + RSP * 8, rsp + size);
        return true;
    }
    return false;
}
// Compact register numbers: 1 rbx, 2 r12, 3 r13, 4 r14, 5 r15, 6 rbp.
bool set_compact(u64 regs, u64 r, u64 v) {
    u64 d = 0;
    if (r == 1) {
        d = 3;
    } else if (r == 6) {
        d = 6;
    } else if (r >= 2 && r <= 5) {
        d = r + 10;
    } else {
        return false;
    }
    base.store64(regs + d * 8, v);
    return true;
}

// DWARF call-frame information. A rule set is 36 words: the CFA's
// register and offset, then each register's rule kind and value.
constexpr u64 RULES = 36;
constexpr u64 R_SAME = 0;
constexpr u64 R_OFFSET = 1;
constexpr u64 R_VAL_OFFSET = 2;
constexpr u64 R_REGISTER = 3;
constexpr u64 R_UNDEFINED = 4;
constexpr u64 MAX_STATES = 8;

void set_rule(u64 st, u64 r, u64 kind, u64 v) {
    if (r >= NREGS) return;
    base.store64(st + (2 + r) * 8, kind);
    base.store64(st + (19 + r) * 8, v);
}

// Runs the instructions [p, end) for code starting at loc until pc is
// passed. init is the CIE's state (for restore), stack MAX_STATES saved
// states. False for what is not supported (expressions).
@overflow(wrap) bool run_cfa(u64 p0, u64 end, u64 loc0, u64 pc, const Cie& cie, u64 st, u64 init, u64 stack) {
    Cur c = Cur{.p = p0};
    u64 loc = loc0;
    u64 depth = 0;
    while (c.p < end) {
        u8 op = base.load8(c.p);
        c.p = c.p + 1;
        u8 hi = op & 0xc0;
        u64 low = u64(op & 0x3f);
        if (hi == 0x40) {
            loc = loc + low * cie->code_align;
            if (loc > pc) return true;
            continue;
        }
        if (hi == 0x80) {
            set_rule(st, low, R_OFFSET, uleb(&mut c) * cie->data_align);
            continue;
        }
        if (hi == 0xc0) {
            if (low < NREGS) {
                base.store64(st + (2 + low) * 8, base.load64(init + (2 + low) * 8));
                base.store64(st + (19 + low) * 8, base.load64(init + (19 + low) * 8));
            }
            continue;
        }
        if (op == 0x00) {
        } else if (op == 0x01) {
            loc = read_enc(&mut c, cie->fde_enc, 0);
            if (loc > pc) return true;
        } else if (op == 0x02) {
            loc = loc + u64(base.load8(c.p)) * cie->code_align;
            c.p = c.p + 1;
            if (loc > pc) return true;
        } else if (op == 0x03) {
            loc = loc + u64(base.load16(c.p)) * cie->code_align;
            c.p = c.p + 2;
            if (loc > pc) return true;
        } else if (op == 0x04) {
            loc = loc + u64(base.load32(c.p)) * cie->code_align;
            c.p = c.p + 4;
            if (loc > pc) return true;
        } else if (op == 0x05) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_OFFSET, uleb(&mut c) * cie->data_align);
        } else if (op == 0x06) {
            u64 r = uleb(&mut c);
            if (r < NREGS) {
                base.store64(st + (2 + r) * 8, base.load64(init + (2 + r) * 8));
                base.store64(st + (19 + r) * 8, base.load64(init + (19 + r) * 8));
            }
        } else if (op == 0x07) {
            set_rule(st, uleb(&mut c), R_UNDEFINED, 0);
        } else if (op == 0x08) {
            set_rule(st, uleb(&mut c), R_SAME, 0);
        } else if (op == 0x09) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_REGISTER, uleb(&mut c));
        } else if (op == 0x0a) {
            if (depth >= MAX_STATES) return false;
            base.copy(stack + depth * RULES * 8, st, usize(RULES * 8));
            depth++;
        } else if (op == 0x0b) {
            if (depth == 0) return false;
            depth--;
            // The CFA stays as it is (DWARF 5, 6.4.2.4).
            u64 cr = base.load64(st);
            u64 co = base.load64(st + 8);
            base.copy(st, stack + depth * RULES * 8, usize(RULES * 8));
            base.store64(st, cr);
            base.store64(st + 8, co);
        } else if (op == 0x0c) {
            base.store64(st, uleb(&mut c));
            base.store64(st + 8, uleb(&mut c));
        } else if (op == 0x0d) {
            base.store64(st, uleb(&mut c));
        } else if (op == 0x0e) {
            base.store64(st + 8, uleb(&mut c));
        } else if (op == 0x11) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_OFFSET, sleb(&mut c) * cie->data_align);
        } else if (op == 0x12) {
            base.store64(st, uleb(&mut c));
            base.store64(st + 8, sleb(&mut c) * cie->data_align);
        } else if (op == 0x13) {
            base.store64(st + 8, sleb(&mut c) * cie->data_align);
        } else if (op == 0x14) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_VAL_OFFSET, uleb(&mut c) * cie->data_align);
        } else if (op == 0x15) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_VAL_OFFSET, sleb(&mut c) * cie->data_align);
        } else if (op == 0x2e) {
            u64 ignored = uleb(&mut c);
        } else if (op == 0x2f) {
            u64 r = uleb(&mut c);
            set_rule(st, r, R_OFFSET, 0 - uleb(&mut c) * cie->data_align);
        } else {
            // DW_CFA_def_cfa_expression, expression, val_expression and
            // the rest: not needed by the code Quasar meets.
            return false;
        }
    }
    return true;
}

@overflow(wrap) bool step_dwarf(u64 regs, u64 fr, u64 pc) {
    u64 fde = base.load64(fr + 40);
    Cie cie = Cie{.code_align = 0, .data_align = 0, .ra = 16, .fde_enc = 0, .lsda_enc = OMIT, .personality = 0,
                  .insns = 0, .end = 0, .aug_z = false};
    if (!parse_cie(fde + 4 - u64(base.load32(fde + 4)), &mut cie)) return false;
    if (cie.ra >= NREGS) return false;
    Cur c = Cur{.p = fde + 8};
    u64 start = read_enc(&mut c, cie.fde_enc, 0);
    u64 range = read_enc(&mut c, cie.fde_enc & 0x0f, 0);
    if (cie.aug_z) {
        u64 alen = uleb(&mut c);
        c.p = c.p + alen;
    }
    u64 fde_end = fde + 4 + u64(base.load32(fde));
    u64[36] init = {};
    u64[36] st = {};
    u64[288] stack = {};
    unsafe {
        u64 pi = u64(addr(&mut init));
        u64 ps = u64(addr(&mut st));
        u64 pk = u64(addr(&mut stack));
        if (!run_cfa(cie.insns, cie.end, start, pc, &cie, pi, pi, pk)) return false;
        base.copy(ps, pi, usize(RULES * 8));
        if (!run_cfa(c.p, fde_end, start, pc, &cie, ps, pi, pk)) return false;
        u64 cfa_reg = st[0];
        if (cfa_reg >= NREGS) return false;
        u64 cfa = base.load64(regs + cfa_reg * 8) + st[1];
        u64[17] out = {};
        for (u64 r = 0; r < NREGS; r++) {
            u64 kind = st[usize(2 + r)];
            u64 v = st[usize(19 + r)];
            u64 now = base.load64(regs + r * 8);
            if (kind == R_OFFSET) {
                now = base.load64(cfa + v);
            } else if (kind == R_VAL_OFFSET) {
                now = cfa + v;
            } else if (kind == R_REGISTER) {
                if (v >= NREGS) return false;
                now = base.load64(regs + v * 8);
            } else if (kind == R_UNDEFINED) {
                now = 0;
            }
            out[usize(r)] = now;
        }
        u64 ra = out[usize(cie.ra)];
        out[usize(RSP)] = cfa;
        out[usize(RA)] = ra;
        base.copy(regs, u64(addr(&out)), usize(NREGS * 8));
    }
    return true;
}

// Moves regs from a frame to its caller's. False when the frame has no
// description or the walk cannot go on.
bool step(u64 regs, u64 fr) {
    u64 pc = base.load64(regs + RA * 8) - 1;
    if (base.load64(fr + 24) == KIND_COMPACT) return step_compact(regs, fr);
    return step_dwarf(regs, fr, pc);
}

// ---- the LSDA ---------------------------------------------------------------------------

// What a frame does with the exception: nothing, run a cleanup, or catch.
constexpr u64 A_NONE = 0;
constexpr u64 A_CLEANUP = 1;
constexpr u64 A_HANDLER = 2;
constexpr u64 A_TERMINATE = 3;

// libobjc's data: objc_ehtype_vtable (only its address matters: a @catch
// type's first word points into it) and OBJC_EHTYPE_id, the type of
// @catch (id), {vtable + 16, "id", 0}.
static u64[4] EHTYPE_VTABLE = {};
static u64[3] EHTYPE_ID = {};
static u8[3] ID_NAME = {'i', 'd', 0};
public u64 ehtype_vtable() { unsafe { return u64(addr(&EHTYPE_VTABLE)); } }
public u64 ehtype_id() {
    unsafe {
        if (EHTYPE_ID[0] == 0) {
            EHTYPE_ID[0] = u64(addr(&EHTYPE_VTABLE)) + 16;
            EHTYPE_ID[1] = u64(addr(&ID_NAME));
        }
        return u64(addr(&EHTYPE_ID));
    }
}

// ___objc_personality_v0. Quasar's unwinder reads the LSDA of a frame
// with this personality itself and never calls it; something else that
// calls it is told to go on unwinding (_URC_CONTINUE_UNWIND).
public extern "C" i32 quasar_objc_personality(i32 version, i32 actions, u64 cls, u64 exception, u64 context) { return 8; }

// Whether the @catch type at ti takes object o: id (OBJC_EHTYPE_id), a
// catch-all (0), or a class o is a kind of ({vtable, name, class}).
bool catches(u64 ti, u64 o) {
    if (ti == 0) return true;
    if (ti == ehtype_id()) return true;
    u64 cls = base.load64(ti + 16);
    if (cls == 0 || o == 0) return false;
    u64 k = classes.isa(o);
    u32 guard = 0;
    while (k != 0 && guard < 256) {
        if (k == cls) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}

// Reads frame fr's LSDA for pc (a return address): the action, the landing
// pad (out[0]) and the handler's selector (out[1]). With search, cleanups
// do not count and a handler is looked for; without, a cleanup or the
// handler of phase 1 (when this is its frame) lands.
@overflow(wrap) u64 scan_lsda(u64 fr, u64 pc, u64 o, u64 out) {
    u64 lsda = base.load64(fr + 8);
    u64 fstart = base.load64(fr);
    if (lsda == 0) return A_NONE;
    Cur c = Cur{.p = lsda};
    u8 lp_enc = base.load8(c.p);
    c.p = c.p + 1;
    u64 lpstart = fstart;
    if (lp_enc != OMIT) lpstart = read_enc(&mut c, lp_enc, 0);
    u8 tt_enc = base.load8(c.p);
    c.p = c.p + 1;
    u64 ttbase = 0;
    if (tt_enc != OMIT) {
        u64 off = uleb(&mut c);
        ttbase = c.p + off;
    }
    u8 cs_enc = base.load8(c.p);
    c.p = c.p + 1;
    u64 cs_len = uleb(&mut c);
    u64 cs_end = c.p + cs_len;
    u64 actions = cs_end;
    u64 ip = pc - 1 - fstart;
    while (c.p < cs_end) {
        u64 start = read_enc(&mut c, cs_enc, 0);
        u64 len = read_enc(&mut c, cs_enc, 0);
        u64 lp = read_enc(&mut c, cs_enc, 0);
        u64 action = uleb(&mut c);
        if (ip < start) break;
        if (ip >= start + len) continue;
        if (lp == 0) return A_NONE;
        base.store64(out, lpstart + lp);
        base.store64(out + 8, 0);
        if (action == 0) return A_CLEANUP;
        u64 ap = actions + action - 1;
        bool cleanup = false;
        u32 guard = 0;
        while (guard < 1024) {
            guard++;
            Cur a = Cur{.p = ap};
            u64 filter = sleb(&mut a);
            u64 disp_at = a.p;
            u64 disp = sleb(&mut a);
            if (filter == 0) {
                cleanup = true;
            } else if ((filter & 0x8000000000000000) == 0) {
                if (tt_enc == OMIT) return A_TERMINATE;
                Cur t = Cur{.p = ttbase - filter * enc_size(tt_enc)};
                u64 ti = read_enc(&mut t, tt_enc, 0);
                if (catches(ti, o)) {
                    base.store64(out + 8, filter);
                    return A_HANDLER;
                }
            }
            if (disp == 0) break;
            ap = disp_at + disp;
        }
        return cleanup ? A_CLEANUP : A_NONE;
    }
    // No call-site entry: the call may not throw (std::terminate's case).
    return A_TERMINATE;
}

// ---- throwing ---------------------------------------------------------------------------
//
// An exception record (allocated, 4 words): the object (not retained:
// like macOS, the runtime does not own the thrown object), the
// handler frame's stack pointer from phase 1, the handler's landing pad
// and selector.

constexpr u64 REC_SIZE = 32;

static u64 UNCAUGHT = 0;
// What prints an uncaught exception before the stop (Foundation's: it
// returns 0 when the object is not an NSException).
public void set_uncaught(u64 f) { unsafe { UNCAUGHT = f; } }

void uncaught(u64 o) {
    u64 f = 0;
    unsafe { f = UNCAUGHT; }
    if (f != 0 && o != 0 && base.call1(f, o) != 0) {
        unsafe { abort(); }
    }
    str name = o != 0 && classes.is_class(classes.isa(o)) ? classes.name(classes.isa(o)) : "?";
    io.eprintln("*** Terminating app due to uncaught exception of class '{}'", name);
    unsafe { abort(); }
}

bool ours(u64 fr) {
    u64 p = base.load64(fr + 16);
    return p != 0 && p == base.fn_addr(quasar_objc_personality);
}

// Phase 1 from the context ctx: the handler's stack pointer, or 0.
u64 search(u64 ctx, u64 o, u64 rec) {
    u64[17] regs = {};
    u64[8] fr = {};
    u64[2] out = {};
    unsafe {
        u64 pr = u64(addr(&mut regs));
        u64 pf = u64(addr(&mut fr));
        u64 po = u64(addr(&mut out));
        base.copy(pr, ctx, usize(NREGS * 8));
        u32 guard = 0;
        while (guard < 100000) {
            guard++;
            u64 ra = regs[usize(RA)];
            if (ra == 0) return 0;
            for (u64 k = 0; k < 8; k++) fr[usize(k)] = 0;
            if (!lookup(ra - 1, pf)) return 0;
            if (ours(pf)) {
                u64 a = scan_lsda(pf, ra, o, po);
                if (a == A_HANDLER) {
                    base.store64(rec + 8, regs[usize(RSP)]);
                    base.store64(rec + 16, out[0]);
                    base.store64(rec + 24, out[1]);
                    return regs[usize(RSP)];
                }
                if (a == A_TERMINATE) return 0;
            }
            if (!step(pr, pf)) return 0;
        }
    }
    return 0;
}

// Phase 2 from ctx: lands in the first cleanup, or in the handler.
void cleanup(u64 ctx, u64 rec) {
    u64 o = base.load64(rec);
    u64 target = base.load64(rec + 8);
    u64[17] regs = {};
    u64[8] fr = {};
    u64[2] out = {};
    unsafe {
        u64 pr = u64(addr(&mut regs));
        u64 pf = u64(addr(&mut fr));
        u64 po = u64(addr(&mut out));
        base.copy(pr, ctx, usize(NREGS * 8));
        u32 guard = 0;
        while (guard < 100000) {
            guard++;
            u64 ra = regs[usize(RA)];
            if (ra == 0) break;
            for (u64 k = 0; k < 8; k++) fr[usize(k)] = 0;
            if (!lookup(ra - 1, pf)) break;
            if (regs[usize(RSP)] == target) {
                regs[0] = rec;
                regs[1] = base.load64(rec + 24);
                regs[usize(RA)] = base.load64(rec + 16);
                jump(pr);
            }
            if (ours(pf)) {
                u64 a = scan_lsda(pf, ra, o, po);
                if (a == A_CLEANUP || a == A_HANDLER) {
                    regs[0] = rec;
                    regs[1] = 0;
                    regs[usize(RA)] = out[0];
                    jump(pr);
                }
            }
            if (!step(pr, pf)) break;
        }
    }
    // The handler phase 1 found was not reached again: stop as uncaught.
    uncaught(o);
}

// objc_exception_throw(o), with ctx the thrower's context.
// The record holds a reference to the object until the @catch that
// handles it ends (objc_end_catch).
public extern "C" void quasar_uw_throw(u64 o, u64 ctx) {
    u64 rec = base.mem_zalloc(usize(REC_SIZE));
    if (o != 0) object.retain(o);
    base.store64(rec, o);
    if (search(ctx, o, rec) == 0) uncaught(o);
    cleanup(ctx, rec);
}

// _Unwind_Resume(rec): a cleanup is done; phase 2 goes on from its caller.
public extern "C" void quasar_uw_resume(u64 rec, u64 ctx) {
    if (rec == 0) {
        io.eprintln("quasar: _Unwind_Resume without an exception");
        unsafe { abort(); }
    }
    cleanup(ctx, rec);
}

// ---- catching ---------------------------------------------------------------------------
//
// The exceptions being handled on this thread, innermost first: records
// linked through a small per-thread stack.

constexpr u64 MAX_CAUGHT = 64;
@thread_local static u64[64] CAUGHT = {};
@thread_local static u64 NCAUGHT = 0;

// objc_begin_catch(rec): the object.
public extern "C" u64 quasar_objc_begin_catch(u64 rec) {
    if (rec == 0) return 0;
    unsafe {
        if (NCAUGHT < MAX_CAUGHT) CAUGHT[usize(NCAUGHT)] = rec;
        NCAUGHT = NCAUGHT + 1;
    }
    return base.load64(rec);
}

// objc_end_catch: the innermost exception is done with; its record's
// reference to the object goes.
public extern "C" void quasar_objc_end_catch() {
    u64 rec = 0;
    unsafe {
        if (NCAUGHT == 0) return;
        NCAUGHT = NCAUGHT - 1;
        if (NCAUGHT < MAX_CAUGHT) rec = CAUGHT[usize(NCAUGHT)];
    }
    if (rec == 0) return;
    u64 o = base.load64(rec);
    base.mem_free(rec);
    if (o != 0) object.release(o);
}

// objc_exception_rethrow: @throw; inside a @catch throws the exception
// being handled again (a new record; the @catch's end releases the old).
public extern "C" void quasar_uw_rethrow(u64 unused, u64 ctx) {
    u64 o = 0;
    unsafe {
        if (NCAUGHT > 0 && NCAUGHT <= MAX_CAUGHT) o = base.load64(CAUGHT[usize(NCAUGHT - 1)]);
    }
    if (o == 0) {
        io.eprintln("quasar: objc_exception_rethrow outside a @catch");
        unsafe { abort(); }
    }
    quasar_uw_throw(o, ctx);
}

// objc_terminate: an exception reached code that may not throw.
public extern "C" void quasar_objc_terminate() {
    u64 o = 0;
    unsafe {
        if (NCAUGHT > 0 && NCAUGHT <= MAX_CAUGHT) o = base.load64(CAUGHT[usize(NCAUGHT - 1)]);
    }
    if (o != 0) uncaught(o);
    io.eprintln("*** Terminating app (objc_terminate)");
    unsafe { abort(); }
}

// ---- for the unit tests (tests/unit/test_objcrt.nc) -----------------------------------

public u64 test_uleb(u64 p) {
    Cur c = Cur{.p = p};
    return uleb(&mut c);
}
public u64 test_sleb(u64 p) {
    Cur c = Cur{.p = p};
    return sleb(&mut c);
}
public u64 test_read_enc(u64 p, u8 enc, u64 datarel) {
    Cur c = Cur{.p = p};
    return read_enc(&mut c, enc, datarel);
}
// One compact step of regs for encoding enc of a function at start.
public bool test_step_compact(u64 regs, u64 enc, u64 start) {
    u64[8] fr = {};
    unsafe {
        fr[0] = start;
        fr[3] = KIND_COMPACT;
        fr[4] = enc;
        return step_compact(regs, u64(addr(&mut fr)));
    }
}
// One DWARF step of regs at pc with the FDE at fde.
public bool test_step_dwarf(u64 regs, u64 fde, u64 pc) {
    u64[8] fr = {};
    unsafe {
        fr[3] = KIND_DWARF;
        fr[5] = fde;
        return step_dwarf(regs, u64(addr(&mut fr)), pc);
    }
}
// The start of the host function containing pc, from .eh_frame (0: none).
public u64 test_host_start(u64 pc) {
    u64[8] fr = {};
    unsafe {
        if (!host_lookup(pc, u64(addr(&mut fr)))) return 0;
        return fr[0];
    }
}
