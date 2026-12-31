// emulator.libraries.frameworks: the macOS frameworks Quasar provides,
// by install name, and the symbols each one exports
// (docs/FRAMEWORKS.md §1).
//
// A dependency on one of these install names is served by Quasar's own
// implementation instead of a Mach-O file, as libSystem is. Foundation
// re-exports CoreFoundation, as on macOS, so a program linked only
// against Foundation finds the CF functions through it.
@mode(controlled) module emulator.libraries.frameworks;
import emulator.cocoa.appkit;
import emulator.graphics.bitmap;
import emulator.graphics.color;
import emulator.graphics.coretext;
import emulator.graphics.geometry;
import emulator.graphics.image;
import emulator.graphics.imageio;
import emulator.graphics.path;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.format;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.set;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.error;
import emulator.libraries.cf.uuid;
import emulator.libraries.cf.date;
import emulator.libraries.cf.timezone;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.url;
import emulator.libraries.cf.urlkeys;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.prefs;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.libraries.coreservices;
import emulator.libraries.security;
import emulator.cocoa.webkit;
import emulator.libraries.foundation;
import emulator.libraries.variadic;
import emulator.objc.fclasses;
import emulator.objc.cfattr;
import emulator.objc.fcalendar;
import emulator.objc.fcoder;
import emulator.objc.frunloop;
import emulator.objc.fthread;
import emulator.objc.fkvo;
import emulator.objc.faffine;
import emulator.objc.fgeometry;
import emulator.objc.fscript;
import emulator.objc.fdesktop;
import emulator.objc.fhandle;
import emulator.objc.fundo;
import emulator.objc.ftransform;
import emulator.objc.ftask;
import emulator.objc.fdefaults;
import emulator.objc.ffile;
import emulator.objc.flocale;
import emulator.objc.memory;
import emulator.core.text;
import emulator.system.host;
import std.io;
import emulator.objc.fmisc;

public constexpr u32 CORE_FOUNDATION = 0;
public constexpr u32 FOUNDATION = 1;
public constexpr u32 CORE_GRAPHICS = 2;
public constexpr u32 APPKIT = 3;
public constexpr u32 IMAGE_IO = 4;
public constexpr u32 CORE_TEXT = 5;
// Cocoa is an umbrella: it defines nothing itself and re-exports AppKit
// and Foundation (and so CoreFoundation). Apple's Cocoa also includes
// Core Data, which Quasar does not provide (REAL_APPLICATIONS.md RD-4).
public constexpr u32 COCOA = 6;
// CoreServices: the Launch Services and type-identifier subset of
// libraries/coreservices.nc (REAL_APPLICATIONS.md R3).
public constexpr u32 CORE_SERVICES = 7;
// Security: Authorization Services, which grant no right
// (libraries/security.nc, REAL_APPLICATIONS.md RD-9).
public constexpr u32 SECURITY = 8;
// WebKit: WebView and WebPreferences for nibs, refusing web content
// (cocoa/webkit.nc, REAL_APPLICATIONS.md RD-5).
public constexpr u32 WEBKIT = 9;
public constexpr u32 COUNT = 10;

public str<'static> install_name(u32 id) {
    if (id == CORE_FOUNDATION) return "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation";
    if (id == FOUNDATION) return "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation";
    if (id == CORE_GRAPHICS) return "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics";
    if (id == IMAGE_IO) return "/System/Library/Frameworks/ImageIO.framework/Versions/A/ImageIO";
    if (id == CORE_TEXT) return "/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText";
    if (id == COCOA) return "/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa";
    if (id == CORE_SERVICES) return coreservices.install_name();
    if (id == SECURITY) return security.install_name();
    if (id == WEBKIT) return webkit.install_name();
    return "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit";
}

public str<'static> name(u32 id) {
    if (id == CORE_FOUNDATION) return "CoreFoundation";
    if (id == FOUNDATION) return "Foundation";
    if (id == CORE_GRAPHICS) return "CoreGraphics";
    if (id == IMAGE_IO) return "ImageIO";
    if (id == CORE_TEXT) return "CoreText";
    if (id == COCOA) return "Cocoa";
    if (id == CORE_SERVICES) return "CoreServices";
    if (id == SECURITY) return "Security";
    if (id == WEBKIT) return "WebKit";
    return "AppKit";
}

public optional<u32> find(str install) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(install_name(i), install)) return some(i);
    }
    return none;
}

static bool READY = false;

