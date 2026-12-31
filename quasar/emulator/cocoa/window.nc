// emulator.cocoa.window: NSWindow, NSScreen and NSCursor (docs/FRAMEWORKS.md
// §7c, docs/APPKIT.md A4, AD-10), from AppKit's documentation.
//
// Windows are offscreen (AD-10): a window's content is drawn into a
// bitmap context the size of its content area (one pixel a point; the
// backing scale factor is 1), which `window graphicsContext` exposes and
// the AD-10 script snapshots (cocoa/event.nc). The title bar is not drawn
// (no frame view): the frame is the content rectangle with 28 points
// above it for a titled window (none with NSWindowStyleMaskFullSizeContentView
// or a borderless one).
//
// The screen: one, offscreen, QUASAR_SCREEN=WxH points (1440x900 when
// unset or invalid), its visible frame the frame less a 24-point menu bar
// at the top. center puts a window in the middle horizontally and with
// two thirds of the free height below it ("somewhat above center").
//
// The window list: windows ordered in are kept (retained) front to back,
// a higher level in front; orderOut: and close take a window out. Key and
// main: makeKeyWindow takes key status from the key window (resign, then
// become, each with its notification); a window that is ordered out
// hands key and main to the frontmost window that can take them.
// canBecomeKeyWindow/MainWindow: a titled or resizable window.
//
// Notifications go to the window's delegate (the method, if it answers
// it) and then through the default center, as AppKit's delegate is an
// observer of them.
//
// Quasar's choices: releasedWhenClosed is kept but close does not
// release the window (the window list's reference is the one dropped),
// so an ARC program's references stay right; a miniaturized window is
// ordered out; zoom: toggles between the frame and the screen's visible
// frame.
@mode(controlled) module emulator.cocoa.window;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fgeometry;
import emulator.objc.fnotify;
import emulator.objc.nsobject;
import emulator.system.host;

static u64[3] CLS = {};   // NSWindow, NSScreen, NSCursor
public u64 window_class() { unsafe { return CLS[0]; } }
public u64 screen_class() { unsafe { return CLS[1]; } }
public u64 cursor_class() { unsafe { return CLS[2]; } }

public f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
public void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
void out_rect(u64 out, geometry.Rect r) { unsafe { base.copy(out, u64(addr(&r)), 32); } }

public bool is_window(u64 o) { return o != 0 && window_class() != 0 && fbase.kind_of(o, window_class()); }

// ---- the screen ---------------------------------------------------------------------------

static f64 SCREEN_W = 0.0;
static f64 SCREEN_H = 0.0;
// Reads QUASAR_SCREEN (WxH, each 1..16384) once.
void screen_size() {
    unsafe {
        if (SCREEN_W != 0.0) return;
        SCREEN_W = 1440.0;
        SCREEN_H = 900.0;
        if (host.env("QUASAR_SCREEN") is some(v)) {
            u64 w = 0;
            u64 h = 0;
            bool second = false;
            bool ok = v.len > 2;
            for (usize i = 0; i < v.len; i++) {
                u8 c = v[i];
                if (c == 120 && !second) {
                    second = true;
                } else if (c >= 48 && c <= 57) {
                    if (second) h = h * 10 + u64(c - 48);
                    else w = w * 10 + u64(c - 48);
                    if (w > 16384 || h > 16384) ok = false;
                } else {
                    ok = false;
                }
            }
            if (ok && second && w > 0 && h > 0) {
                SCREEN_W = f64(w);
                SCREEN_H = f64(h);
            } else {
                log.warn("QUASAR_SCREEN is not WxH (1..16384 each); using 1440x900");
            }
        }
    }
}
// The window system's screen size (cocoa/gtkwin.nc, AD-7).
public void set_screen_size(f64 w, f64 h) {
    screen_size();
    unsafe {
        SCREEN_W = w;
        SCREEN_H = h;
    }
}
public constexpr f64 MENU_BAR = 24.0;
public geometry.Rect screen_frame() {
    screen_size();
    unsafe { return rect(0.0, 0.0, SCREEN_W, SCREEN_H); }
}
public geometry.Rect screen_visible() {
    geometry.Rect f = screen_frame();
    return rect(0.0, 0.0, f.size.width, f.size.height - MENU_BAR);
}
static u64 SCREEN = 0;
public u64 main_screen() {
    unsafe {
        if (SCREEN == 0) {
            SCREEN = nsobject.create(screen_class(), 0);
        }
        return SCREEN;
    }
}
public extern "C" u64 quasar_NSScreen_mainScreen(u64 c, u64 cmd) { return main_screen(); }
public extern "C" u64 quasar_NSScreen_screens(u64 c, u64 cmd) {
    u64 s = main_screen();
    return msg.send1(fbase.cls(fbase.NSARRAY), fbase.sel("arrayWithObject:"), s);
}
public extern "C" void quasar_NSScreen_frame(u64 out, u64 s, u64 cmd) { out_rect(out, screen_frame()); }
public extern "C" void quasar_NSScreen_visibleFrame(u64 out, u64 s, u64 cmd) { out_rect(out, screen_visible()); }
public extern "C" f64 quasar_NSScreen_one(u64 s, u64 cmd) { return 1.0; }
public extern "C" u64 quasar_NSScreen_name(u64 s, u64 cmd) { return fbase.ar(string.from_str("Quasar offscreen display")); }
public extern "C" u64 quasar_NSScreen_depth(u64 s, u64 cmd) { return 0x208; }   // NSWindowDepthTwentyfourBitRGB
public extern "C" u64 quasar_NSScreen_description(u64 s, u64 cmd) {
    geometry.Rect f = screen_frame();
    u64 d = msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), fbase.sel("dictionary"));
    u64 x = msg.send2(d, fbase.sel("setObject:forKey:"), fgeometry.quasar_NSStringFromSize(f.size), fbase.ar(string.from_str("NSDeviceSize")));
    x = msg.send2(d, fbase.sel("setObject:forKey:"), msg.send1(fbase.cls(fbase.NSNUMBER), fbase.sel("numberWithUnsignedInt:"), 1), fbase.ar(string.from_str("NSScreenNumber")));
    return d;
}

// ---- the window list -------------------------------------------------------------------------

static u64[256] LIST = {};    // front to back, retained
static u64 NLIST = 0;
static u64 KEY = 0;
static u64 MAIN = 0;
static u64 NEXT_NUMBER = 1;

public u64 key_window() { unsafe { return KEY; } }
public u64 main_window() { unsafe { return MAIN; } }
public u64 window_count() { unsafe { return NLIST; } }
// Miniaturized windows are ordered out but still the application's
// windows (applicationShouldTerminateAfterLastWindowClosed: is not asked
// when the last visible one is miniaturized).
static u64 NMINI = 0;
public u64 miniaturized_count() { unsafe { return NMINI; } }
void set_miniaturized(u64 w, bool m) {
    bool was = base.load64(w + view.W_MINIATURIZED) != 0;
    if (was == m) return;
    base.store64(w + view.W_MINIATURIZED, m ? 1 : 0);
    unsafe {
        if (m) NMINI++;
        else if (NMINI > 0) NMINI--;
    }
}
public u64 window_at(u64 i) { unsafe { return i < NLIST ? LIST[usize(i)] : 0; } }

i64 index_of(u64 w) {
    unsafe {
        for (u64 i = 0; i < NLIST; i++) {
            if (LIST[usize(i)] == w) return i64(i);
        }
    }
    return -1;
}
void take_out(u64 w) {
    i64 k = index_of(w);
    if (k < 0) return;
    unsafe {
        for (u64 i = u64(k); i + 1 < NLIST; i++) LIST[usize(i)] = LIST[usize(i + 1)];
        NLIST--;
    }
}
i64 level(u64 w) { return i64(base.load64(w + view.W_LEVEL)); }
// Puts w in the list, in front of (or behind) the windows of its level,
// or next to other (place 1 above, -1 below).
void put_in(u64 w, i64 place, u64 other) {
    bool was = index_of(w) >= 0;
    if (!was) fbase.retain(w);
    take_out(w);
    unsafe {
        if (NLIST == 256) {
            log.warn("NSWindow: more than 256 windows ordered in; the window is not shown");
            fbase.release(w);
            return;
        }
        u64 at = 0;
        i64 ko = other != 0 ? index_of(other) : -1;
        if (ko >= 0 && level(other) == level(w)) {
            at = place > 0 ? u64(ko) : u64(ko) + 1;
        } else if (place > 0) {
            while (at < NLIST && level(LIST[usize(at)]) > level(w)) at++;
        } else {
            while (at < NLIST && level(LIST[usize(at)]) >= level(w)) at++;
        }
        u64 i = NLIST;
        while (i > at) {
            LIST[usize(i)] = LIST[usize(i - 1)];
            i--;
        }
        LIST[usize(at)] = w;
        NLIST++;
    }
    if (!was) fit_decor(w);
    bool shown = base.load64(w + view.W_VISIBLE) != 0;
    base.store64(w + view.W_VISIBLE, 1);
    u64 x = view.host(view.H_SHOW, w, 0);
    if (!shown) visibility_changed(w, 1);
}
// Windows shown and hidden, content views changed (cocoa/controller.nc:
// view controllers' appearance and the responder chain): called with the
// window and 1 after it is ordered in, 0 after it is ordered out; with the
// window, the old content view and the new one after the content changed.
static u64 VISIBILITY = 0;
static u64 CONTENT = 0;
public void set_visibility_hook(u64 f) { unsafe { VISIBILITY = f; } }
public void set_content_hook(u64 f) { unsafe { CONTENT = f; } }
void visibility_changed(u64 w, u64 on) {
    u64 f = 0;
    unsafe { f = VISIBILITY; }
    if (f != 0) {
        u64 x = base.call2(f, w, on);
    }
}

// ---- notifications --------------------------------------------------------------------------

