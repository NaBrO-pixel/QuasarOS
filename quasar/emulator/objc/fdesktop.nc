// emulator.objc.fdesktop: Foundation's classes for desktop services that
// Quasar answers without the desktop service (docs/REAL_APPLICATIONS.md
// RD-10, R4c), after Apple's documentation of each class.
//
// - NSUserNotification: a title, subtitle, informative text, sound name,
//   identifier and user info, kept as set (strings are copied); after
//   delivery, deliveryDate and actualDeliveryDate are the time it was
//   delivered, and isPresented is YES.
// - NSUserNotificationCenter: +defaultUserNotificationCenter (one per
//   process), a delegate (not retained), deliverNotification:,
//   deliveredNotifications, removeDeliveredNotification:,
//   removeAllDeliveredNotifications. Quasar shows no desktop notification
//   yet (planned): delivering one writes it to the log ("NSUserNotification:
//   TITLE: TEXT") and keeps it among the delivered notifications; the
//   delegate's userNotificationCenter:didDeliverNotification: is sent when
//   it implements it.
// - NSUserNotificationDefaultSoundName: Apple does not document its value;
//   Quasar's is the name itself. No sound is played.
// - NSAppleEventManager: +sharedAppleEventManager, and handlers set with
//   setEventHandler:andSelector:forEventClass:andEventID: and removed with
//   removeEventHandlerForEventClass:andEventID: (a handler is kept, not
//   retained, per class and ID; a new one replaces the old). Quasar
//   receives no Apple events, so no handler is ever called;
//   currentAppleEvent is nil.
// - NSURLRequest: +requestWithURL:, -initWithURL:, URL, copies (itself).
//   Nothing loads requests in Quasar (no URL loading system); they are
//   made to be passed around.
@mode(controlled) module emulator.objc.fdesktop;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.date;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.foundation;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// NSUserNotification: isa, +8 title, +16 subtitle, +24 informative text,
// +32 sound name, +40 identifier, +48 user info, +56 delivery date, +64
// actual delivery date, +72 presented.
constexpr u64 N_TITLE = 8;
constexpr u64 N_SUBTITLE = 16;
constexpr u64 N_TEXT = 24;
constexpr u64 N_SOUND = 32;
constexpr u64 N_IDENTIFIER = 40;
constexpr u64 N_INFO = 48;
constexpr u64 N_DATE = 56;
constexpr u64 N_ACTUAL = 64;
constexpr u64 N_PRESENTED = 72;
constexpr u32 NOTE_SIZE = 80;

// NSUserNotificationCenter: isa, +8 delegate, +16 the delivered array.
constexpr u64 C_DELEGATE = 8;
constexpr u64 C_DELIVERED = 16;
constexpr u32 CENTER_SIZE = 24;

// NSAppleEventManager: isa, then MAX_HANDLERS of (class<<32 | id, handler, selector).
constexpr u32 MAX_HANDLERS = 32;
constexpr u32 MANAGER_SIZE = 8 + 32 * 24;

// NSURLRequest: isa, +8 URL.
constexpr u32 REQUEST_SIZE = 16;

static u64 NOTE_CLASS = 0;
static u64 CENTER_CLASS = 0;
static u64 MANAGER_CLASS = 0;
static u64 REQUEST_CLASS = 0;
static u64 CENTER = 0;
static u64 MANAGER = 0;
static u64 SOUND_NAME = 0;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return classes.rd(o + off); }
void wr(u64 o, u64 off, u64 v) { classes.wr(o + off, v); }

// Stores a copy of v (strings, the user info) at o+off.
void put_copy(u64 o, u64 off, u64 v) {
    u64 c = v != 0 ? dispatch.send0(v, sel("copy")) : 0;
    u64 old = rd(o, off);
    wr(o, off, c);
    if (old != 0) fbase.release(old);
}
void put_retained(u64 o, u64 off, u64 v) {
    if (v != 0) fbase.retain(v);
    u64 old = rd(o, off);
    wr(o, off, v);
    if (old != 0) fbase.release(old);
}

// ---- NSUserNotification ---------------------------------------------------------------------

