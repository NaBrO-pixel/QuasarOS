// emulator.cocoa.nibviews: AppKit's classes decoded from nibs
// (docs/APPKIT.md A9c2, AD-13; the keys and their meaning are in
// docs/NIBS.md §9, learned from the studied nibs and their .xib files).
//
// Each class's -initWithCoder: reads its keys with the coder's keyed
// messages, so it decodes from any keyed coder; a value Quasar cannot read
// (flag bits the studied nibs do not show, a colour space they do not
// use) fails a nib's decoding (nibcoder.coder_fail) and is left out with
// other coders. A program's subclass that calls [super initWithCoder:]
// gets the same.
//
// - NSView: the frame (NSFrame, or NSFrameSize at the origin), NSvFlags
//   (the autoresizing mask in bits 0–5, autoresizesSubviews 0x100, the
//   focus ring type in bits 12–13, hidden 0x80000000), the subviews (added
//   in order), the next key view, the constraints, translatesAutoresizing-
//   MaskIntoConstraints (NSDoNotTranslateAutoresizingMask), the content
//   priorities ("{horizontal, vertical}"), clipsToBounds, wantsLayer
//   (NSViewIsLayerTreeHost). As Apple's documentation says of decoded
//   views, -initWithFrame: is not sent.
// - NSCustomView entries: an object of NSClassName (a view class) made
//   with -initWithFrame:, as the Resource Programming Guide describes
//   custom views, then given the view keys above.
// - NSColor: catalog colours (NSColorSpace 6: the system colour named
//   NSColorName, or the fallback colour the nib carries when Quasar has
//   no colour of that name), calibrated RGB (1: NSRGB) and white (3:
//   NSWhite), the components as text; the ICC profile of a custom colour
//   space is not applied (Quasar draws in sRGB, AD-2).
// - NSFont: NSName and NSSize through fontWithName:size: (AD-6's name
//   mapping); a font Quasar cannot find is logged and the system font of
//   that size used.
// - NSCustomResource entries: NSImage's imageNamed: with NSResourceName;
//   an image the application does not have is logged and nil, as
//   imageNamed: answers.
@mode(controlled) module emulator.cocoa.nibviews;
import emulator.cocoa.layout;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.core.log;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fgeometry;
import emulator.objc.nsobject;

extern "C" { f64 strtod(const i8* s, i8** end); }

u64 sel(str s) { return fbase.sel(s); }

// ---- the coder's messages, by key ------------------------------------------------------------

public u64 cf_key(str k) { return string.from_str(k); }
public u64 obj(u64 c, str k) {
    u64 kk = cf_key(k);
    u64 r = dispatch.send1(c, sel("decodeObjectForKey:"), kk);
    object.release(kk);
    return r;
}
// Asks for key k and does not apply it (a key read and not applied, or
// one another object applies).
public void skip(u64 c, str k) { bool ignored = has(c, k); }
public bool has(u64 c, str k) {
    u64 kk = cf_key(k);
    bool r = (dispatch.send1(c, sel("containsValueForKey:"), kk) & 0xff) != 0;
    object.release(kk);
    return r;
}
public i64 int64(u64 c, str k) {
    u64 kk = cf_key(k);
    i64 r = base.int64(dispatch.send1(c, sel("decodeInt64ForKey:"), kk));
    object.release(kk);
    return r;
}
public bool boolean(u64 c, str k) {
    u64 kk = cf_key(k);
    bool r = (dispatch.send1(c, sel("decodeBoolForKey:"), kk) & 0xff) != 0;
    object.release(kk);
    return r;
}
extern "C" f64 quasar_nibviews_stub_d(u64 o, u64 s, u64 a) { return 0.0; }
public f64 real(u64 c, str k) {
    @callconv(c) f64 fn(u64, u64, u64) f = quasar_nibviews_stub_d;
    u64 kk = cf_key(k);
    u64 sl = sel("decodeDoubleForKey:");
    f64 r = 0.0;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(c, sl);
        r = f(c, sl, kk);
    }
    object.release(kk);
    return r;
}
// A string value as geometry (0 when absent or not a string).
public geometry.Rect rect(u64 c, str k) {
    u64 s = obj(c, k);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    return fgeometry.quasar_NSRectFromString(s);
}
public geometry.Size size(u64 c, str k) {
    u64 s = obj(c, k);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Size{0.0, 0.0};
    return fgeometry.quasar_NSSizeFromString(s);
}
public geometry.Point point(u64 c, str k) {
    u64 s = obj(c, k);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Point{0.0, 0.0};
    return fgeometry.quasar_NSPointFromString(s);
}
public bool is_string(u64 v) { return v != 0 && base.type_of(v) == base.TYPE_STRING; }
public bool text_is(u64 s, str t) {
    if (!is_string(s)) return false;
    u64 x = string.from_str(t);
    bool r = string.equal(s, x);
    object.release(x);
    return r;
}
// "what <the entry's class>: rest" as a failure.
public void fail_entry(u64 c, str what) {
    u64 cn = nibcoder.entry_class_name(c);
    u64 m = string.empty_mutable();
    string.append_str(m, "class ");
    if (cn != 0) string.append(m, cn);
    string.append_str(m, ": ");
    string.append_str(m, what);
    nibcoder.coder_fail_text(c, m);
    object.release(m);
    if (cn != 0) object.release(cn);
}