public constexpr u32 N_BECOME_KEY = 0;
public constexpr u32 N_RESIGN_KEY = 1;
public constexpr u32 N_BECOME_MAIN = 2;
public constexpr u32 N_RESIGN_MAIN = 3;
public constexpr u32 N_WILL_CLOSE = 4;
public constexpr u32 N_RESIZE = 5;
public constexpr u32 N_MOVE = 6;
public constexpr u32 N_MINIATURIZE = 7;
public constexpr u32 N_DEMINIATURIZE = 8;
public constexpr u32 N_WILL_ENTER_FULL = 9;
public constexpr u32 N_DID_ENTER_FULL = 10;
public constexpr u32 N_WILL_EXIT_FULL = 11;
public constexpr u32 N_DID_EXIT_FULL = 12;
public constexpr u32 NNOTES = 13;
str<'static> note_name(u32 i) {
    switch (i) {
        case 0: return "NSWindowDidBecomeKeyNotification";
        case 1: return "NSWindowDidResignKeyNotification";
        case 2: return "NSWindowDidBecomeMainNotification";
        case 3: return "NSWindowDidResignMainNotification";
        case 4: return "NSWindowWillCloseNotification";
        case 5: return "NSWindowDidResizeNotification";
        case 6: return "NSWindowDidMoveNotification";
        case 7: return "NSWindowDidMiniaturizeNotification";
        case 8: return "NSWindowDidDeminiaturizeNotification";
        case 9: return "NSWindowWillEnterFullScreenNotification";
        case 10: return "NSWindowDidEnterFullScreenNotification";
        case 11: return "NSWindowWillExitFullScreenNotification";
        case 12: return "NSWindowDidExitFullScreenNotification";
        default: return "";
    }
}
str<'static> delegate_method(u32 i) {
    switch (i) {
        case 0: return "windowDidBecomeKey:";
        case 1: return "windowDidResignKey:";
        case 2: return "windowDidBecomeMain:";
        case 3: return "windowDidResignMain:";
        case 4: return "windowWillClose:";
        case 5: return "windowDidResize:";
        case 6: return "windowDidMove:";
        case 7: return "windowDidMiniaturize:";
        case 8: return "windowDidDeminiaturize:";
        case 9: return "windowWillEnterFullScreen:";
        case 10: return "windowDidEnterFullScreen:";
        case 11: return "windowWillExitFullScreen:";
        case 12: return "windowDidExitFullScreen:";
        default: return "";
    }
}
static u64[13] NOTE_NAMES = {};
static u64[13] NOTE_CELLS = {};
void init_strings() {
    unsafe {
        if (NOTE_NAMES[0] != 0) return;
        for (u32 i = 0; i < NNOTES; i++) {
            u64 s = string.from_str(note_name(i));
            base.store32(s + 12, 0xffffffff);
            NOTE_NAMES[usize(i)] = s;
        }
    }
}
public void notify(u64 w, u32 i) {
    init_strings();
    u64 name = 0;
    unsafe { name = NOTE_NAMES[usize(i)]; }
    u64 d = base.load64(w + view.W_DELEGATE);
    u64 s = fbase.sel(delegate_method(i));
    if (d != 0 && msg.responds(d, s)) {
        u64 note = fnotify.make_note(name, w, 0);
        u64 x = msg.send1(d, s, note);
        fbase.release(note);
    }
    fnotify.post_name(name, w, 0);
}

// ---- geometry -------------------------------------------------------------------------------

public constexpr u64 TITLED = 1;
public constexpr u64 CLOSABLE = 2;
public constexpr u64 MINIATURIZABLE = 4;
public constexpr u64 RESIZABLE = 8;
public constexpr u64 FULL_SIZE_CONTENT = 32768;
public constexpr f64 TITLE_BAR = 28.0;
f64 title_height(u64 style) { return (style & TITLED) != 0 && (style & FULL_SIZE_CONTENT) == 0 ? TITLE_BAR : 0.0; }
public geometry.Rect frame_for_content(geometry.Rect c, u64 style) { return rect(c.origin.x, c.origin.y, c.size.width, c.size.height + title_height(style)); }
public geometry.Rect content_for_frame(geometry.Rect f, u64 style) {
    f64 h = f.size.height - title_height(style);
    return rect(f.origin.x, f.origin.y, f.size.width, h < 0.0 ? 0.0 : h);
}
public geometry.Rect frame(u64 w) { return view.get_rect(w, view.W_FRAME); }
u64 style(u64 w) { return base.load64(w + view.W_STYLE); }
// A window's own decoration: the title bar and the menu bar (AD-8 (a),
// above the content, which keeps its size).
f64 decor(u64 w) { return title_height(style(w)) + view.bar_height(w); }
public geometry.Rect frame_for(u64 w, geometry.Rect c) { return rect(c.origin.x, c.origin.y, c.size.width, c.size.height + decor(w)); }
public geometry.Rect content_for(u64 w, geometry.Rect f) {
    f64 h = f.size.height - decor(w);
    return rect(f.origin.x, f.origin.y, f.size.width, h < 0.0 ? 0.0 : h);
}
public geometry.Rect content_rect(u64 w) { return content_for(w, frame(w)); }
// The menu bar came or went: each window's frame follows, its content
// size and top left kept.
public void decor_changed() {
    for (u64 i = 0; i < window_count(); i++) fit_decor(window_at(i));
}
// The frame for the content size with the current decorations (windows
// ordered out when the menu bar came or went are fitted when ordered in).
void fit_decor(u64 w) {
    geometry.Size c = view.content_size(w);
    geometry.Rect f = frame(w);
    geometry.Rect n = frame_for(w, rect(f.origin.x, 0.0, c.width, c.height));
    if (n.size.height == f.size.height) return;
    set_frame(w, rect(f.origin.x, f.origin.y + f.size.height - n.size.height, n.size.width, n.size.height), true);
}

// A new backing store for the content size (the old one released); the
// whole content is dirty.
void new_backing(u64 w) {
    u64 old = base.load64(w + view.W_BACKING);
    geometry.Size s = content_rect(w).size;
    s.height = s.height + view.bar_height(w);
    u64 pw = u64(s.width + 0.999999);
    u64 ph = u64(s.height + 0.999999);
    u64 c = nsimage.new_context(pw, ph);
    base.store64(w + view.W_BACKING, c);
    if (old != 0) object.release(old);
    view.dirty(w, rect(0.0, 0.0, s.width, s.height));
}

// Sets the frame: the backing and the content view follow a new size.
public void set_frame(u64 w, geometry.Rect r, bool display) {
    geometry.Rect old = frame(w);
    geometry.Rect f = r;
    if (f.size.width < 0.0) f.size.width = 0.0;
    if (f.size.height < 0.0) f.size.height = 0.0;
    view.put_rect(w, view.W_FRAME, f);
    bool resized = f.size.width != old.size.width || f.size.height != old.size.height;
    bool moved = f.origin.x != old.origin.x || f.origin.y != old.origin.y;
    if (resized) {
        new_backing(w);
        u64 cv = base.load64(w + view.W_CONTENT);
        if (cv != 0) msg.send_size(cv, msg.get(msg.SET_FRAME_SIZE), content_rect(w).size);
        u64 x = view.host(view.H_SIZE, w, 0);
        notify(w, N_RESIZE);
    }
    if (moved) notify(w, N_MOVE);
    if ((resized || moved) && base.load64(w + view.W_AUTOSAVE) != 0) save_frame(w, base.load64(w + view.W_AUTOSAVE));
    if (display) view.display_if_needed(w);
}

// ---- frame autosave -------------------------------------------------------------------------
//
// A window's frame is kept in the user defaults under "NSWindow Frame
// NAME" (Quasar's choice of key) as stringWithSavedFrame: the frame and
// the screen's visible frame, eight whole numbers ("x y w h sx sy sw sh",
// rounded). setFrameFromString: takes the first four (fewer than four
// numbers: nothing changes). A window with an autosave name saves its
// frame whenever it moves or is resized; setting the name restores a
// frame saved under it (or saves the current one). A name is one
// window's at a time: setFrameAutosaveName: answers NO for a name another
// window has.