// Registers the types and fills the data symbols (once, before a guest
// runs: at load time, single-threaded).
public void init() {
    unsafe {
        if (READY) return;
        READY = true;
    }
    object.init();
    string.init();
    number.init();
    data.init();
    array.init();
    dictionary.init();
    set.init();
    charset.init();
    error.init();
    uuid.init();
    date.init();
    timezone.init();
    calendar.init();
    locale.init();
    url.init();
    urlkeys.init();
    bundle.init();
    prefs.init();
    runloop.init();
    geometry.init();
    color.init();
    path.init();
    image.init();
    imageio.init();
    bitmap.init();
    coretext.init();
    coreservices.init();
    // Foundation's classes over the CF types (docs/OBJC_RUNTIME.md §7, O5).
    fclasses.init();
    // The leak check (docs/FOUNDATION.md §4): with QUASAR_LEAK_CHECK=1,
    // the objects still alive are reported on stderr when the process exits.
    if (host.env("QUASAR_LEAK_CHECK") is some(v)) {
        if (text.equals(v, "1")) {
            unsafe { atexit(quasar_leak_report); }
        }
    }
}

extern "C" {
    c_int atexit(@callconv(c) void fn() f);
}

extern "C" void quasar_leak_report() {
    io.eprintln("quasar: live objects at exit: CoreFoundation {}, Objective-C {}", base.live_objects(), memory.live());
}

optional<u64> core_foundation(str n) {
    if (object.lookup(n) is some(a)) return some(a);
    if (urlkeys.lookup(n) is some(a)) return some(a);
    if (string.lookup(n) is some(a)) return some(a);
    if (number.lookup(n) is some(a)) return some(a);
    if (data.lookup(n) is some(a)) return some(a);
    if (array.lookup(n) is some(a)) return some(a);
    if (dictionary.lookup(n) is some(a)) return some(a);
    if (set.lookup(n) is some(a)) return some(a);
    if (charset.lookup(n) is some(a)) return some(a);
    if (error.lookup(n) is some(a)) return some(a);
    if (uuid.lookup(n) is some(a)) return some(a);
    if (date.lookup(n) is some(a)) return some(a);
    if (timezone.lookup(n) is some(a)) return some(a);
    if (calendar.lookup(n) is some(a)) return some(a);
    if (locale.lookup(n) is some(a)) return some(a);
    if (url.lookup(n) is some(a)) return some(a);
    if (bundle.lookup(n) is some(a)) return some(a);
    if (plist.lookup(n) is some(a)) return some(a);
    if (prefs.lookup(n) is some(a)) return some(a);
    if (runloop.lookup(n) is some(a)) return some(a);
    if (cfattr.lookup(n) is some(a)) return some(a);
    if (fmisc.empty_lookup(n) is some(a)) return some(a);
    if (format.lookup(n) is some(a)) return some(a);
    return variadic.core_foundation(n);
}

// Whether n names a class or metaclass object.
bool class_symbol(str n) {
    return starts(n, "_OBJC_CLASS_$_") || starts(n, "_OBJC_METACLASS_$_");
}

// The address of symbol n in framework id.
public optional<u64> resolve(u32 id, str n) {
    init();
    if (id == CORE_FOUNDATION) {
        if (core_foundation(n) is some(a)) return some(a);
        // Binaries bind Foundation's common classes through CoreFoundation's
        // install name; Quasar has one class whichever name finds it
        // (REAL_APPLICATIONS.md RD-6).
        if (class_symbol(n)) return resolve(FOUNDATION, n);
        return none;
    }
    if (id == COCOA) {
        if (appkit.lookup(n) is some(a)) return some(a);
        return resolve(FOUNDATION, n);
    }
    if (id == FOUNDATION) {
        if (foundation.lookup(n) is some(a)) return some(a);
        if (variadic.foundation(n) is some(a)) return some(a);
        if (fclasses.lookup(n) is some(a)) return some(a);
        if (fmisc.lookup(n) is some(a)) return some(a);
        if (fcalendar.lookup(n) is some(a)) return some(a);
        if (flocale.lookup(n) is some(a)) return some(a);
        if (ffile.lookup(n) is some(a)) return some(a);
        if (fdefaults.lookup(n) is some(a)) return some(a);
        if (fcoder.lookup(n) is some(a)) return some(a);
        if (fscript.lookup(n) is some(a)) return some(a);
        if (fdesktop.lookup(n) is some(a)) return some(a);
        if (fhandle.lookup(n) is some(a)) return some(a);
        if (frunloop.lookup(n) is some(a)) return some(a);
        if (fthread.lookup(n) is some(a)) return some(a);
        if (fkvo.lookup(n) is some(a)) return some(a);
        if (fundo.lookup(n) is some(a)) return some(a);
        if (ftransform.lookup(n) is some(a)) return some(a);
        if (ftask.lookup(n) is some(a)) return some(a);
        if (faffine.lookup(n) is some(a)) return some(a);
        if (fgeometry.lookup(n) is some(a)) return some(a);
        return core_foundation(n);   // re-exported
    }
    if (id == CORE_GRAPHICS) {
        if (geometry.lookup(n) is some(a)) return some(a);
        if (color.lookup(n) is some(a)) return some(a);
        if (path.lookup(n) is some(a)) return some(a);
        if (image.lookup(n) is some(a)) return some(a);
        return bitmap.lookup(n);
    }
    if (id == IMAGE_IO) return imageio.lookup(n);
    if (id == CORE_TEXT) return coretext.lookup(n);
    if (id == CORE_SERVICES) return coreservices.lookup(n);
    if (id == SECURITY) return security.lookup(n);
    if (id == WEBKIT) return webkit.lookup(n);
    return appkit.lookup(n);
}