extern "C" void quasar_nibviews_stub_fq(u64 o, u64 s, f32 a, i64 b) {}
public void send_float_int(u64 o, str s, f32 a, i64 b) {
    @callconv(c) void fn(u64, u64, f32, i64) f = quasar_nibviews_stub_fq;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        f(o, sl, a, b);
    }
}

// ---- NSView ----------------------------------------------------------------------------------

constexpr u64 VF_MASK = 0x3f;
constexpr u64 VF_AUTORESIZES = 0x100;
constexpr u64 VF_FOCUS = 0x3000;
constexpr u64 VF_HIDDEN = 0x80000000;

// The frame an entry gives a view.
geometry.Rect view_frame(u64 c) {
    if (has(c, "NSFrame")) return rect(c, "NSFrame");
    return geometry.Rect{geometry.Point{0.0, 0.0}, size(c, "NSFrameSize")};
}

// The classes whose views lay out their own subviews (scroll views).
static u64[8] OWN_SUBVIEWS = {};
static u32 NOWN = 0;
public void own_subviews(u64 k) {
    unsafe {
        if (NOWN >= 8 || k == 0) return;
        OWN_SUBVIEWS[usize(NOWN)] = k;
        NOWN++;
    }
}
bool owns_subviews(u64 v) {
    unsafe {
        for (u32 i = 0; i < NOWN; i++) {
            if (fbase.kind_of(v, OWN_SUBVIEWS[usize(i)])) return true;
        }
    }
    return false;
}
void add_subviews(u64 v, u64 c) {
    u64 subs = obj(c, "NSSubviews");
    if (subs != 0) {
        if (base.type_of(subs) != base.TYPE_ARRAY) {
            fail_entry(c, "NSSubviews is not an array");
            return;
        }
        for (i64 i = 0; i < array.count(subs); i++) {
            u64 s = array.value(subs, i);
            if (!fbase.kind_of(s, view.view_class())) {
                fail_entry(c, "NSSubviews holds an object that is not a view");
                return;
            }
            msg.send1(v, sel("addSubview:"), s);
        }
    }
}