static u64[256] AUTOSAVED = {};   // the windows that have a name
u64 defaults() { return msg.send0(fbase.cls(fbase.NSUSERDEFAULTS), fbase.sel("standardUserDefaults")); }
// The defaults key (+1) of a frame autosave name.
u64 frame_key(u64 name) {
    u64 p = string.from_str("NSWindow Frame ");
    u64 k = fbase.retain(msg.send1(p, fbase.sel("stringByAppendingString:"), name));
    fbase.release(p);
    return k;
}
void num(buf.Buf& b, f64 v) {
    f64 r = v < 0.0 ? v - 0.5 : v + 0.5;
    buf.signed(b, i64(r));
}
// Saved frames leave out Quasar's in-window menu bar (AD-8 (a)), as
// macOS's frames have only the title bar: a frame saved before the bar
// came (or restored before it comes) is the same window (R4d: a window
// restored at launch grew by the bar's height each time).
public extern "C" u64 quasar_NSWindow_stringWithSavedFrame(u64 w, u64 cmd) {
    geometry.Rect f = frame(w);
    f64 bar = view.bar_height(w);
    f.size.height = f.size.height - bar < 0.0 ? 0.0 : f.size.height - bar;
    geometry.Rect s = screen_visible();
    f64[8] v = {f.origin.x, f.origin.y, f.size.width, f.size.height, s.origin.x, s.origin.y, s.size.width, s.size.height};
    buf.Buf b = buf.make();
    for (usize i = 0; i < 8; i++) {
        if (i > 0) buf.byte(&mut b, 32);
        num(&mut b, v[i]);
    }
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(r);
}
// The numbers of a saved frame string (at most 8); their count.
u64 parse_frame(u64 s, f64[8]& out) {
    if (s == 0 || !string.is_string(s)) return 0;
    u64 sep = string.from_str(" ");
    u64 parts = msg.send1(s, fbase.sel("componentsSeparatedByString:"), sep);
    fbase.release(sep);
    u64 n = msg.send0(parts, msg.get(msg.COUNT));
    u64 k = 0;
    for (u64 i = 0; i < n && k < 8; i++) {
        u64 p = msg.send1(parts, msg.get(msg.OBJECT_AT_INDEX), i);
        if (string.quasar_CFStringGetLength(p) == 0) continue;
        (*out)[usize(k)] = msg.send_ret_double(p, fbase.sel("doubleValue"));
        k++;
    }
    return k;
}
// Sets the frame from a saved string; a window that is not resizable
// keeps its size unless forced. NO when the string has no frame.
bool apply_frame(u64 w, u64 s, bool force) {
    f64[8] v = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
    if (parse_frame(s, &mut v) < 4 || v[2] < 0.0 || v[3] < 0.0) return false;
    geometry.Rect f = frame(w);
    geometry.Rect r = rect(v[0], v[1], v[2], v[3] + view.bar_height(w));
    if ((style(w) & RESIZABLE) == 0 && !force) r = rect(v[0], v[1] + r.size.height - f.size.height, f.size.width, f.size.height);
    u64 name = base.load64(w + view.W_AUTOSAVE);
    base.store64(w + view.W_AUTOSAVE, 0);   // not saved back while it is set
    set_frame(w, r, true);
    base.store64(w + view.W_AUTOSAVE, name);
    return true;
}
public extern "C" void quasar_NSWindow_setFrameFromString(u64 w, u64 cmd, u64 s) { bool b = apply_frame(w, s, false); }
void save_frame(u64 w, u64 name) {
    u64 k = frame_key(name);
    u64 x = msg.send2(defaults(), fbase.sel("setObject:forKey:"), quasar_NSWindow_stringWithSavedFrame(w, 0), k);
    fbase.release(k);
}
public extern "C" void quasar_NSWindow_saveFrameUsingName(u64 w, u64 cmd, u64 name) {
    if (name == 0 || string.quasar_CFStringGetLength(name) == 0) return;
    save_frame(w, name);
}
public extern "C" u8 quasar_NSWindow_setFrameUsingNameForce(u64 w, u64 cmd, u64 name, u8 force) {
    if (name == 0 || string.quasar_CFStringGetLength(name) == 0) return 0;
    u64 k = frame_key(name);
    u64 s = msg.send1(defaults(), fbase.sel("stringForKey:"), k);
    fbase.release(k);
    return apply_frame(w, s, force != 0) ? 1 : 0;
}
public extern "C" u8 quasar_NSWindow_setFrameUsingName(u64 w, u64 cmd, u64 name) { return quasar_NSWindow_setFrameUsingNameForce(w, cmd, name, 0); }
public extern "C" void quasar_NSWindow_removeFrameUsingName(u64 c, u64 cmd, u64 name) {
    if (name == 0 || string.quasar_CFStringGetLength(name) == 0) return;
    u64 k = frame_key(name);
    u64 x = msg.send1(defaults(), fbase.sel("removeObjectForKey:"), k);
    fbase.release(k);
}
public extern "C" u64 quasar_NSWindow_frameAutosaveName(u64 w, u64 cmd) {
    u64 n = base.load64(w + view.W_AUTOSAVE);
    return n != 0 ? n : fbase.ar(string.from_str(""));
}
void forget_autosave(u64 w) {
    unsafe {
        for (usize i = 0; i < 256; i++) {
            if (AUTOSAVED[i] == w) AUTOSAVED[i] = 0;
        }
    }
    u64 old = base.load64(w + view.W_AUTOSAVE);
    base.store64(w + view.W_AUTOSAVE, 0);
    if (old != 0) fbase.release(old);
}
public extern "C" u8 quasar_NSWindow_setFrameAutosaveName(u64 w, u64 cmd, u64 name) {
    bool empty = name == 0 || string.quasar_CFStringGetLength(name) == 0;
    if (!empty) {
        unsafe {
            for (usize i = 0; i < 256; i++) {
                u64 o = AUTOSAVED[i];
                if (o != 0 && o != w && msg.send1_bool(base.load64(o + view.W_AUTOSAVE), fbase.sel("isEqualToString:"), name)) return 0;
            }
        }
    }
    forget_autosave(w);
    if (empty) return 1;
    bool placed = false;
    unsafe {
        for (usize i = 0; i < 256 && !placed; i++) {
            if (AUTOSAVED[i] == 0) {
                AUTOSAVED[i] = w;
                placed = true;
            }
        }
    }
    if (!placed) {
        log.warn("NSWindow: more than 256 windows with frame autosave names; this one is not saved");
        return 0;
    }
    u64 n = msg.send0(name, msg.get(msg.COPY));
    if (quasar_NSWindow_setFrameUsingName(w, 0, n) == 0) save_frame(w, n);
    base.store64(w + view.W_AUTOSAVE, n);
    return 1;
}

// ---- NSWindow ------------------------------------------------------------------------------

public extern "C" u64 quasar_NSWindow_initWithContentRect(u64 w, u64 cmd, geometry.Rect r, u64 st, u64 backing, u8 deferred) {
    base.store64(w + view.W_STYLE, st);
    view.put_rect(w, view.W_FRAME, frame_for(w, r));
    unsafe {
        base.store64(w + view.W_NUMBER, NEXT_NUMBER);
        NEXT_NUMBER++;
    }
    base.store64(w + view.W_FIRST, w);
    base.store64(w + view.W_TITLE, string.from_str(""));
    new_backing(w);
    u64 cv = nsobject.create(view.view_class(), 0);
    u64 x = view.quasar_NSView_initWithFrame(cv, 0, rect(0.0, 0.0, r.size.width, r.size.height));
    install_content(w, cv);
    fbase.release(cv);
    return w;
}
public extern "C" u64 quasar_NSWindow_initWithContentRectScreen(u64 w, u64 cmd, geometry.Rect r, u64 st, u64 backing, u8 deferred, u64 scr) {
    return quasar_NSWindow_initWithContentRect(w, cmd, r, st, backing, deferred);
}
public extern "C" u64 quasar_NSWindow_init(u64 w, u64 cmd) {
    return quasar_NSWindow_initWithContentRect(w, cmd, rect(0.0, 0.0, 0.0, 0.0), TITLED, 2, 0);
}
// +[NSWindow windowWithContentViewController:] is not provided (no view
// controllers yet).
public extern "C" void quasar_NSWindow_dealloc(u64 w, u64 cmd) {
    u64 gone = view.host(view.H_GONE, w, 0);
    set_miniaturized(w, false);
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv != 0) {
        view.set_window(cv, 0);
        base.store64(cv + view.R_NEXT, 0);
        fbase.release(cv);
    }
    u64[9] offs = {view.W_TITLE, view.W_BACKGROUND, view.W_APPEARANCE, view.W_IDENTIFIER, view.W_REPRESENTED, view.W_ENTERED, view.W_UNDO,
                   view.W_SHEET, view.W_SHEET_QUEUE};
    for (usize i = 0; i < 9; i++) {
        u64 v = base.load64(w + offs[i]);
        if (v != 0) fbase.release(v);
    }
    if (base.load64(w + view.W_CURSOR_RECTS) != 0) fbase.release(base.load64(w + view.W_CURSOR_RECTS));
    if (base.load64(w + view.W_SHEET_HANDLER) != 0) blocks.quasar_Block_release(base.load64(w + view.W_SHEET_HANDLER));
    forget_autosave(w);
    if (base.load64(w + view.W_BACKING) != 0) object.release(base.load64(w + view.W_BACKING));
    arc.quasar_objc_destroyWeak(w + view.W_DELEGATE);
    unsafe {
        if (KEY == w) KEY = 0;
        if (MAIN == w) MAIN = 0;
    }
    nsobject.dispose(w);
}

void install_content(u64 w, u64 cv) {
    u64 old = base.load64(w + view.W_CONTENT);
    if (old == cv) return;
    if (cv != 0) {
        fbase.retain(cv);
        if (view.superview(cv) != 0) view.quasar_NSView_removeFromSuperview(cv, 0);
    }
    if (old != 0) {
        fbase.retain(old);
        view.set_window(old, 0);
        base.store64(old + view.R_NEXT, 0);
        base.store64(w + view.W_CONTENT, 0);
        fbase.release(old);
    }
    base.store64(w + view.W_CONTENT, cv);
    if (cv != 0) {
        geometry.Size s = content_rect(w).size;
        msg.send_rect(cv, msg.get(msg.SET_FRAME), rect(0.0, 0.0, s.width, s.height));
        base.store64(cv + view.R_NEXT, w);
        view.set_window(cv, w);
        view.dirty(w, rect(0.0, 0.0, s.width, s.height));
    }
    u64 f = 0;
    unsafe { f = CONTENT; }
    if (f != 0) {
        u64 x = base.call3(f, w, old, cv);
    }
    if (old != 0) fbase.release(old);
}
public extern "C" u64 quasar_NSWindow_contentView(u64 w, u64 cmd) { return base.load64(w + view.W_CONTENT); }
public extern "C" void quasar_NSWindow_setContentView(u64 w, u64 cmd, u64 v) { install_content(w, v); }