public extern "C" u64 quasar_NSUserNotification_title(u64 n, u64 cmd) { return rd(n, N_TITLE); }
public extern "C" void quasar_NSUserNotification_setTitle(u64 n, u64 cmd, u64 v) { put_copy(n, N_TITLE, v); }
public extern "C" u64 quasar_NSUserNotification_subtitle(u64 n, u64 cmd) { return rd(n, N_SUBTITLE); }
public extern "C" void quasar_NSUserNotification_setSubtitle(u64 n, u64 cmd, u64 v) { put_copy(n, N_SUBTITLE, v); }
public extern "C" u64 quasar_NSUserNotification_informativeText(u64 n, u64 cmd) { return rd(n, N_TEXT); }
public extern "C" void quasar_NSUserNotification_setInformativeText(u64 n, u64 cmd, u64 v) { put_copy(n, N_TEXT, v); }
public extern "C" u64 quasar_NSUserNotification_soundName(u64 n, u64 cmd) { return rd(n, N_SOUND); }
public extern "C" void quasar_NSUserNotification_setSoundName(u64 n, u64 cmd, u64 v) { put_copy(n, N_SOUND, v); }
public extern "C" u64 quasar_NSUserNotification_identifier(u64 n, u64 cmd) { return rd(n, N_IDENTIFIER); }
public extern "C" void quasar_NSUserNotification_setIdentifier(u64 n, u64 cmd, u64 v) { put_copy(n, N_IDENTIFIER, v); }
public extern "C" u64 quasar_NSUserNotification_userInfo(u64 n, u64 cmd) { return rd(n, N_INFO); }
public extern "C" void quasar_NSUserNotification_setUserInfo(u64 n, u64 cmd, u64 v) { put_copy(n, N_INFO, v); }
public extern "C" u64 quasar_NSUserNotification_deliveryDate(u64 n, u64 cmd) { return rd(n, N_DATE); }
public extern "C" u64 quasar_NSUserNotification_actualDeliveryDate(u64 n, u64 cmd) { return rd(n, N_ACTUAL); }
public extern "C" u64 quasar_NSUserNotification_isPresented(u64 n, u64 cmd) { return rd(n, N_PRESENTED) != 0 ? 1 : 0; }
public extern "C" void quasar_NSUserNotification_dealloc(u64 n, u64 cmd) {
    u64[8] offs = {N_TITLE, N_SUBTITLE, N_TEXT, N_SOUND, N_IDENTIFIER, N_INFO, N_DATE, N_ACTUAL};
    for (usize i = 0; i < 8; i++) {
        u64 o = rd(n, offs[i]);
        if (o != 0) fbase.release(o);
    }
    nsobject.dispose(n);
}

// ---- NSUserNotificationCenter ---------------------------------------------------------------

public extern "C" u64 quasar_NSUserNotificationCenter_default(u64 c, u64 cmd) {
    unsafe {
        if (CENTER == 0) {
            u64 x = nsobject.create(CENTER_CLASS, 0);
            wr(x, C_DELIVERED, array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks()));
            CENTER = x;
        }
        return CENTER;
    }
}
public extern "C" u64 quasar_NSUserNotificationCenter_delegate(u64 c, u64 cmd) { return rd(c, C_DELEGATE); }
public extern "C" void quasar_NSUserNotificationCenter_setDelegate(u64 c, u64 cmd, u64 d) { wr(c, C_DELEGATE, d); }

public extern "C" void quasar_NSUserNotificationCenter_deliver(u64 c, u64 cmd, u64 n) {
    u64 nc = 0;
    unsafe { nc = NOTE_CLASS; }
    if (n == 0 || !fbase.kind_of(n, nc)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUserNotificationCenter deliverNotification:]: not an NSUserNotification");
    }
    u64 now = date.quasar_CFDateCreate(0, object.quasar_CFAbsoluteTimeGetCurrent());
    put_retained(n, N_DATE, now);
    put_retained(n, N_ACTUAL, now);
    object.release(now);
    wr(n, N_PRESENTED, 1);
    u64 line = string.empty_mutable();
    string.append_str(line, "NSUserNotification: ");
    u64 t = rd(n, N_TITLE);
    if (t != 0) string.append(line, t);
    u64 x = rd(n, N_TEXT);
    if (x != 0) {
        string.append_str(line, ": ");
        string.append(line, x);
    }
    string.append_str(line, " (Quasar shows no desktop notifications yet)");
    foundation.log_string(line);
    object.release(line);
    array.quasar_CFArrayAppendValue(rd(c, C_DELIVERED), n);
    u64 d = rd(c, C_DELEGATE);
    u64 s = sel("userNotificationCenter:didDeliverNotification:");
    if (d != 0 && dispatch.responds(d, s) != 0) { u64 r = dispatch.send2(d, s, c, n); }
}
public extern "C" u64 quasar_NSUserNotificationCenter_delivered(u64 c, u64 cmd) {
    return fbase.ar(array.quasar_CFArrayCreateCopy(0, rd(c, C_DELIVERED)));
}
public extern "C" void quasar_NSUserNotificationCenter_remove(u64 c, u64 cmd, u64 n) {
    u64 a = rd(c, C_DELIVERED);
    i64 k = array.quasar_CFArrayGetCount(a);
    for (i64 i = k - 1; i >= 0; i--) {
        if (array.quasar_CFArrayGetValueAtIndex(a, i) == n) array.quasar_CFArrayRemoveValueAtIndex(a, i);
    }
}
public extern "C" void quasar_NSUserNotificationCenter_removeAll(u64 c, u64 cmd) {
    array.quasar_CFArrayRemoveAllValues(rd(c, C_DELIVERED));
}