// The view keys after the frame, for view v.
void view_keys(u64 v, u64 c) {
    if (has(c, "NSvFlags")) {
        u64 f = bitcast::<u64>(int64(c, "NSvFlags")) & 0xffffffff;
        u64 unknown = f & ~(VF_MASK | VF_AUTORESIZES | VF_FOCUS | VF_HIDDEN);
        if (unknown != 0) {
            fail_entry(c, "NSvFlags has bits Quasar does not read");
            return;
        }
        msg.send1(v, sel("setAutoresizingMask:"), f & VF_MASK);
        msg.send1(v, sel("setAutoresizesSubviews:"), (f & VF_AUTORESIZES) != 0 ? 1 : 0);
        msg.send1(v, sel("setFocusRingType:"), (f & VF_FOCUS) >> 12);
        if ((f & VF_HIDDEN) != 0) msg.send1(v, sel("setHidden:"), 1);
    }
    // The superview and next responder are this view's container, which is
    // being decoded and adds it (its NSSubviews).
    skip(c, "NSSuperview");
    skip(c, "NSNextResponder");
    // A view that lays out its own parts (a scroll view) takes them from
    // their own keys; its NSSubviews lists them again.
    if (owns_subviews(v)) {
        skip(c, "NSSubviews");
    } else {
        add_subviews(v, c);
        if (nibcoder.coder_failed(c)) return;
    }
    u64 next = obj(c, "NSNextKeyView");
    if (next != 0) msg.send1(v, sel("setNextKeyView:"), next);
    if (boolean(c, "NSDoNotTranslateAutoresizingMask")) msg.send1(v, sel("setTranslatesAutoresizingMaskIntoConstraints:"), 0);
    if (has(c, "NSHuggingPriority")) {
        geometry.Point p = point(c, "NSHuggingPriority");
        send_float_int(v, "setContentHuggingPriority:forOrientation:", f32(p.x), 0);
        send_float_int(v, "setContentHuggingPriority:forOrientation:", f32(p.y), 1);
    }
    if (has(c, "NSAntiCompressionPriority")) {
        geometry.Point p = point(c, "NSAntiCompressionPriority");
        send_float_int(v, "setContentCompressionResistancePriority:forOrientation:", f32(p.x), 0);
        send_float_int(v, "setContentCompressionResistancePriority:forOrientation:", f32(p.y), 1);
    }
    if (has(c, "IBNSClipsToBounds")) msg.send1(v, sel("setClipsToBounds:"), boolean(c, "IBNSClipsToBounds") ? 1 : 0);
    if (boolean(c, "NSViewIsLayerTreeHost")) msg.send1(v, sel("setWantsLayer:"), 1);
    u64 ident = obj(c, "NSReuseIdentifierKey");
    if (is_string(ident)) msg.send1(v, sel("setIdentifier:"), ident);
}

// The view's constraints, after its class's keys (a stack view's arranged
// views are its subviews only then): each an NSLayoutConstraint whose
// items are in the view's subtree, installed on the view.
void view_constraints(u64 v, u64 c) {
    if (nibcoder.coder_failed(c)) return;
    u64 cons = obj(c, "NSViewConstraints");
    if (cons == 0 || nibcoder.coder_failed(c)) return;
    if (base.type_of(cons) != base.TYPE_ARRAY) {
        fail_entry(c, "NSViewConstraints is not an array");
        return;
    }
    for (i64 i = 0; i < array.count(cons); i++) {
        u64 k = array.value(cons, i);
        if (!fbase.kind_of(k, layout.cls(0))) {
            fail_entry(c, "NSViewConstraints holds an object that is not a constraint");
            return;
        }
        u64 a = layout.quasar_NSLayoutConstraint_firstItem(k, 0);
        u64 b = layout.quasar_NSLayoutConstraint_secondItem(k, 0);
        if (view.quasar_NSView_isDescendantOf(a, 0, v) == 0 || (b != 0 && view.quasar_NSView_isDescendantOf(b, 0, v) == 0)) {
            fail_entry(c, "a constraint whose items are not in the view's subtree");
            return;
        }
    }
    if (array.count(cons) > 0) msg.send1(v, sel("addConstraints:"), cons);
}