public extern "C" void quasar_NSWindow_frame(u64 out, u64 w, u64 cmd) { out_rect(out, frame(w)); }
public extern "C" void quasar_NSWindow_setFrameDisplay(u64 w, u64 cmd, geometry.Rect r, u8 d) { set_frame(w, r, d != 0); }
public extern "C" void quasar_NSWindow_setFrameDisplayAnimate(u64 w, u64 cmd, geometry.Rect r, u8 d, u8 a) { set_frame(w, r, d != 0); }
public extern "C" void quasar_NSWindow_setFrameOrigin(u64 w, u64 cmd, geometry.Point p) {
    geometry.Rect f = frame(w);
    set_frame(w, rect(p.x, p.y, f.size.width, f.size.height), false);
}
public extern "C" void quasar_NSWindow_setFrameTopLeftPoint(u64 w, u64 cmd, geometry.Point p) {
    geometry.Rect f = frame(w);
    set_frame(w, rect(p.x, p.y - f.size.height, f.size.width, f.size.height), false);
}
// The next window's top left: down and to the right of this one's by 20
// points (cascading), or p itself when it is (0, 0).
public extern "C" geometry.Point quasar_NSWindow_cascadeTopLeftFromPoint(u64 w, u64 cmd, geometry.Point p) {
    geometry.Rect f = frame(w);
    geometry.Point at = p;
    if (p.x == 0.0 && p.y == 0.0) at = geometry.Point{f.origin.x, f.origin.y + f.size.height};
    quasar_NSWindow_setFrameTopLeftPoint(w, cmd, at);
    return geometry.Point{at.x + 20.0, at.y - 20.0};
}
// The content size: the frame grows or shrinks from its top left.
public extern "C" void quasar_NSWindow_setContentSize(u64 w, u64 cmd, geometry.Size s) {
    geometry.Rect f = frame(w);
    geometry.Rect n = frame_for(w, rect(f.origin.x, 0.0, s.width, s.height));
    set_frame(w, rect(f.origin.x, f.origin.y + f.size.height - n.size.height, n.size.width, n.size.height), false);
}
public extern "C" void quasar_NSWindow_center(u64 w, u64 cmd) {
    geometry.Rect f = frame(w);
    geometry.Rect v = screen_visible();
    f64 x = v.origin.x + (v.size.width - f.size.width) / 2.0;
    f64 y = v.origin.y + (v.size.height - f.size.height) * 2.0 / 3.0;
    set_frame(w, rect(f64(i64(x)), f64(i64(y)), f.size.width, f.size.height), false);
}
public extern "C" void quasar_NSWindow_contentRectForFrameRect(u64 out, u64 w, u64 cmd, geometry.Rect r) { out_rect(out, content_for(w, r)); }
public extern "C" void quasar_NSWindow_frameRectForContentRect(u64 out, u64 w, u64 cmd, geometry.Rect r) { out_rect(out, frame_for(w, r)); }
public extern "C" void quasar_NSWindow_classContentRect(u64 out, u64 c, u64 cmd, geometry.Rect r, u64 st) { out_rect(out, content_for_frame(r, st)); }
public extern "C" void quasar_NSWindow_classFrameRect(u64 out, u64 c, u64 cmd, geometry.Rect r, u64 st) { out_rect(out, frame_for_content(r, st)); }
public extern "C" void quasar_NSWindow_contentLayoutRect(u64 out, u64 w, u64 cmd) {
    geometry.Rect c = content_rect(w);
    out_rect(out, rect(0.0, 0.0, c.size.width, c.size.height));
}
public extern "C" u64 quasar_NSWindow_styleMask(u64 w, u64 cmd) { return style(w); }
public extern "C" void quasar_NSWindow_setStyleMask(u64 w, u64 cmd, u64 st) {
    // The content keeps its place on the screen; the frame follows.
    geometry.Rect c = content_rect(w);
    base.store64(w + view.W_STYLE, st);
    set_frame(w, frame_for(w, c), false);
}

// Screen and window coordinates: the content's origin is the frame's.
public extern "C" void quasar_NSWindow_convertRectToScreen(u64 out, u64 w, u64 cmd, geometry.Rect r) {
    geometry.Rect f = frame(w);
    out_rect(out, rect(r.origin.x + f.origin.x, r.origin.y + f.origin.y, r.size.width, r.size.height));
}
public extern "C" void quasar_NSWindow_convertRectFromScreen(u64 out, u64 w, u64 cmd, geometry.Rect r) {
    geometry.Rect f = frame(w);
    out_rect(out, rect(r.origin.x - f.origin.x, r.origin.y - f.origin.y, r.size.width, r.size.height));
}
public extern "C" geometry.Point quasar_NSWindow_convertPointToScreen(u64 w, u64 cmd, geometry.Point p) {
    geometry.Rect f = frame(w);
    return geometry.Point{p.x + f.origin.x, p.y + f.origin.y};
}
public extern "C" geometry.Point quasar_NSWindow_convertPointFromScreen(u64 w, u64 cmd, geometry.Point p) {
    geometry.Rect f = frame(w);
    return geometry.Point{p.x - f.origin.x, p.y - f.origin.y};
}
public extern "C" geometry.Point quasar_NSWindow_mouseLocation(u64 w, u64 cmd) { return geometry.Point{getf(w, view.W_MOUSE), getf(w, view.W_MOUSE + 8)}; }
public extern "C" u64 quasar_NSWindow_screen(u64 w, u64 cmd) { return main_screen(); }
public extern "C" f64 quasar_NSWindow_one(u64 w, u64 cmd) { return 1.0; }

// ---- ordering, key and main -------------------------------------------------------------------

public extern "C" u8 quasar_NSWindow_canBecomeKey(u64 w, u64 cmd) { return (style(w) & (TITLED | RESIZABLE)) != 0 ? 1 : 0; }
bool can_key(u64 w) { return msg.send0_bool(w, fbase.sel("canBecomeKeyWindow")); }
bool can_main(u64 w) { return msg.send0_bool(w, fbase.sel("canBecomeMainWindow")); }
public extern "C" u8 quasar_NSWindow_isVisible(u64 w, u64 cmd) { return u8(base.load64(w + view.W_VISIBLE)); }
public extern "C" u8 quasar_NSWindow_isKeyWindow(u64 w, u64 cmd) { unsafe { return KEY == w ? 1 : 0; } }
public extern "C" u8 quasar_NSWindow_isMainWindow(u64 w, u64 cmd) { unsafe { return MAIN == w ? 1 : 0; } }

public extern "C" void quasar_NSWindow_becomeKeyWindow(u64 w, u64 cmd) { notify(w, N_BECOME_KEY); }
public extern "C" void quasar_NSWindow_resignKeyWindow(u64 w, u64 cmd) { notify(w, N_RESIGN_KEY); }
public extern "C" void quasar_NSWindow_becomeMainWindow(u64 w, u64 cmd) { notify(w, N_BECOME_MAIN); }
public extern "C" void quasar_NSWindow_resignMainWindow(u64 w, u64 cmd) { notify(w, N_RESIGN_MAIN); }

void set_key(u64 w) {
    u64 old = 0;
    unsafe { old = KEY; }
    if (old == w) return;
    unsafe { KEY = 0; }
    if (old != 0) {
        base.store64(old + view.W_KEY, 0);
        u64 x = msg.send0(old, fbase.sel("resignKeyWindow"));
    }
    unsafe { KEY = w; }
    if (w != 0) {
        base.store64(w + view.W_KEY, 1);
        u64 x = msg.send0(w, fbase.sel("becomeKeyWindow"));
    }
}
void set_main(u64 w) {
    u64 old = 0;
    unsafe { old = MAIN; }
    if (old == w) return;
    unsafe { MAIN = 0; }
    if (old != 0) {
        base.store64(old + view.W_MAIN, 0);
        u64 x = msg.send0(old, fbase.sel("resignMainWindow"));
    }
    unsafe { MAIN = w; }
    if (w != 0) {
        base.store64(w + view.W_MAIN, 1);
        u64 x = msg.send0(w, fbase.sel("becomeMainWindow"));
    }
}
public extern "C" void quasar_NSWindow_makeKeyWindow(u64 w, u64 cmd) {
    if (!can_key(w)) return;
    set_key(w);
}
public extern "C" void quasar_NSWindow_makeMainWindow(u64 w, u64 cmd) {
    if (!can_main(w)) return;
    set_main(w);
}
public extern "C" void quasar_NSWindow_orderFront(u64 w, u64 cmd, u64 sender) {
    put_in(w, 1, 0);
    set_miniaturized(w, false);
}
public extern "C" void quasar_NSWindow_orderBack(u64 w, u64 cmd, u64 sender) { put_in(w, -1, 0); }
// NSWindowAbove 1, NSWindowBelow -1, NSWindowOut 0; other a window number.
public extern "C" void quasar_NSWindow_orderWindow(u64 w, u64 cmd, i64 place, i64 other) {
    if (place == 0) {
        quasar_NSWindow_orderOut(w, cmd, 0);
        return;
    }
    put_in(w, place, other == 0 ? 0 : with_number(other));
}
public extern "C" void quasar_NSWindow_makeKeyAndOrderFront(u64 w, u64 cmd, u64 sender) {
    quasar_NSWindow_orderFront(w, cmd, sender);
    if (can_key(w)) set_key(w);
    if (can_main(w)) set_main(w);
    view.display_if_needed(w);
}
public extern "C" void quasar_NSWindow_orderFrontRegardless(u64 w, u64 cmd) { quasar_NSWindow_orderFront(w, cmd, 0); }
// Takes w out; key and main pass to the frontmost window that can take them.
public extern "C" void quasar_NSWindow_orderOut(u64 w, u64 cmd, u64 sender) {
    bool listed = index_of(w) >= 0;
    bool shown = base.load64(w + view.W_VISIBLE) != 0;
    base.store64(w + view.W_VISIBLE, 0);
    u64 x = view.host(view.H_HIDE, w, 0);
    if (shown) visibility_changed(w, 0);
    fbase.retain(w);
    if (listed) {
        take_out(w);
        fbase.release(w);
    }
    unsafe {
        if (KEY == w) {
            u64 next = 0;
            for (u64 i = 0; i < NLIST && next == 0; i++) {
                if (can_key(LIST[usize(i)])) next = LIST[usize(i)];
            }
            set_key(next);
        }
        if (MAIN == w) {
            u64 next = 0;
            for (u64 i = 0; i < NLIST && next == 0; i++) {
                if (can_main(LIST[usize(i)])) next = LIST[usize(i)];
            }
            set_main(next);
        }
    }
    fbase.release(w);
}
// Documents (cocoa/document.nc): CLOSING(w) after the delegate let
// performClose: go on answers 1 when the document takes over (it closes
// the window itself, or not); CLOSED(w) when a window closes (its
// controller leaves the document).
static u64 CLOSING = 0;
static u64 CLOSED = 0;
public void set_document_hooks(u64 closing, u64 closed) {
    unsafe {
        CLOSING = closing;
        CLOSED = closed;
    }
}
public extern "C" void quasar_NSWindow_close(u64 w, u64 cmd) {
    if (base.load64(w + view.W_CLOSED) != 0 && base.load64(w + view.W_VISIBLE) == 0) return;
    fbase.retain(w);
    notify(w, N_WILL_CLOSE);
    u64 hook = 0;
    unsafe { hook = CLOSED; }
    if (hook != 0) u64 y = base.call1(hook, w);
    base.store64(w + view.W_CLOSED, 1);
    set_miniaturized(w, false);
    quasar_NSWindow_orderOut(w, cmd, 0);
    fbase.release(w);
}
// The delegate's windowShouldClose: may refuse; a window with no close
// button beeps.
public extern "C" void quasar_NSWindow_performClose(u64 w, u64 cmd, u64 sender) {
    u64 d = base.load64(w + view.W_DELEGATE);
    u64 s = fbase.sel("windowShouldClose:");
    if ((style(w) & CLOSABLE) == 0) {
        unsafe { quasar_NSBeep(); }
        return;
    }
    if (d != 0 && msg.responds(d, s) && !msg.send1_bool(d, s, w)) return;
    u64 hook = 0;
    unsafe { hook = CLOSING; }
    if (hook != 0 && base.call1(hook, w) != 0) return;
    quasar_NSWindow_close(w, cmd);
}
extern "C" { void quasar_NSBeep(); }
public extern "C" u8 quasar_NSWindow_isReleasedWhenClosed(u64 w, u64 cmd) { return base.load64(w + view.W_KEEP_WHEN_CLOSED) == 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setReleasedWhenClosed(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_KEEP_WHEN_CLOSED, b != 0 ? 0 : 1); }
public extern "C" void quasar_NSWindow_miniaturize(u64 w, u64 cmd, u64 sender) {
    if (base.load64(w + view.W_MINIATURIZED) != 0) return;
    set_miniaturized(w, true);   // first: the window system minimizes rather than hides
    quasar_NSWindow_orderOut(w, cmd, 0);
    notify(w, N_MINIATURIZE);
}
public extern "C" void quasar_NSWindow_deminiaturize(u64 w, u64 cmd, u64 sender) {
    if (base.load64(w + view.W_MINIATURIZED) == 0) return;
    quasar_NSWindow_makeKeyAndOrderFront(w, cmd, 0);
    notify(w, N_DEMINIATURIZE);
}
public extern "C" u8 quasar_NSWindow_isMiniaturized(u64 w, u64 cmd) { return u8(base.load64(w + view.W_MINIATURIZED)); }
public extern "C" void quasar_NSWindow_zoom(u64 w, u64 cmd, u64 sender) {
    if (base.load64(w + view.W_ZOOMED) != 0) {
        base.store64(w + view.W_ZOOMED, 0);
        set_frame(w, view.get_rect(w, view.W_UNZOOMED), true);
        return;
    }
    view.put_rect(w, view.W_UNZOOMED, frame(w));
    base.store64(w + view.W_ZOOMED, 1);
    set_frame(w, screen_visible(), true);
}
public extern "C" u8 quasar_NSWindow_isZoomed(u64 w, u64 cmd) { return u8(base.load64(w + view.W_ZOOMED)); }