// ---- NSAppleEventManager --------------------------------------------------------------------

public extern "C" u64 quasar_NSAppleEventManager_shared(u64 c, u64 cmd) {
    unsafe {
        if (MANAGER == 0) MANAGER = nsobject.create(MANAGER_CLASS, 0);
        return MANAGER;
    }
}
u64 slot(u64 m, u32 i) { return m + 8 + u64(i) * 24; }
u64 event_key(u64 cls, u64 id) { return ((cls & 0xffffffff) << 32) | (id & 0xffffffff); }
public extern "C" void quasar_NSAppleEventManager_setHandler(u64 m, u64 cmd, u64 h, u64 s, u64 cls, u64 id) {
    u64 k = event_key(cls, id);
    u32 free_slot = MAX_HANDLERS;
    for (u32 i = 0; i < MAX_HANDLERS; i++) {
        u64 p = slot(m, i);
        if (base.load64(p + 8) != 0 && base.load64(p) == k) {
            base.store64(p + 8, h);
            base.store64(p + 16, s);
            return;
        }
        if (base.load64(p + 8) == 0 && free_slot == MAX_HANDLERS) free_slot = i;
    }
    if (h == 0) return;
    if (free_slot == MAX_HANDLERS) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSAppleEventManager setEventHandler:andSelector:forEventClass:andEventID:]: more than 32 handlers (Quasar's limit)");
    }
    u64 p = slot(m, free_slot);
    base.store64(p, k);
    base.store64(p + 8, h);
    base.store64(p + 16, s);
}
public extern "C" void quasar_NSAppleEventManager_removeHandler(u64 m, u64 cmd, u64 cls, u64 id) {
    u64 k = event_key(cls, id);
    for (u32 i = 0; i < MAX_HANDLERS; i++) {
        u64 p = slot(m, i);
        if (base.load64(p + 8) != 0 && base.load64(p) == k) {
            base.store64(p, 0);
            base.store64(p + 8, 0);
            base.store64(p + 16, 0);
        }
    }
}
public extern "C" u64 quasar_NSAppleEventManager_currentAppleEvent(u64 m, u64 cmd) { return 0; }
// ---- NSURLRequest ----------------------------------------------------------------------------

public extern "C" u64 quasar_NSURLRequest_initWithURL(u64 r, u64 cmd, u64 u) {
    if (u != 0 && !fbase.kind_of(u, classes.find_class("NSURL"))) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSURLRequest initWithURL:]: not an NSURL");
    }
    put_retained(r, 8, u);
    return r;
}
public extern "C" u64 quasar_NSURLRequest_requestWithURL(u64 c, u64 cmd, u64 u) {
    u64 r = nsobject.create(c, 0);
    return fbase.ar(quasar_NSURLRequest_initWithURL(r, cmd, u));
}
public extern "C" u64 quasar_NSURLRequest_URL(u64 r, u64 cmd) { return rd(r, 8); }
public extern "C" u64 quasar_NSURLRequest_copyWithZone(u64 r, u64 cmd, u64 z) { return fbase.retain(r); }
public extern "C" void quasar_NSURLRequest_dealloc(u64 r, u64 cmd) {
    u64 u = rd(r, 8);
    if (u != 0) fbase.release(u);
    nsobject.dispose(r);
}

// ---- exports and installation -------------------------------------------------------------

public constexpr u32 COUNT = 9;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSUserNotification";
        case 1: return "_OBJC_METACLASS_$_NSUserNotification";
        case 2: return "_OBJC_CLASS_$_NSUserNotificationCenter";
        case 3: return "_OBJC_METACLASS_$_NSUserNotificationCenter";
        case 4: return "_OBJC_CLASS_$_NSAppleEventManager";
        case 5: return "_OBJC_METACLASS_$_NSAppleEventManager";
        case 6: return "_OBJC_CLASS_$_NSURLRequest";
        case 7: return "_OBJC_METACLASS_$_NSURLRequest";
        default: return "_NSUserNotificationDefaultSoundName";
    }
}
u64 class_at(u32 i) {
    unsafe {
        if (i == 0) return NOTE_CLASS;
        if (i == 1) return CENTER_CLASS;
        if (i == 2) return MANAGER_CLASS;
        return REQUEST_CLASS;
    }
}
public u64 address(u32 i) {
    if (i == 8) unsafe { return u64(addr(&SOUND_NAME)); }
    u64 c = class_at(i / 2);
    if (c == 0) return 0;
    return i % 2 == 0 ? c : classes.isa(c);
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}
public bool is_data(str n) { return lookup(n).is_some(); }