// Quasar's view classes that decode more than the view keys: each gives
// the function that sets up its instances (its own -initWithFrame:, called
// directly so that a program's override is not run, as decoding does not
// send -initWithFrame:) and the function that reads its own keys
// (void f(u64 view, u64 coder)) after the view keys and its superclasses'.
static u64[48] VIEW_CLASSES = {};
static u64[48] VIEW_INITS = {};
static u64[48] VIEW_KEYS = {};
static u32 NVIEWS = 0;
public void register_view(u64 k, u64 init_fn, u64 keys_fn) {
    unsafe {
        if (NVIEWS >= 48 || k == 0) return;
        VIEW_CLASSES[usize(NVIEWS)] = k;
        VIEW_INITS[usize(NVIEWS)] = init_fn;
        VIEW_KEYS[usize(NVIEWS)] = keys_fn;
        NVIEWS++;
    }
}
i32 registered(u64 k) {
    unsafe {
        for (u32 i = 0; i < NVIEWS; i++) {
            if (VIEW_CLASSES[usize(i)] == k) return i32(i);
        }
    }
    return -1;
}
extern "C" void quasar_nibviews_stub_keys(u64 v, u64 c) {}
extern "C" u64 quasar_nibviews_stub_init(u64 o, u64 s, geometry.Rect r) { return 0; }
// Runs the key functions of k's registered classes, superclasses first.
void class_keys(u64 v, u64 c, u64 k, u32 depth) {
    if (k == 0 || depth > 64) return;
    class_keys(v, c, classes.superclass(k), depth + 1);
    if (nibcoder.coder_failed(c)) return;
    i32 i = registered(k);
    if (i < 0) return;
    u64 f = 0;
    unsafe { f = VIEW_KEYS[usize(i)]; }
    if (f == 0) return;
    @callconv(c) void fn(u64, u64) call = quasar_nibviews_stub_keys;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut call)) = f;
        call(v, c);
    }
}
// Sets up view v (of class k) with frame r: the nearest registered class's
// setup function, else NSView's.
u64 set_up(u64 v, u64 k, geometry.Rect r) {
    u64 x = k;
    for (u32 g = 0; x != 0 && g < 64; g++) {
        i32 i = registered(x);
        u64 f = 0;
        if (i >= 0) unsafe { f = VIEW_INITS[usize(i)]; }
        if (f != 0) {
            @callconv(c) u64 fn(u64, u64, geometry.Rect) call = quasar_nibviews_stub_init;
            unsafe {
                *ptr_from_addr::<u64>(addr(&mut call)) = f;
                return call(v, 0, r);
            }
        }
        x = classes.superclass(x);
    }
    return view.quasar_NSView_initWithFrame(v, 0, r);
}

public extern "C" u64 quasar_NSView_initWithCoder(u64 v, u64 cmd, u64 c) {
    geometry.Rect r = view_frame(c);
    u64 x = set_up(v, classes.isa(v), r);
    if (x == 0) {
        nibcoder.coder_fail(c, "a view that could not be set up");
        return 0;
    }
    view_keys(v, c);
    class_keys(v, c, classes.isa(v), 0);
    view_constraints(v, c);
    return v;
}

extern "C" u64 quasar_nibviews_stub_r(u64 o, u64 s, geometry.Rect r) { return 0; }
// NSCustomView: an object of NSClassName made with -initWithFrame:.
extern "C" u64 quasar_nib_custom_view(u64 c) {
    u64 n = obj(c, "NSClassName");
    if (!is_string(n)) {
        nibcoder.coder_fail(c, "a custom view without NSClassName");
        return 0;
    }
    buf.Buf b = buf.make();
    string.utf8(n, &mut b);
    buf.byte(&mut b, 0);
    u64 k = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    bool is_view = false;
    u64 x = k;
    for (u32 g = 0; x != 0 && g < 64 && !is_view; g++) {
        is_view = x == view.view_class();
        x = classes.superclass(x);
    }
    if (k == 0 || !is_view) {
        u64 m = string.empty_mutable();
        string.append_str(m, "class ");
        string.append(m, n);
        string.append_str(m, k == 0 ? " (a custom view) is not available" : " (a custom view) is not a view");
        nibcoder.coder_fail_text(c, m);
        object.release(m);
        return 0;
    }
    u64 a = msg.send0(k, sel("alloc"));
    geometry.Rect r = view_frame(c);
    u64 v = 0;
    @callconv(c) u64 fn(u64, u64, geometry.Rect) f = quasar_nibviews_stub_r;
    u64 sl = sel("initWithFrame:");
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(a, sl);
        v = f(a, sl, r);
    }
    if (v == 0) {
        nibcoder.coder_fail(c, "a custom view's -initWithFrame: returned nil");
        return 0;
    }
    nibcoder.hook_object(c, v);
    view_keys(v, c);
    class_keys(v, c, classes.isa(v), 0);
    view_constraints(v, c);
    return v;
}

// ---- NSColor ---------------------------------------------------------------------------------