// ---- the first responder -------------------------------------------------------------------

public extern "C" u64 quasar_NSWindow_firstResponder(u64 w, u64 cmd) { return base.load64(w + view.W_FIRST); }
// The current first responder resigns (it may refuse: NO); r (nil: the
// window) accepts and becomes it, or the window is first responder.
public extern "C" u8 quasar_NSWindow_makeFirstResponder(u64 w, u64 cmd, u64 r) {
    u64 cur = base.load64(w + view.W_FIRST);
    if (cur == r && r != 0) return 1;
    if (cur != 0 && cur != w) {
        if (!msg.send0_bool(cur, fbase.sel("resignFirstResponder"))) return 0;
        // Its focus ring goes.
        if (view.is_view(cur)) view.quasar_NSView_setNeedsDisplay(cur, 0, 1);
    }
    base.store64(w + view.W_FIRST, w);
    if (r == 0 || r == w) return 1;
    if (!msg.send0_bool(r, fbase.sel("acceptsFirstResponder"))) return 0;
    if (!msg.send0_bool(r, fbase.sel("becomeFirstResponder"))) return 0;
    base.store64(w + view.W_FIRST, r);
    if (view.is_view(r)) view.quasar_NSView_setNeedsDisplay(r, 0, 1);
    return 1;
}
// The key view loop (cocoa/view.nc): the next (previous) valid key view
// after the first responder, or the loop's first (last) view.
void select_key_view(u64 w, u64 from, bool forward) {
    u64 next = 0;
    if (from != 0 && from != w && view.is_view(from) && view.window_of(from) == w) next = view.valid_key_view(from, forward);
    else next = view.first_key_view(w, forward);
    if (next != 0) {
        u8 x = quasar_NSWindow_makeFirstResponder(w, 0, next);
    }
}
public extern "C" void quasar_NSWindow_selectNextKeyView(u64 w, u64 cmd, u64 sender) { select_key_view(w, base.load64(w + view.W_FIRST), true); }
public extern "C" void quasar_NSWindow_selectPreviousKeyView(u64 w, u64 cmd, u64 sender) { select_key_view(w, base.load64(w + view.W_FIRST), false); }
public extern "C" void quasar_NSWindow_selectKeyViewFollowingView(u64 w, u64 cmd, u64 v) { select_key_view(w, v, true); }
public extern "C" void quasar_NSWindow_selectKeyViewPrecedingView(u64 w, u64 cmd, u64 v) { select_key_view(w, v, false); }
public extern "C" u64 quasar_NSWindow_initialFirstResponder(u64 w, u64 cmd) { return base.load64(w + view.W_INITIAL); }
public extern "C" void quasar_NSWindow_setInitialFirstResponder(u64 w, u64 cmd, u64 v) { base.store64(w + view.W_INITIAL, v); }

// ---- display ------------------------------------------------------------------------------

public extern "C" void quasar_NSWindow_display(u64 w, u64 cmd) {
    put_dirty_all(w);
    view.display_if_needed(w);
}
void put_dirty_all(u64 w) {
    geometry.Size s = view.area_size(w);
    view.dirty(w, rect(0.0, 0.0, s.width, s.height));
}
public extern "C" void quasar_NSWindow_displayIfNeeded(u64 w, u64 cmd) { view.display_if_needed(w); }
public extern "C" u8 quasar_NSWindow_viewsNeedDisplay(u64 w, u64 cmd) { return u8(base.load64(w + view.W_NEEDS)); }
// Full screen: the frame becomes the screen's (the content fills it,
// NSWindowStyleMaskFullScreen is set), and is restored on leaving. A
// window without NSWindowCollectionBehaviorFullScreenPrimary still enters
// (AppKit's rule for resizable windows; Quasar does not check).
public constexpr u64 FULL_SCREEN = 16384;
public extern "C" void quasar_NSWindow_toggleFullScreen(u64 w, u64 cmd, u64 sender) {
    u64 st = style(w);
    if ((st & FULL_SCREEN) == 0) {
        notify(w, N_WILL_ENTER_FULL);
        view.put_rect(w, view.W_SAVED_FRAME, frame(w));
        base.store64(w + view.W_STYLE, st | FULL_SCREEN);
        set_frame(w, screen_frame(), true);
        u64 x = view.host(view.H_FULL_SCREEN, w, 1);
        notify(w, N_DID_ENTER_FULL);
    } else {
        notify(w, N_WILL_EXIT_FULL);
        base.store64(w + view.W_STYLE, st & ~FULL_SCREEN);
        set_frame(w, view.get_rect(w, view.W_SAVED_FRAME), true);
        u64 x = view.host(view.H_FULL_SCREEN, w, 0);
        notify(w, N_DID_EXIT_FULL);
    }
}
public extern "C" void quasar_NSWindow_setViewsNeedDisplay(u64 w, u64 cmd, u8 b) {
    if (b != 0) put_dirty_all(w);
    else base.store64(w + view.W_NEEDS, 0);
}
public extern "C" u8 quasar_NSWindow_isAutodisplay(u64 w, u64 cmd) { return base.load64(w + view.W_NO_AUTODISPLAY) == 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setAutodisplay(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_NO_AUTODISPLAY, b != 0 ? 0 : 1); }
// A context for the window's backing store (window coordinates).
public extern "C" u64 quasar_NSWindow_graphicsContext(u64 w, u64 cmd) {
    u64 cg = base.load64(w + view.W_BACKING);
    if (cg == 0) return 0;
    u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, 0);
    textkit.set_drawing_to_screen(gc, true);
    return gc;
}

// ---- small properties ------------------------------------------------------------------------

