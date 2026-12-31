// emulator.cocoa.fontmanager: NSFontManager's conversions, and NSStatusBar
// refused by name (docs/REAL_APPLICATIONS.md RD-10, R4c), after Apple's
// documentation of the classes.
//
// NSFontManager: +sharedFontManager (one per process; -init gives it too,
// as Apple says programs should obtain the font manager only that way)
// and -convertFont:toSize: (the font with the same descriptor at the new
// size, through +[NSFont fontWithDescriptor:size:]; nil for nil). The
// font panel, the Font menu's actions and trait conversions are not
// provided (planned with a font panel).
//
// NSStatusBar: Quasar has no menu-bar extras, so +systemStatusBar stops
// the program with its name (status 5): a program's status item cannot be
// shown, and pretending one is shown would leave it unreachable.
@mode(controlled) module emulator.cocoa.fontmanager;
import std.io;
import emulator.libraries.cf.base;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.cocoa.textkit;

extern "C" { void exit(i32 status); }

static u64[2] CLS = {};
static u64 SHARED = 0;

public extern "C" u64 quasar_NSFontManager_shared(u64 c, u64 cmd) {
    unsafe {
        if (SHARED == 0) SHARED = nsobject.create(CLS[0], 0);
        return SHARED;
    }
}
public extern "C" u64 quasar_NSFontManager_init(u64 m, u64 cmd) {
    u64 s = quasar_NSFontManager_shared(0, cmd);
    if (m != s) {
        nsobject.dispose(m);
        return fbase.retain(s);
    }
    return m;
}
public extern "C" u64 quasar_NSFontManager_convertFontToSize(u64 m, u64 cmd, u64 font, f64 size) {
    if (font == 0) return 0;
    u64 d = dispatch.send0(font, fbase.sel("fontDescriptor"));
    if (d == 0) return font;
    u64 r = textkit.quasar_NSFont_fontWithDescriptorSize(textkit.font_class(), cmd, d, size);
    return r != 0 ? r : font;
}

public extern "C" u64 quasar_NSStatusBar_systemStatusBar(u64 c, u64 cmd) {
    io.eprintln("quasar: +[NSStatusBar systemStatusBar] was sent; Quasar has no menu-bar extras, so status items cannot be shown (docs/REAL_APPLICATIONS.md RD-10)");
    unsafe { exit(5); }
    return 0;
}

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSFontManager";
        case 1: return "_OBJC_CLASS_$_NSStatusBar";
        case 2: return "_OBJC_METACLASS_$_NSFontManager";
        case 3: return "_OBJC_METACLASS_$_NSStatusBar";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i < 2) return CLS[usize(i)];
        if (i < COUNT) {
            u64 c = CLS[usize(i - 2)];
            return c == 0 ? 0 : classes.isa(c);
        }
    }
    return 0;
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}
public bool is_data(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 fm = fbase.define("NSFontManager", root, 0, 8);
    u64 sb = fbase.define("NSStatusBar", root, 0, 8);
    unsafe {
        CLS[0] = fm;
        CLS[1] = sb;
    }
    fbase.cm(fm, "sharedFontManager", "@16@0:8", base.fn_addr(quasar_NSFontManager_shared));
    fbase.im(fm, "init", "@16@0:8", base.fn_addr(quasar_NSFontManager_init));
    fbase.im(fm, "convertFont:toSize:", "@32@0:8@16d24", base.fn_addr(quasar_NSFontManager_convertFontToSize));
    fbase.cm(sb, "systemStatusBar", "@16@0:8", base.fn_addr(quasar_NSStatusBar_systemStatusBar));
}