// The numbers in a component string ("0.5 0.25 1\0"), up to four; how
// many there were.
u32 components(u64 d, f64& r0, f64& r1, f64& r2, f64& r3) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) return 0;
    buf.Buf b = buf.make();
    buf.bytes(&mut b, cfdata.bytes(d), usize(cfdata.length(d)));
    buf.byte(&mut b, 0);
    f64[4] v = {0.0, 0.0, 0.0, 0.0};
    u32 n = 0;
    u64 p = b.p;
    u64 end = b.p + u64(b.len) - 1;
    while (p < end && n < 5) {
        while (p < end && (base.load8(p) == 32 || base.load8(p) == 0)) p++;
        if (p >= end) break;
        u64 next = 0;
        f64 x = 0.0;
        unsafe { x = strtod(ptr_from_addr::<i8>(usize(p)), ptr_from_addr::<i8*>(usize(addr(&mut next)))); }
        if (next == p) {
            n = 99;
            break;
        }
        if (n < 4) v[usize(n)] = x;
        n++;
        p = next;
    }
    buf.release(&mut b);
    *r0 = v[0];
    *r1 = v[1];
    *r2 = v[2];
    *r3 = v[3];
    return n;
}

extern "C" u64 quasar_nibviews_stub_d4(u64 o, u64 s, f64 a, f64 b, f64 c, f64 d) { return 0; }
extern "C" u64 quasar_nibviews_stub_d2(u64 o, u64 s, f64 a, f64 b) { return 0; }
u64 rgb(f64 r, f64 g, f64 b, f64 a) {
    u64 k = nscolor.color_class();
    u64 sl = sel("colorWithCalibratedRed:green:blue:alpha:");
    @callconv(c) u64 fn(u64, u64, f64, f64, f64, f64) f = quasar_nibviews_stub_d4;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(k, sl);
        return f(k, sl, r, g, b, a);
    }
}
u64 white(f64 w, f64 a) {
    u64 k = nscolor.color_class();
    u64 sl = sel("colorWithCalibratedWhite:alpha:");
    @callconv(c) u64 fn(u64, u64, f64, f64) f = quasar_nibviews_stub_d2;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(k, sl);
        return f(k, sl, w, a);
    }
}

// The colour for coder c (+0, autoreleased or immortal), or 0.
u64 decode_color(u64 c) {
    i64 space = int64(c, "NSColorSpace");
    // Kept by Interface Builder alongside the components (the ICC profile,
    // the components in the custom space, the exposure); not applied.
    skip(c, "NSComponents");
    skip(c, "NSCustomColorSpace");
    skip(c, "NSLinearExposure");
    if (space == 6) {
        u64 cat = obj(c, "NSCatalogName");
        u64 name = obj(c, "NSColorName");
        bool fallback = has(c, "NSColor");
        if (text_is(cat, "System") && is_string(name)) {
            buf.Buf b = buf.make();
            string.utf8(name, &mut b);
            u64 sl = sel(buf.view(&b));
            buf.release(&mut b);
            u64 k = nscolor.color_class();
            if (dispatch.responds(k, sl) != 0) {
                u64 col = msg.send0(k, sl);
                if (col != 0 && fbase.kind_of(col, k)) return col;
            }
        }
        if (fallback) return obj(c, "NSColor");
        fail_entry(c, "a catalog colour Quasar does not have, without a fallback colour");
        return 0;
    }
    f64 a = 0.0;
    f64 b = 0.0;
    f64 g = 0.0;
    f64 r = 0.0;
    if (space == 1) {
        u32 n = components(obj(c, "NSRGB"), &mut r, &mut g, &mut b, &mut a);
        if (n != 3 && n != 4) {
            fail_entry(c, "NSRGB is not three or four numbers");
            return 0;
        }
        return rgb(r, g, b, n == 4 ? a : 1.0);
    }
    if (space == 3) {
        u32 n = components(obj(c, "NSWhite"), &mut r, &mut g, &mut b, &mut a);
        if (n != 1 && n != 2) {
            fail_entry(c, "NSWhite is not one or two numbers");
            return 0;
        }
        return white(r, n == 2 ? g : 1.0);
    }
    fail_entry(c, "a colour in a colour space Quasar does not read (NSColorSpace)");
    return 0;
}
public extern "C" u64 quasar_NSColor_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 col = decode_color(c);
    nsobject.dispose(o);
    if (col == 0) return 0;
    return fbase.retain(col);
}