// Any framework's symbol n (flat namespace lookups).
public optional<u64> any(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (resolve(i, n) is some(a)) return some(a);
    }
    return none;
}

// The symbols each framework defines itself (Foundation's re-exported CF
// symbols are CoreFoundation's), for `quasar deps`, the SDK's link stubs
// and the tests.
public u32 symbol_count(u32 id) {
    if (id == CORE_FOUNDATION) {
        return object.COUNT + string.COUNT + number.COUNT + data.COUNT + array.COUNT + dictionary.COUNT + set.COUNT + charset.COUNT + error.COUNT + uuid.COUNT + date.COUNT + timezone.COUNT + calendar.COUNT + locale.COUNT + url.COUNT + bundle.COUNT + plist.COUNT + prefs.COUNT + runloop.COUNT + cfattr.COUNT + fmisc.NEMPTY + format.COUNT + urlkeys.COUNT + 2;
    }
    if (id == FOUNDATION) return foundation.COUNT + 1 + fclasses.COUNT + fmisc.COUNT + fcalendar.COUNT + flocale.COUNT + ffile.COUNT + fdefaults.COUNT + fcoder.COUNT + frunloop.COUNT + fthread.COUNT + fkvo.COUNT + fundo.COUNT + ftransform.COUNT + ftask.COUNT + faffine.COUNT + fgeometry.COUNT + fscript.COUNT + fdesktop.COUNT + fhandle.COUNT;
    if (id == CORE_GRAPHICS) return geometry.COUNT + color.COUNT + path.COUNT + image.COUNT + bitmap.COUNT;
    if (id == IMAGE_IO) return imageio.COUNT;
    if (id == CORE_TEXT) return coretext.COUNT;
    if (id == COCOA) return 0;
    if (id == CORE_SERVICES) return coreservices.COUNT;
    if (id == SECURITY) return security.COUNT;
    if (id == WEBKIT) return webkit.COUNT;
    return appkit.COUNT;
}