void getset(u64 c, str get, str set, u64 g, u64 s) {
    fbase.im(c, get, "@16@0:8", g);
    fbase.im(c, set, "v24@0:8@16", s);
}

public void install() {
    unsafe {
        u64 s = string.from_str("NSUserNotificationDefaultSoundName");
        base.store32(s + 12, 0xffffffff);   // immortal
        SOUND_NAME = s;
    }
    u64 root = nsobject.class_object();
    u64 note = fbase.define("NSUserNotification", root, 0, NOTE_SIZE);
    u64 center = fbase.define("NSUserNotificationCenter", root, 0, CENTER_SIZE);
    u64 manager = fbase.define("NSAppleEventManager", root, 0, MANAGER_SIZE);
    u64 request = fbase.define("NSURLRequest", root, 0, REQUEST_SIZE);
    unsafe {
        NOTE_CLASS = note;
        CENTER_CLASS = center;
        MANAGER_CLASS = manager;
        REQUEST_CLASS = request;
    }
    getset(note, "title", "setTitle:", base.fn_addr(quasar_NSUserNotification_title), base.fn_addr(quasar_NSUserNotification_setTitle));
    getset(note, "subtitle", "setSubtitle:", base.fn_addr(quasar_NSUserNotification_subtitle), base.fn_addr(quasar_NSUserNotification_setSubtitle));
    getset(note, "informativeText", "setInformativeText:", base.fn_addr(quasar_NSUserNotification_informativeText), base.fn_addr(quasar_NSUserNotification_setInformativeText));
    getset(note, "soundName", "setSoundName:", base.fn_addr(quasar_NSUserNotification_soundName), base.fn_addr(quasar_NSUserNotification_setSoundName));
    getset(note, "identifier", "setIdentifier:", base.fn_addr(quasar_NSUserNotification_identifier), base.fn_addr(quasar_NSUserNotification_setIdentifier));
    getset(note, "userInfo", "setUserInfo:", base.fn_addr(quasar_NSUserNotification_userInfo), base.fn_addr(quasar_NSUserNotification_setUserInfo));
    fbase.im(note, "deliveryDate", "@16@0:8", base.fn_addr(quasar_NSUserNotification_deliveryDate));
    fbase.im(note, "actualDeliveryDate", "@16@0:8", base.fn_addr(quasar_NSUserNotification_actualDeliveryDate));
    fbase.im(note, "isPresented", "c16@0:8", base.fn_addr(quasar_NSUserNotification_isPresented));
    fbase.im(note, "dealloc", "v16@0:8", base.fn_addr(quasar_NSUserNotification_dealloc));

    fbase.cm(center, "defaultUserNotificationCenter", "@16@0:8", base.fn_addr(quasar_NSUserNotificationCenter_default));
    getset(center, "delegate", "setDelegate:", base.fn_addr(quasar_NSUserNotificationCenter_delegate), base.fn_addr(quasar_NSUserNotificationCenter_setDelegate));
    fbase.im(center, "deliverNotification:", "v24@0:8@16", base.fn_addr(quasar_NSUserNotificationCenter_deliver));
    fbase.im(center, "deliveredNotifications", "@16@0:8", base.fn_addr(quasar_NSUserNotificationCenter_delivered));
    fbase.im(center, "removeDeliveredNotification:", "v24@0:8@16", base.fn_addr(quasar_NSUserNotificationCenter_remove));
    fbase.im(center, "removeAllDeliveredNotifications", "v16@0:8", base.fn_addr(quasar_NSUserNotificationCenter_removeAll));

    fbase.cm(manager, "sharedAppleEventManager", "@16@0:8", base.fn_addr(quasar_NSAppleEventManager_shared));
    fbase.im(manager, "setEventHandler:andSelector:forEventClass:andEventID:", "v40@0:8@16:24I32I36", base.fn_addr(quasar_NSAppleEventManager_setHandler));
    fbase.im(manager, "removeEventHandlerForEventClass:andEventID:", "v24@0:8I16I20", base.fn_addr(quasar_NSAppleEventManager_removeHandler));
    fbase.im(manager, "currentAppleEvent", "@16@0:8", base.fn_addr(quasar_NSAppleEventManager_currentAppleEvent));

    fbase.cm(request, "requestWithURL:", "@24@0:8@16", base.fn_addr(quasar_NSURLRequest_requestWithURL));
    fbase.im(request, "initWithURL:", "@24@0:8@16", base.fn_addr(quasar_NSURLRequest_initWithURL));
    fbase.im(request, "URL", "@16@0:8", base.fn_addr(quasar_NSURLRequest_URL));
    fbase.im(request, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSURLRequest_copyWithZone));
    fbase.im(request, "dealloc", "v16@0:8", base.fn_addr(quasar_NSURLRequest_dealloc));
}