// ---- NSFont ----------------------------------------------------------------------------------

extern "C" u64 quasar_nibviews_stub_od(u64 o, u64 s, u64 a, f64 b) { return 0; }
extern "C" u64 quasar_nibviews_stub_d1(u64 o, u64 s, f64 a) { return 0; }
public extern "C" u64 quasar_NSFont_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 name = obj(c, "NSName");
    f64 sz = real(c, "NSSize");
    // AppKit's own flags for the font (and, rarely, its text style and
    // width); the font is the one named, at the size given.
    skip(c, "NSfFlags");
    skip(c, "NSHasWidth");
    skip(c, "NSTextStyleDescriptor");
    if (fbase.placeholder(o)) {
        fbase.drop(o);
    } else {
        nsobject.dispose(o);
    }
    u64 k = textkit.font_class();
    u64 f = 0;
    if (is_string(name)) {
        u64 sl = sel("fontWithName:size:");
        @callconv(c) u64 fn(u64, u64, u64, f64) call = quasar_nibviews_stub_od;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut call)) = dispatch.imp_for(k, sl);
            f = call(k, sl, name, sz);
        }
    }
    if (f == 0) {
        buf.Buf b = buf.make();
        if (is_string(name)) string.utf8(name, &mut b);
        log.warn("nib: no font {}; the system font is used", buf.view(&b));
        buf.release(&mut b);
        u64 sl = sel("systemFontOfSize:");
        @callconv(c) u64 fn(u64, u64, f64) call = quasar_nibviews_stub_d1;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut call)) = dispatch.imp_for(k, sl);
            f = call(k, sl, sz);
        }
    }
    return f != 0 ? fbase.retain(f) : 0;
}

// ---- NSCustomResource ------------------------------------------------------------------------

extern "C" u64 quasar_nib_custom_resource(u64 c) {
    u64 cn = obj(c, "NSClassName");
    u64 name = obj(c, "NSResourceName");
    // Interface Builder's design-time size and configuration, the
    // namespace and catalog (the system's images are looked up by name
    // like the application's).
    skip(c, "IBDesignSize");
    skip(c, "IBDesignImageConfiguration");
    skip(c, "IBNamespaceID");
    skip(c, "NSCatalogName");
    bool template_ = boolean(c, "NSImageIsTemplate");
    if (!text_is(cn, "NSImage")) {
        nibcoder.coder_fail(c, "a resource that is not an image (NSCustomResource NSClassName)");
        return 0;
    }
    if (!is_string(name)) {
        nibcoder.coder_fail(c, "an image resource without NSResourceName");
        return 0;
    }
    u64 k = nsimage.image_class();
    u64 img = msg.send1(k, sel("imageNamed:"), name);
    if (img == 0) {
        buf.Buf b = buf.make();
        string.utf8(name, &mut b);
        log.warn("nib: no image named {}", buf.view(&b));
        buf.release(&mut b);
        return 0;
    }
    if (template_) msg.send1(img, sel("setTemplate:"), 1);
    return fbase.retain(img);
}

public void install() {
    fbase.im(view.view_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSView_initWithCoder));
    fbase.im(nscolor.color_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSColor_initWithCoder));
    fbase.im(textkit.font_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSFont_initWithCoder));
    nibcoder.hook("NSCustomView", base.fn_addr(quasar_nib_custom_view));
    nibcoder.hook("NSCustomResource", base.fn_addr(quasar_nib_custom_resource));
    // Keys read and not applied (NIBS.md §9).
    nibcoder.accept("NSView NSNibTouchBar");
    nibcoder.accept("NSView IBNSLayoutMarginsGuide");
    nibcoder.accept("NSView IBNSSafeAreaLayoutGuide");
    nibcoder.accept("NSView NSViewWantsBestResolutionOpenGLSurface");
    nibcoder.accept("NSCustomView IBClassReference");
}