public str<'static> symbol(u32 id, u32 i) {
    u32 k = i;
    if (id == CORE_FOUNDATION) {
        if (k < object.COUNT) return object.name(k);
        k = k - object.COUNT;
        if (k < string.COUNT) return string.name(k);
        k = k - string.COUNT;
        if (k < number.COUNT) return number.name(k);
        k = k - number.COUNT;
        if (k < data.COUNT) return data.name(k);
        k = k - data.COUNT;
        if (k < array.COUNT) return array.name(k);
        k = k - array.COUNT;
        if (k < dictionary.COUNT) return dictionary.name(k);
        k = k - dictionary.COUNT;
        if (k < set.COUNT) return set.name(k);
        k = k - set.COUNT;
        if (k < charset.COUNT) return charset.name(k);
        k = k - charset.COUNT;
        if (k < error.COUNT) return error.name(k);
        k = k - error.COUNT;
        if (k < uuid.COUNT) return uuid.name(k);
        k = k - uuid.COUNT;
        if (k < date.COUNT) return date.name(k);
        k = k - date.COUNT;
        if (k < timezone.COUNT) return timezone.name(k);
        k = k - timezone.COUNT;
        if (k < calendar.COUNT) return calendar.name(k);
        k = k - calendar.COUNT;
        if (k < locale.COUNT) return locale.name(k);
        k = k - locale.COUNT;
        if (k < url.COUNT) return url.name(k);
        k = k - url.COUNT;
        if (k < bundle.COUNT) return bundle.name(k);
        k = k - bundle.COUNT;
        if (k < plist.COUNT) return plist.name(k);
        k = k - plist.COUNT;
        if (k < prefs.COUNT) return prefs.name(k);
        k = k - prefs.COUNT;
        if (k < runloop.COUNT) return runloop.name(k);
        k = k - runloop.COUNT;
        if (k < cfattr.COUNT) return cfattr.name(k);
        k = k - cfattr.COUNT;
        if (k < fmisc.NEMPTY) return fmisc.empty_name(k);
        k = k - fmisc.NEMPTY;
        if (k < format.COUNT) return format.name(k);
        k = k - format.COUNT;
        if (k < urlkeys.COUNT) return urlkeys.name(k);
        k = k - urlkeys.COUNT;
        return k == 0 ? "_CFStringCreateWithFormat" : "_CFStringAppendFormat";
    }
    if (id == FOUNDATION) {
        if (k < foundation.COUNT) return foundation.name(k);
        if (k == foundation.COUNT) return "_NSLog";
        k = k - foundation.COUNT - 1;
        if (k < fclasses.COUNT) return fclasses.name(k);
        k = k - fclasses.COUNT;
        if (k < fmisc.COUNT) return fmisc.name(k);
        k = k - fmisc.COUNT;
        if (k < fcalendar.COUNT) return fcalendar.name(k);
        k = k - fcalendar.COUNT;
        if (k < flocale.COUNT) return flocale.name(k);
        k = k - flocale.COUNT;
        if (k < ffile.COUNT) return ffile.name(k);
        k = k - ffile.COUNT;
        if (k < fdefaults.COUNT) return fdefaults.symbol_name(k);
        k = k - fdefaults.COUNT;
        if (k < fcoder.COUNT) return fcoder.symbol_name(k);
        k = k - fcoder.COUNT;
        if (k < frunloop.COUNT) return frunloop.symbol_name(k);
        k = k - frunloop.COUNT;
        if (k < fthread.COUNT) return fthread.symbol_name(k);
        k = k - fthread.COUNT;
        if (k < fkvo.COUNT) return fkvo.symbol_name(k);
        k = k - fkvo.COUNT;
        if (k < fundo.COUNT) return fundo.symbol_name(k);
        k = k - fundo.COUNT;
        if (k < ftransform.COUNT) return ftransform.symbol_name(k);
        k = k - ftransform.COUNT;
        if (k < ftask.COUNT) return ftask.symbol_name(k);
        k = k - ftask.COUNT;
        if (k < faffine.COUNT) return faffine.symbol_name(k);
        k = k - faffine.COUNT;
        if (k < fgeometry.COUNT) return fgeometry.symbol_name(k);
        k = k - fgeometry.COUNT;
        if (k < fscript.COUNT) return fscript.symbol_name(k);
        k = k - fscript.COUNT;
        if (k < fdesktop.COUNT) return fdesktop.symbol_name(k);
        return fhandle.symbol_name(k - fdesktop.COUNT);
    }
    if (id == CORE_GRAPHICS) {
        if (k < geometry.COUNT) return geometry.name(k);
        k = k - geometry.COUNT;
        if (k < color.COUNT) return color.name(k);
        k = k - color.COUNT;
        if (k < path.COUNT) return path.name(k);
        k = k - path.COUNT;
        if (k < image.COUNT) return image.name(k);
        return bitmap.name(k - image.COUNT);
    }
    if (id == IMAGE_IO) return imageio.name(k);
    if (id == CORE_TEXT) return coretext.name(k);
    if (id == CORE_SERVICES) return coreservices.name(k);
    if (id == SECURITY) return security.name(k);
    if (id == WEBKIT) return webkit.name(k);
    return appkit.name(k);
}

// Whether symbol n of framework id is data (a variable) rather than a
// function, for the SDK's link stubs.
public bool is_data(str n) {
    return fclasses.is_data(n) || coreservices.is_data(n) || webkit.is_data(n) || urlkeys.is_data(n) || color.is_data(n) || imageio.is_data(n) || coretext.is_data(n) || appkit.is_data(n) || fcalendar.lookup(n).is_some() || flocale.lookup(n).is_some() || ffile.lookup(n).is_some() || fdefaults.lookup(n).is_some() || fcoder.lookup(n).is_some() || frunloop.lookup(n).is_some() || fthread.lookup(n).is_some() || fkvo.lookup(n).is_some() || fundo.lookup(n).is_some() || ftransform.lookup(n).is_some() || ftask.lookup(n).is_some() || fgeometry.is_data(n) || fscript.is_data(n) || fdesktop.is_data(n) || fhandle.lookup(n).is_some() || base.same(n, "_OBJC_CLASS_$_NSAffineTransform") || base.same(n, "_OBJC_METACLASS_$_NSAffineTransform") || fmisc.lookup(n).is_some() || fmisc.empty_lookup(n).is_some() || base.same(n, "___CFConstantStringClassReference") || starts(n, "_kCF") || base.same(n, "_CGRectZero") ||
           base.same(n, "_CGPointZero") || base.same(n, "_CGSizeZero") || base.same(n, "_CGRectNull") ||
           base.same(n, "_CGRectInfinite") || base.same(n, "_CGAffineTransformIdentity");
}

bool starts(str s, str p) {
    if (s.len < p.len) return false;
    return base.same(s.sub(0, p.len), p);
}