u64 swap(u64 w, u64 off, u64 v, bool copy) {
    u64 n = v;
    if (v != 0) n = copy ? msg.send0(v, fbase.sel("copy")) : fbase.retain(v);
    if (base.load64(w + off) != 0) fbase.release(base.load64(w + off));
    base.store64(w + off, n);
    return n;
}
public extern "C" u64 quasar_NSWindow_title(u64 w, u64 cmd) { return base.load64(w + view.W_TITLE); }
public extern "C" void quasar_NSWindow_setTitle(u64 w, u64 cmd, u64 t) {
    if (t == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWindow setTitle:]: nil title");
    u64 x = swap(w, view.W_TITLE, t, true);
    x = view.host(view.H_TITLE, w, 0);
}
public extern "C" u64 quasar_NSWindow_delegate(u64 w, u64 cmd) { return base.load64(w + view.W_DELEGATE); }
// The delegate is a zeroing weak reference (the SDK's weak property).
public extern "C" void quasar_NSWindow_setDelegate(u64 w, u64 cmd, u64 d) { u64 x = arc.quasar_objc_storeWeak(w + view.W_DELEGATE, d); }
public extern "C" i64 quasar_NSWindow_windowNumber(u64 w, u64 cmd) { return base.load64(w + view.W_VISIBLE) != 0 ? i64(base.load64(w + view.W_NUMBER)) : -1; }
public extern "C" i64 quasar_NSWindow_level(u64 w, u64 cmd) { return level(w); }
public extern "C" void quasar_NSWindow_setLevel(u64 w, u64 cmd, i64 l) {
    base.store64(w + view.W_LEVEL, u64(l));
    if (index_of(w) >= 0) put_in(w, 1, 0);
}
public extern "C" u64 quasar_NSWindow_backgroundColor(u64 w, u64 cmd) {
    u64 c = base.load64(w + view.W_BACKGROUND);
    return c != 0 ? c : nscolor.system_color(9);
}
public extern "C" void quasar_NSWindow_setBackgroundColor(u64 w, u64 cmd, u64 c) {
    u64 x = swap(w, view.W_BACKGROUND, c, false);
    put_dirty_all(w);
}
public extern "C" u8 quasar_NSWindow_isOpaque(u64 w, u64 cmd) { return base.load64(w + view.W_NOT_OPAQUE) == 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setOpaque(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_NOT_OPAQUE, b != 0 ? 0 : 1); }
public extern "C" f64 quasar_NSWindow_alphaValue(u64 w, u64 cmd) { return 1.0 - getf(w, view.W_ALPHA); }
public extern "C" void quasar_NSWindow_setAlphaValue(u64 w, u64 cmd, f64 a) { setf(w, view.W_ALPHA, 1.0 - (a < 0.0 ? 0.0 : (a > 1.0 ? 1.0 : a))); }
public extern "C" u8 quasar_NSWindow_hasShadow(u64 w, u64 cmd) { return base.load64(w + view.W_NO_SHADOW) == 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setHasShadow(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_NO_SHADOW, b != 0 ? 0 : 1); }
public extern "C" geometry.Size quasar_NSWindow_minSize(u64 w, u64 cmd) { return geometry.Size{getf(w, view.W_MIN), getf(w, view.W_MIN + 8)}; }
public extern "C" void quasar_NSWindow_setMinSize(u64 w, u64 cmd, geometry.Size s) {
    setf(w, view.W_MIN, s.width);
    setf(w, view.W_MIN + 8, s.height);
    u64 x = view.host(view.H_LIMITS, w, 0);
}
// No maximum: (FLT_MAX, FLT_MAX), as AppKit reports.
public extern "C" geometry.Size quasar_NSWindow_maxSize(u64 w, u64 cmd) {
    f64 mw = getf(w, view.W_MAX);
    f64 mh = getf(w, view.W_MAX + 8);
    return geometry.Size{mw == 0.0 ? 3.4028234663852886e38 : mw, mh == 0.0 ? 3.4028234663852886e38 : mh};
}
public extern "C" void quasar_NSWindow_setMaxSize(u64 w, u64 cmd, geometry.Size s) {
    setf(w, view.W_MAX, s.width);
    setf(w, view.W_MAX + 8, s.height);
    u64 x = view.host(view.H_LIMITS, w, 0);
}
public extern "C" geometry.Size quasar_NSWindow_contentMinSize(u64 w, u64 cmd) {
    geometry.Size m = quasar_NSWindow_minSize(w, cmd);
    f64 h = m.height - decor(w);
    return geometry.Size{m.width, h < 0.0 ? 0.0 : h};
}
public extern "C" void quasar_NSWindow_setContentMinSize(u64 w, u64 cmd, geometry.Size s) {
    quasar_NSWindow_setMinSize(w, cmd, geometry.Size{s.width, s.height + decor(w)});
}
public extern "C" u8 quasar_NSWindow_acceptsMouseMoved(u64 w, u64 cmd) { return u8(base.load64(w + view.W_MOVED_EVENTS)); }
public extern "C" void quasar_NSWindow_setAcceptsMouseMoved(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_MOVED_EVENTS, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSWindow_ignoresMouse(u64 w, u64 cmd) { return u8(base.load64(w + view.W_IGNORES_MOUSE)); }
public extern "C" void quasar_NSWindow_setIgnoresMouse(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_IGNORES_MOUSE, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSWindow_appearance(u64 w, u64 cmd) { return base.load64(w + view.W_APPEARANCE); }
public extern "C" void quasar_NSWindow_setAppearance(u64 w, u64 cmd, u64 a) {
    u64 x = swap(w, view.W_APPEARANCE, a, false);
    put_dirty_all(w);
}
public extern "C" u64 quasar_NSWindow_effectiveAppearance(u64 w, u64 cmd) {
    u64 a = base.load64(w + view.W_APPEARANCE);
    return a != 0 ? a : nscolor.current_appearance();
}
public extern "C" u64 quasar_NSWindow_identifier(u64 w, u64 cmd) { return base.load64(w + view.W_IDENTIFIER); }
public extern "C" void quasar_NSWindow_setIdentifier(u64 w, u64 cmd, u64 s) { u64 x = swap(w, view.W_IDENTIFIER, s, true); }
public extern "C" u64 quasar_NSWindow_collectionBehavior(u64 w, u64 cmd) { return base.load64(w + view.W_COLLECTION); }
public extern "C" void quasar_NSWindow_setCollectionBehavior(u64 w, u64 cmd, u64 b) { base.store64(w + view.W_COLLECTION, b); }
// preventsApplicationTerminationWhenModal (Apple: YES by default; while a
// modal window or sheet that prevents it is open, terminate: is refused
// without consulting the delegate).
public extern "C" u8 quasar_NSWindow_preventsTermination(u64 w, u64 cmd) { return base.load64(w + view.W_ALLOWS_TERMINATION) == 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setPreventsTermination(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_ALLOWS_TERMINATION, b != 0 ? 0 : 1); }
// The open window that prevents termination now: one running an
// application-modal loop or attached as a sheet, which has not been told
// not to; or 0.
public u64 termination_preventer() {
    for (u64 i = 0; i < window_count(); i++) {
        u64 w = window_at(i);
        if (w == 0 || base.load64(w + view.W_ALLOWS_TERMINATION) != 0) continue;
        if (base.load64(w + view.W_MODAL) != 0 || base.load64(w + view.W_SHEET_PARENT) != 0) return w;
    }
    return 0;
}
public extern "C" u8 quasar_NSWindow_isDocumentEdited(u64 w, u64 cmd) { return base.load64(w + view.W_EDITED) != 0 ? 1 : 0; }
public extern "C" void quasar_NSWindow_setDocumentEdited(u64 w, u64 cmd, u8 b) { base.store64(w + view.W_EDITED, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSWindow_representedURL(u64 w, u64 cmd) { return base.load64(w + view.W_REPRESENTED); }
public extern "C" void quasar_NSWindow_setRepresentedURL(u64 w, u64 cmd, u64 u) { u64 x = swap(w, view.W_REPRESENTED, u, true); }
public extern "C" u64 quasar_NSWindow_nil(u64 w, u64 cmd) { return 0; }
public extern "C" void quasar_NSWindow_nothing1(u64 w, u64 cmd, u64 a) {}
public extern "C" u8 quasar_NSWindow_no(u64 w, u64 cmd) { return 0; }
public extern "C" u8 quasar_NSWindow_yes(u64 w, u64 cmd) { return 1; }

// The window with number n among those ordered in, or nil.
public u64 with_number(i64 n) {
    unsafe {
        for (u64 i = 0; i < NLIST; i++) {
            if (i64(base.load64(LIST[usize(i)] + view.W_NUMBER)) == n) return LIST[usize(i)];
        }
    }
    return 0;
}
// The ordered-in windows, front to back (an NSArray).
public u64 ordered() {
    u64 a = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array"));
    unsafe {
        for (u64 i = 0; i < NLIST; i++) {
            u64 x = msg.send1(a, fbase.sel("addObject:"), LIST[usize(i)]);
        }
    }
    return a;
}
public extern "C" u64 quasar_NSWindow_windowNumbers(u64 c, u64 cmd, u64 opts) {
    u64 a = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array"));
    unsafe {
        for (u64 i = 0; i < NLIST; i++) {
            u64 n = msg.send1(fbase.cls(fbase.NSNUMBER), fbase.sel("numberWithInteger:"), base.load64(LIST[usize(i)] + view.W_NUMBER));
            u64 x = msg.send1(a, fbase.sel("addObject:"), n);
        }
    }
    return a;
}
// The window under a screen point (number), front to back.
public extern "C" i64 quasar_NSWindow_windowNumberAtPoint(u64 c, u64 cmd, geometry.Point p, i64 below) {
    unsafe {
        bool skipping = below > 0;
        for (u64 i = 0; i < NLIST; i++) {
            u64 w = LIST[usize(i)];
            if (skipping) {
                if (i64(base.load64(w + view.W_NUMBER)) == below) skipping = false;
                continue;
            }
            if (fgeometry.point_in(p, frame(w))) return i64(base.load64(w + view.W_NUMBER));
        }
    }
    return 0;
}

// ---- NSCursor -------------------------------------------------------------------------------
//
// +8 the kind (the system cursor's index, or 100 for an image cursor),
// +16 the image (retained), +24 the hot spot (2 doubles). Offscreen
// there is no pointer to show: the current cursor, the stack and the
// hidden count are kept so that programs (and tests) can read them.
public constexpr u32 NCURSORS = 14;
str<'static> cursor_name(u32 i) {
    switch (i) {
        case 0: return "arrowCursor";
        case 1: return "IBeamCursor";
        case 2: return "pointingHandCursor";
        case 3: return "crosshairCursor";
        case 4: return "closedHandCursor";
        case 5: return "openHandCursor";
        case 6: return "resizeLeftCursor";
        case 7: return "resizeRightCursor";
        case 8: return "resizeLeftRightCursor";
        case 9: return "resizeUpCursor";
        case 10: return "resizeDownCursor";
        case 11: return "resizeUpDownCursor";
        case 12: return "operationNotAllowedCursor";
        case 13: return "disappearingItemCursor";
        default: return "";
    }
}
static u64[14] CURSORS = {};
static u64[14] CURSOR_SELS = {};
static u64 CURRENT_CURSOR = 0;
static u64[64] CURSOR_STACK = {};
static u64 NSTACK = 0;
static i64 HIDDEN = 0;
public u64 system_cursor(u32 i) {
    unsafe {
        if (CURSORS[usize(i)] == 0) {
            u64 c = nsobject.create(cursor_class(), 0);
            base.store64(c + 8, u64(i));
            CURSORS[usize(i)] = c;
        }
        return CURSORS[usize(i)];
    }
}
public u64 current_cursor() {
    unsafe {
        if (CURRENT_CURSOR == 0) CURRENT_CURSOR = fbase.retain(system_cursor(0));
        return CURRENT_CURSOR;
    }
}
public extern "C" u64 quasar_NSCursor_system(u64 c, u64 cmd) {
    unsafe {
        for (u32 i = 0; i < NCURSORS; i++) {
            if (CURSOR_SELS[usize(i)] == cmd) return system_cursor(i);
        }
    }
    return system_cursor(0);
}
public extern "C" u64 quasar_NSCursor_initWithImage(u64 o, u64 cmd, u64 img, geometry.Point hot) {
    base.store64(o + 8, 100);
    if (img != 0) base.store64(o + 16, fbase.retain(img));
    setf(o, 24, hot.x);
    setf(o, 32, hot.y);
    return o;
}
public extern "C" void quasar_NSCursor_dealloc(u64 o, u64 cmd) {
    if (base.load64(o + 16) != 0) fbase.release(base.load64(o + 16));
    nsobject.dispose(o);
}
public extern "C" u64 quasar_NSCursor_image(u64 o, u64 cmd) { return base.load64(o + 16); }
public extern "C" geometry.Point quasar_NSCursor_hotSpot(u64 o, u64 cmd) { return geometry.Point{getf(o, 24), getf(o, 32)}; }
public extern "C" u64 quasar_NSCursor_currentCursor(u64 c, u64 cmd) { return current_cursor(); }
public extern "C" void quasar_NSCursor_set(u64 o, u64 cmd) {
    // The system cursors and the current cursor are held by a reference
    // each (the arrays here), so set retains and releases like any setter.
    unsafe {
        if (o != 0) fbase.retain(o);
        u64 old = CURRENT_CURSOR;
        CURRENT_CURSOR = o;
        if (old != 0) fbase.release(old);
    }
    u64 x = view.host(view.H_CURSOR, 0, 0);
}
// The kind of a cursor: its index in cursor_name, or 100 for one made
// from an image.
public u64 cursor_kind(u64 c) { return c == 0 ? 0 : base.load64(c + 8); }
public extern "C" void quasar_NSCursor_push(u64 o, u64 cmd) {
    unsafe {
        if (NSTACK == 64) return;
        u64 cur = current_cursor();
        fbase.retain(cur);
        CURSOR_STACK[usize(NSTACK)] = cur;
        NSTACK++;
    }
    quasar_NSCursor_set(o, cmd);
}
public extern "C" void quasar_NSCursor_pop(u64 o, u64 cmd) {
    unsafe {
        if (NSTACK == 0) return;
        NSTACK--;
        u64 c = CURSOR_STACK[usize(NSTACK)];
        quasar_NSCursor_set(c, cmd);
        fbase.release(c);
    }
}
public extern "C" void quasar_NSCursor_classPop(u64 c, u64 cmd) { quasar_NSCursor_pop(0, cmd); }
public extern "C" void quasar_NSCursor_hide(u64 c, u64 cmd) {
    unsafe { HIDDEN++; }
    u64 x = view.host(view.H_CURSOR, 0, 0);
}
public extern "C" void quasar_NSCursor_unhide(u64 c, u64 cmd) {
    unsafe { HIDDEN--; }
    u64 x = view.host(view.H_CURSOR, 0, 0);
}
public bool cursor_hidden() { unsafe { return HIDDEN > 0; } }
public extern "C" void quasar_NSCursor_setHiddenUntilMouseMoves(u64 c, u64 cmd, u8 b) {}

// ---- exported symbols ---------------------------------------------------------------------

constexpr u32 NCLASSES = 3;
public constexpr u32 COUNT = 2 * NCLASSES + NNOTES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSWindow";
        case 1: return "_OBJC_CLASS_$_NSScreen";
        case 2: return "_OBJC_CLASS_$_NSCursor";
        case 3: return "_OBJC_METACLASS_$_NSWindow";
        case 4: return "_OBJC_METACLASS_$_NSScreen";
        case 5: return "_OBJC_METACLASS_$_NSCursor";
        case 6: return "_NSWindowDidBecomeKeyNotification";
        case 7: return "_NSWindowDidResignKeyNotification";
        case 8: return "_NSWindowDidBecomeMainNotification";
        case 9: return "_NSWindowDidResignMainNotification";
        case 10: return "_NSWindowWillCloseNotification";
        case 11: return "_NSWindowDidResizeNotification";
        case 12: return "_NSWindowDidMoveNotification";
        case 13: return "_NSWindowDidMiniaturizeNotification";
        case 14: return "_NSWindowDidDeminiaturizeNotification";
        case 15: return "_NSWindowWillEnterFullScreenNotification";
        case 16: return "_NSWindowDidEnterFullScreenNotification";
        case 17: return "_NSWindowWillExitFullScreenNotification";
        case 18: return "_NSWindowDidExitFullScreenNotification";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i < NCLASSES) return CLS[usize(i)];
        if (i < 2 * NCLASSES) {
            u64 c = CLS[usize(i - NCLASSES)];
            return c == 0 ? 0 : classes.isa(c);
        }
        if (i < COUNT) {
            init_strings();
            u32 k = i - 2 * NCLASSES;
            NOTE_CELLS[usize(k)] = NOTE_NAMES[usize(k)];
            return u64(addr(&NOTE_CELLS[usize(k)]));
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

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 w = fbase.define("NSWindow", view.responder_class(), 0, view.WINDOW_SIZE);
    u64 root = nsobject.class_object();
    u64 sc = fbase.define("NSScreen", root, 0, 16);
    u64 cu = fbase.define("NSCursor", root, 0, 40);
    unsafe {
        CLS[0] = w;
        CLS[1] = sc;
        CLS[2] = cu;
    }
    fbase.im(w, "initWithContentRect:styleMask:backing:defer:", "@60@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48Q52c56", base.fn_addr(quasar_NSWindow_initWithContentRect));
    fbase.im(w, "initWithContentRect:styleMask:backing:defer:screen:", "@68@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48Q52c56@60", base.fn_addr(quasar_NSWindow_initWithContentRectScreen));
    fbase.im(w, "init", "@16@0:8", base.fn_addr(quasar_NSWindow_init));
    fbase.im(w, "dealloc", "v16@0:8", base.fn_addr(quasar_NSWindow_dealloc));
    fbase.im(w, "contentView", "@16@0:8", base.fn_addr(quasar_NSWindow_contentView));
    fbase.im(w, "setContentView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setContentView));
    fbase.im(w, "frame", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSWindow_frame));
    fbase.im(w, "setFrame:display:", "v52@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16c48", base.fn_addr(quasar_NSWindow_setFrameDisplay));
    fbase.im(w, "setFrame:display:animate:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16c48c52", base.fn_addr(quasar_NSWindow_setFrameDisplayAnimate));
    fbase.im(w, "setFrameOrigin:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_setFrameOrigin));
    fbase.im(w, "setFrameTopLeftPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_setFrameTopLeftPoint));
    fbase.im(w, "cascadeTopLeftFromPoint:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_cascadeTopLeftFromPoint));
    fbase.im(w, "setContentSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSWindow_setContentSize));
    fbase.im(w, "center", "v16@0:8", base.fn_addr(quasar_NSWindow_center));
    fbase.im(w, "contentRectForFrameRect:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSWindow_contentRectForFrameRect));
    fbase.im(w, "frameRectForContentRect:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSWindow_frameRectForContentRect));
    fbase.cm(w, "contentRectForFrameRect:styleMask:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48", base.fn_addr(quasar_NSWindow_classContentRect));
    fbase.cm(w, "frameRectForContentRect:styleMask:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48", base.fn_addr(quasar_NSWindow_classFrameRect));
    fbase.im(w, "contentLayoutRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSWindow_contentLayoutRect));
    fbase.im(w, "styleMask", "Q16@0:8", base.fn_addr(quasar_NSWindow_styleMask));
    fbase.im(w, "setStyleMask:", "v24@0:8Q16", base.fn_addr(quasar_NSWindow_setStyleMask));
    fbase.im(w, "convertRectToScreen:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSWindow_convertRectToScreen));
    fbase.im(w, "convertRectFromScreen:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSWindow_convertRectFromScreen));
    fbase.im(w, "convertPointToScreen:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_convertPointToScreen));
    fbase.im(w, "convertPointFromScreen:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_convertPointFromScreen));
    fbase.im(w, "convertBaseToScreen:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_convertPointToScreen));
    fbase.im(w, "convertScreenToBase:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSWindow_convertPointFromScreen));
    fbase.im(w, "mouseLocationOutsideOfEventStream", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSWindow_mouseLocation));
    fbase.im(w, "screen", "@16@0:8", base.fn_addr(quasar_NSWindow_screen));
    fbase.im(w, "backingScaleFactor", "d16@0:8", base.fn_addr(quasar_NSWindow_one));
    fbase.im(w, "canBecomeKeyWindow", "c16@0:8", base.fn_addr(quasar_NSWindow_canBecomeKey));
    fbase.im(w, "canBecomeMainWindow", "c16@0:8", base.fn_addr(quasar_NSWindow_canBecomeKey));
    fbase.im(w, "isVisible", "c16@0:8", base.fn_addr(quasar_NSWindow_isVisible));
    fbase.im(w, "isKeyWindow", "c16@0:8", base.fn_addr(quasar_NSWindow_isKeyWindow));
    fbase.im(w, "isMainWindow", "c16@0:8", base.fn_addr(quasar_NSWindow_isMainWindow));
    fbase.im(w, "becomeKeyWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_becomeKeyWindow));
    fbase.im(w, "resignKeyWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_resignKeyWindow));
    fbase.im(w, "becomeMainWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_becomeMainWindow));
    fbase.im(w, "resignMainWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_resignMainWindow));
    fbase.im(w, "makeKeyWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_makeKeyWindow));
    fbase.im(w, "makeMainWindow", "v16@0:8", base.fn_addr(quasar_NSWindow_makeMainWindow));
    fbase.im(w, "orderFront:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_orderFront));
    fbase.im(w, "orderBack:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_orderBack));
    fbase.im(w, "orderOut:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_orderOut));
    fbase.im(w, "orderWindow:relativeTo:", "v32@0:8q16q24", base.fn_addr(quasar_NSWindow_orderWindow));
    fbase.im(w, "orderFrontRegardless", "v16@0:8", base.fn_addr(quasar_NSWindow_orderFrontRegardless));
    fbase.im(w, "makeKeyAndOrderFront:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_makeKeyAndOrderFront));
    fbase.im(w, "close", "v16@0:8", base.fn_addr(quasar_NSWindow_close));
    fbase.im(w, "performClose:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_performClose));
    fbase.im(w, "isReleasedWhenClosed", "c16@0:8", base.fn_addr(quasar_NSWindow_isReleasedWhenClosed));
    fbase.im(w, "setReleasedWhenClosed:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setReleasedWhenClosed));
    fbase.im(w, "miniaturize:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_miniaturize));
    fbase.im(w, "performMiniaturize:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_miniaturize));
    fbase.im(w, "deminiaturize:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_deminiaturize));
    fbase.im(w, "isMiniaturized", "c16@0:8", base.fn_addr(quasar_NSWindow_isMiniaturized));
    fbase.im(w, "zoom:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_zoom));
    fbase.im(w, "performZoom:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_zoom));
    fbase.im(w, "isZoomed", "c16@0:8", base.fn_addr(quasar_NSWindow_isZoomed));
    fbase.im(w, "firstResponder", "@16@0:8", base.fn_addr(quasar_NSWindow_firstResponder));
    fbase.im(w, "makeFirstResponder:", "c24@0:8@16", base.fn_addr(quasar_NSWindow_makeFirstResponder));
    fbase.im(w, "selectNextKeyView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_selectNextKeyView));
    fbase.im(w, "selectPreviousKeyView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_selectPreviousKeyView));
    fbase.im(w, "selectKeyViewFollowingView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_selectKeyViewFollowingView));
    fbase.im(w, "selectKeyViewPrecedingView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_selectKeyViewPrecedingView));
    fbase.im(w, "initialFirstResponder", "@16@0:8", base.fn_addr(quasar_NSWindow_initialFirstResponder));
    fbase.im(w, "setInitialFirstResponder:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setInitialFirstResponder));
    fbase.im(w, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSWindow_yes));
    fbase.im(w, "display", "v16@0:8", base.fn_addr(quasar_NSWindow_display));
    fbase.im(w, "displayIfNeeded", "v16@0:8", base.fn_addr(quasar_NSWindow_displayIfNeeded));
    fbase.im(w, "viewsNeedDisplay", "c16@0:8", base.fn_addr(quasar_NSWindow_viewsNeedDisplay));
    fbase.im(w, "setViewsNeedDisplay:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setViewsNeedDisplay));
    fbase.im(w, "isAutodisplay", "c16@0:8", base.fn_addr(quasar_NSWindow_isAutodisplay));
    fbase.im(w, "setAutodisplay:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setAutodisplay));
    fbase.im(w, "graphicsContext", "@16@0:8", base.fn_addr(quasar_NSWindow_graphicsContext));
    fbase.im(w, "title", "@16@0:8", base.fn_addr(quasar_NSWindow_title));
    fbase.im(w, "setTitle:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setTitle));
    fbase.im(w, "delegate", "@16@0:8", base.fn_addr(quasar_NSWindow_delegate));
    fbase.im(w, "setDelegate:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setDelegate));
    fbase.im(w, "windowNumber", "q16@0:8", base.fn_addr(quasar_NSWindow_windowNumber));
    fbase.im(w, "level", "q16@0:8", base.fn_addr(quasar_NSWindow_level));
    fbase.im(w, "setLevel:", "v24@0:8q16", base.fn_addr(quasar_NSWindow_setLevel));
    fbase.im(w, "frameAutosaveName", "@16@0:8", base.fn_addr(quasar_NSWindow_frameAutosaveName));
    fbase.im(w, "setFrameAutosaveName:", "c24@0:8@16", base.fn_addr(quasar_NSWindow_setFrameAutosaveName));
    fbase.im(w, "saveFrameUsingName:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_saveFrameUsingName));
    fbase.im(w, "setFrameUsingName:", "c24@0:8@16", base.fn_addr(quasar_NSWindow_setFrameUsingName));
    fbase.im(w, "setFrameUsingName:force:", "c28@0:8@16c24", base.fn_addr(quasar_NSWindow_setFrameUsingNameForce));
    fbase.cm(w, "removeFrameUsingName:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_removeFrameUsingName));
    fbase.im(w, "stringWithSavedFrame", "@16@0:8", base.fn_addr(quasar_NSWindow_stringWithSavedFrame));
    fbase.im(w, "setFrameFromString:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setFrameFromString));
    fbase.im(w, "backgroundColor", "@16@0:8", base.fn_addr(quasar_NSWindow_backgroundColor));
    fbase.im(w, "setBackgroundColor:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setBackgroundColor));
    fbase.im(w, "isOpaque", "c16@0:8", base.fn_addr(quasar_NSWindow_isOpaque));
    fbase.im(w, "setOpaque:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setOpaque));
    fbase.im(w, "alphaValue", "d16@0:8", base.fn_addr(quasar_NSWindow_alphaValue));
    fbase.im(w, "setAlphaValue:", "v24@0:8d16", base.fn_addr(quasar_NSWindow_setAlphaValue));
    fbase.im(w, "hasShadow", "c16@0:8", base.fn_addr(quasar_NSWindow_hasShadow));
    fbase.im(w, "setHasShadow:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setHasShadow));
    fbase.im(w, "minSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSWindow_minSize));
    fbase.im(w, "toggleFullScreen:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_toggleFullScreen));
    fbase.im(w, "setMinSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSWindow_setMinSize));
    fbase.im(w, "maxSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSWindow_maxSize));
    fbase.im(w, "setMaxSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSWindow_setMaxSize));
    fbase.im(w, "contentMinSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSWindow_contentMinSize));
    fbase.im(w, "setContentMinSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSWindow_setContentMinSize));
    fbase.im(w, "acceptsMouseMovedEvents", "c16@0:8", base.fn_addr(quasar_NSWindow_acceptsMouseMoved));
    fbase.im(w, "setAcceptsMouseMovedEvents:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setAcceptsMouseMoved));
    fbase.im(w, "ignoresMouseEvents", "c16@0:8", base.fn_addr(quasar_NSWindow_ignoresMouse));
    fbase.im(w, "setIgnoresMouseEvents:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setIgnoresMouse));
    fbase.im(w, "appearance", "@16@0:8", base.fn_addr(quasar_NSWindow_appearance));
    fbase.im(w, "setAppearance:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setAppearance));
    fbase.im(w, "effectiveAppearance", "@16@0:8", base.fn_addr(quasar_NSWindow_effectiveAppearance));
    fbase.im(w, "identifier", "@16@0:8", base.fn_addr(quasar_NSWindow_identifier));
    fbase.im(w, "setIdentifier:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setIdentifier));
    fbase.im(w, "collectionBehavior", "Q16@0:8", base.fn_addr(quasar_NSWindow_collectionBehavior));
    fbase.im(w, "setCollectionBehavior:", "v24@0:8Q16", base.fn_addr(quasar_NSWindow_setCollectionBehavior));
    fbase.im(w, "representedURL", "@16@0:8", base.fn_addr(quasar_NSWindow_representedURL));
    fbase.im(w, "isDocumentEdited", "c16@0:8", base.fn_addr(quasar_NSWindow_isDocumentEdited));
    fbase.im(w, "preventsApplicationTerminationWhenModal", "c16@0:8", base.fn_addr(quasar_NSWindow_preventsTermination));
    fbase.im(w, "setPreventsApplicationTerminationWhenModal:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setPreventsTermination));
    fbase.im(w, "setDocumentEdited:", "v20@0:8c16", base.fn_addr(quasar_NSWindow_setDocumentEdited));
    fbase.im(w, "setRepresentedURL:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_setRepresentedURL));
    fbase.im(w, "windowController", "@16@0:8", base.fn_addr(quasar_NSWindow_nil));
    fbase.im(w, "toolbar", "@16@0:8", base.fn_addr(quasar_NSWindow_nil));
    fbase.im(w, "isOnActiveSpace", "c16@0:8", base.fn_addr(quasar_NSWindow_yes));
    fbase.cm(w, "windowNumbersWithOptions:", "@24@0:8Q16", base.fn_addr(quasar_NSWindow_windowNumbers));
    fbase.cm(w, "windowNumberAtPoint:belowWindowWithWindowNumber:", "q40@0:8{CGPoint=dd}16q32", base.fn_addr(quasar_NSWindow_windowNumberAtPoint));

    fbase.cm(sc, "mainScreen", "@16@0:8", base.fn_addr(quasar_NSScreen_mainScreen));
    fbase.cm(sc, "deepestScreen", "@16@0:8", base.fn_addr(quasar_NSScreen_mainScreen));
    fbase.cm(sc, "screens", "@16@0:8", base.fn_addr(quasar_NSScreen_screens));
    fbase.im(sc, "frame", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSScreen_frame));
    fbase.im(sc, "visibleFrame", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSScreen_visibleFrame));
    fbase.im(sc, "backingScaleFactor", "d16@0:8", base.fn_addr(quasar_NSScreen_one));
    fbase.im(sc, "localizedName", "@16@0:8", base.fn_addr(quasar_NSScreen_name));
    fbase.im(sc, "depth", "i16@0:8", base.fn_addr(quasar_NSScreen_depth));
    fbase.im(sc, "deviceDescription", "@16@0:8", base.fn_addr(quasar_NSScreen_description));

    for (u32 i = 0; i < NCURSORS; i++) {
        unsafe { CURSOR_SELS[usize(i)] = classes.sel_intern_str(cursor_name(i)); }
        fbase.cm(cu, cursor_name(i), "@16@0:8", base.fn_addr(quasar_NSCursor_system));
    }
    fbase.im(cu, "initWithImage:hotSpot:", "@40@0:8@16{CGPoint=dd}24", base.fn_addr(quasar_NSCursor_initWithImage));
    fbase.im(cu, "dealloc", "v16@0:8", base.fn_addr(quasar_NSCursor_dealloc));
    fbase.im(cu, "image", "@16@0:8", base.fn_addr(quasar_NSCursor_image));
    fbase.im(cu, "hotSpot", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSCursor_hotSpot));
    fbase.im(cu, "set", "v16@0:8", base.fn_addr(quasar_NSCursor_set));
    fbase.im(cu, "push", "v16@0:8", base.fn_addr(quasar_NSCursor_push));
    fbase.im(cu, "pop", "v16@0:8", base.fn_addr(quasar_NSCursor_pop));
    fbase.cm(cu, "currentCursor", "@16@0:8", base.fn_addr(quasar_NSCursor_currentCursor));
    fbase.cm(cu, "currentSystemCursor", "@16@0:8", base.fn_addr(quasar_NSCursor_currentCursor));
    fbase.cm(cu, "pop", "v16@0:8", base.fn_addr(quasar_NSCursor_classPop));
    fbase.cm(cu, "hide", "v16@0:8", base.fn_addr(quasar_NSCursor_hide));
    fbase.cm(cu, "unhide", "v16@0:8", base.fn_addr(quasar_NSCursor_unhide));
    fbase.cm(cu, "setHiddenUntilMouseMoves:", "v20@0:8c16", base.fn_addr(quasar_NSCursor_setHiddenUntilMouseMoves));
}
