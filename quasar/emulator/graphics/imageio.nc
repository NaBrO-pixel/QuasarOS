// emulator.graphics.imageio: ImageIO's image sources and destinations for
// PNG and JPEG (docs/FRAMEWORKS.md §6a, docs/APPKIT.md A2).
//
// PNG is read and written by cairo, JPEG by gdk-pixbuf (graphics/pixbuf.nc).
// A source holds a copy of its bytes; its type comes from the first bytes
// (PNG's signature, or FF D8 FF for JPEG), and it has one image when the
// type is known. The image is decoded when first asked for and kept;
// damaged data gives NULL and the status kCGImageStatusInvalidData.
// Decoded images are in cairo's format (graphics/image.nc). A JPEG is
// written without alpha: partly transparent pixels as they are composited
// over black; kCGImageDestinationLossyCompressionQuality (0...1, default
// 0.9) sets its quality. A destination takes one image.
@mode(controlled) module emulator.graphics.imageio;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.graphics.image;
import emulator.graphics.pixbuf;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int close(c_int fd);
    c_int* __errno_location();
}

public constexpr u64 TYPE_SOURCE = 47;
public constexpr u64 TYPE_DESTINATION = 38;

public constexpr u64 KIND_UNKNOWN = 0;
public constexpr u64 KIND_PNG = 1;
public constexpr u64 KIND_JPEG = 2;

// CGImageSourceStatus.
constexpr i64 STATUS_INVALID_DATA = -4;
constexpr i64 STATUS_UNKNOWN_TYPE = -3;
constexpr i64 STATUS_COMPLETE = 0;

// Strings: the type identifiers and the property keys (data symbols).
constexpr u32 NSTRINGS = 6;
static u64[6] STRINGS = {};
str<'static> string_text(u32 i) {
    switch (i) {
        case 0: return "public.png";
        case 1: return "public.jpeg";
        case 2: return "kCGImageDestinationLossyCompressionQuality";
        case 3: return "PixelWidth";
        case 4: return "PixelHeight";
        case 5: return "HasAlpha";
        default: return "";
    }
}
u64 str_at(u32 i) { unsafe { return STRINGS[usize(i)]; } }

u64 kind_of(u64 type) {
    if (type == 0 || !string.is_string(type)) return KIND_UNKNOWN;
    if (string.equal(type, str_at(0))) return KIND_PNG;
    if (string.equal(type, str_at(1))) return KIND_JPEG;
    return KIND_UNKNOWN;
}

// ---- decoding -----------------------------------------------------------------------------------

// cairo's read callback: closure is {bytes, size, position}.
public extern "C" u32 quasar_imageio_png_read(u64 closure, u64 out, u32 n) {
    u64 pos = base.load64(closure + 16);
    u64 size = base.load64(closure + 8);
    if (u64(n) > size - pos) return 10;   // CAIRO_STATUS_READ_ERROR
    base.copy(out, base.load64(closure) + pos, usize(n));
    base.store64(closure + 16, pos + u64(n));
    return 0;
}

// A new CGImage from n bytes of a PNG or JPEG, or 0.
public u64 decode(u64 kind, u64 bytes, u64 n) {
    if (!cairo.available()) return 0;
    u64 s = 0;
    if (kind == KIND_PNG) {
        u64[3] cursor = {bytes, n, 0};
        unsafe { s = cairo.png_read(base.fn_addr(quasar_imageio_png_read), u64(addr(&mut cursor[0]))); }
        if (s != 0) s = image.normalize(s);
    } else if (kind == KIND_JPEG) {
        if (!pixbuf.available()) {
            log.warn("CGImageSourceCreateImageAtIndex: {}", pixbuf.why());
            return 0;
        }
        s = pixbuf.decode_jpeg(bytes, n);
    }
    if (s == 0) return 0;
    return image.from_surface(s);
}

public u64 detect(u64 b, u64 n) {
    if (n >= 8 && base.load8(b) == 0x89 && base.load8(b + 1) == 0x50 && base.load8(b + 2) == 0x4e && base.load8(b + 3) == 0x47 &&
        base.load8(b + 4) == 0x0d && base.load8(b + 5) == 0x0a && base.load8(b + 6) == 0x1a && base.load8(b + 7) == 0x0a) {
        return KIND_PNG;
    }
    if (n >= 3 && base.load8(b) == 0xff && base.load8(b + 1) == 0xd8 && base.load8(b + 2) == 0xff) return KIND_JPEG;
    return KIND_UNKNOWN;
}

// ---- sources ------------------------------------------------------------------------------------

// +16 bytes (owned), +24 size, +32 kind, +40 status, +48 the decoded
// image (retained) or 0, +56 1 once decoding was tried.
constexpr usize SOURCE_SIZE = 64;

bool is_source(u64 s) { return base.type_of(s) == TYPE_SOURCE; }

u64 make_source(u64 bytes, u64 n, bool take) {
    u64 s = base.create(TYPE_SOURCE, SOURCE_SIZE, 0);
    u64 b = bytes;
    if (!take) {
        b = base.mem_alloc(usize(n == 0 ? 1 : n));
        if (n > 0) base.copy(b, bytes, usize(n));
    }
    base.store64(s + 16, b);
    base.store64(s + 24, n);
    u64 k = detect(b, n);
    base.store64(s + 32, k);
    base.store64(s + 40, bitcast::<u64>(k == KIND_UNKNOWN ? STATUS_UNKNOWN_TYPE : STATUS_COMPLETE));
    return s;
}

// Decodes s's image the first time; the image (not retained) or 0.
u64 source_image(u64 s) {
    if (base.load64(s + 56) == 0) {
        base.store64(s + 56, 1);
        u64 k = base.load64(s + 32);
        if (k != KIND_UNKNOWN) {
            u64 img = decode(k, base.load64(s + 16), base.load64(s + 24));
            base.store64(s + 48, img);
            if (img == 0) base.store64(s + 40, bitcast::<u64>(STATUS_INVALID_DATA));
        }
    }
    return base.load64(s + 48);
}

public extern "C" u64 quasar_CGImageSourceGetTypeID() { return TYPE_SOURCE; }

public extern "C" u64 quasar_CGImageSourceCreateWithData(u64 d, u64 options) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) return 0;
    return make_source(cfdata.bytes(d), u64(cfdata.length(d)), false);
}

public extern "C" u64 quasar_CGImageSourceCreateWithDataProvider(u64 p, u64 options) {
    if (!image.is_provider(p)) return 0;
    return make_source(image.provider_bytes(p), image.provider_size(p), false);
}

public extern "C" u64 quasar_CGImageSourceCreateWithURL(u64 u, u64 options) {
    buf.Buf b = buf.make();
    u64 s = 0;
    if (image.url_path(u, &mut b)) {
        u64[1] size = {0};
        u64 bytes = 0;
        unsafe { bytes = image.read_path(b.p, &mut size[0]); }
        if (bytes != 0) s = make_source(bytes, size[0], true);
    }
    buf.release(&mut b);
    return s;
}

public extern "C" u64 quasar_CGImageSourceGetType(u64 s) {
    if (!is_source(s)) return 0;
    u64 k = base.load64(s + 32);
    if (k == KIND_PNG) return str_at(0);
    if (k == KIND_JPEG) return str_at(1);
    return 0;
}

public extern "C" u64 quasar_CGImageSourceGetCount(u64 s) {
    if (!is_source(s)) return 0;
    return base.load64(s + 32) == KIND_UNKNOWN ? 0 : 1;
}

public extern "C" i32 quasar_CGImageSourceGetStatus(u64 s) {
    if (!is_source(s)) return i32(STATUS_UNKNOWN_TYPE);
    u64 img = source_image(s);
    return i32(bitcast::<i64>(base.load64(s + 40)));
}

public extern "C" u64 quasar_CGImageSourceCreateImageAtIndex(u64 s, u64 index, u64 options) {
    if (!is_source(s) || index != 0) return 0;
    u64 img = source_image(s);
    if (img != 0) base.retain(img);
    return img;
}

u64 number_of(u64 v) {
    i64[1] x = {i64(v)};
    unsafe { return number.quasar_CFNumberCreate(0, number.SINT64, u64(addr(&x[0]))); }
}

// PixelWidth, PixelHeight and HasAlpha, or NULL when there is no image.
public extern "C" u64 quasar_CGImageSourceCopyPropertiesAtIndex(u64 s, u64 index, u64 options) {
    if (!is_source(s) || index != 0) return 0;
    u64 img = source_image(s);
    if (img == 0) return 0;
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 w = number_of(image.width(img));
    u64 h = number_of(image.height(img));
    dictionary.add(d, str_at(3), w);
    dictionary.add(d, str_at(4), h);
    bool alpha = !image.opaque(img);
    dictionary.add(d, str_at(5), alpha ? number.true_obj() : number.false_obj());
    object.release(w);
    object.release(h);
    return d;
}

u64 identifiers() {
    u64[2] ids = {str_at(0), str_at(1)};
    unsafe { return array.quasar_CFArrayCreate(0, u64(addr(&ids[0])), 2, object.array_callbacks()); }
}

public extern "C" u64 quasar_CGImageSourceCopyTypeIdentifiers() { return identifiers(); }

public extern "C" void quasar_imageio_source_finalize(u64 s) {
    base.mem_free(base.load64(s + 16));
    if (base.load64(s + 48) != 0) object.release(base.load64(s + 48));
}

// ---- destinations ------------------------------------------------------------------------------------

// +16 a file URL (retained) or 0, +24 a CFMutableData (retained) or 0,
// +32 kind, +40 capacity, +48 the image (retained), +56 quality (double),
// +64 1 once finalized.
constexpr usize DEST_SIZE = 72;

bool is_dest(u64 d) { return base.type_of(d) == TYPE_DESTINATION; }

u64 make_dest(u64 u, u64 data, u64 type, u64 count, str what) {
    u64 k = kind_of(type);
    if (k == KIND_UNKNOWN) {
        log.warn("{}: unsupported image type (Quasar writes public.png and public.jpeg)", what);
        return 0;
    }
    if (count == 0) return 0;
    u64 d = base.create(TYPE_DESTINATION, DEST_SIZE, 0);
    if (u != 0) base.retain(u);
    if (data != 0) base.retain(data);
    base.store64(d + 16, u);
    base.store64(d + 24, data);
    base.store64(d + 32, k);
    base.store64(d + 40, count);
    base.store64(d + 56, bitcast::<u64>(0.9));
    return d;
}

public extern "C" u64 quasar_CGImageDestinationGetTypeID() { return TYPE_DESTINATION; }

public extern "C" u64 quasar_CGImageDestinationCreateWithURL(u64 u, u64 type, u64 count, u64 options) {
    buf.Buf b = buf.make();
    bool file = image.url_path(u, &mut b);
    buf.release(&mut b);
    if (!file) return 0;
    return make_dest(u, 0, type, count, "CGImageDestinationCreateWithURL");
}

public extern "C" u64 quasar_CGImageDestinationCreateWithData(u64 data, u64 type, u64 count, u64 options) {
    if (data == 0 || base.type_of(data) != base.TYPE_DATA || (base.flags(data) & base.MUTABLE) == 0) return 0;
    return make_dest(0, data, type, count, "CGImageDestinationCreateWithData");
}

public extern "C" void quasar_CGImageDestinationAddImage(u64 d, u64 img, u64 properties) {
    if (!is_dest(d) || !image.is_image(img)) return;
    if (base.load64(d + 48) != 0) {
        log.warn("CGImageDestinationAddImage: Quasar's destinations take one image; this one is ignored");
        return;
    }
    base.retain(img);
    base.store64(d + 48, img);
    if (properties != 0 && base.type_of(properties) == base.TYPE_DICTIONARY) {
        i64 at = dictionary.find(properties, str_at(2));
        if (at >= 0) {
            u64 q = dictionary.value_at(properties, at);
            f64[1] v = {0.9};
            unsafe {
                if (base.type_of(q) == base.TYPE_NUMBER && number.quasar_CFNumberGetValue(q, number.FLOAT64, u64(addr(&mut v[0])))) {
                    f64 x = v[0];
                    base.store64(d + 56, bitcast::<u64>(x < 0.0 ? 0.0 : (x > 1.0 ? 1.0 : x)));
                }
            }
        }
    }
}

// cairo's write callback and the JPEG sink: closure is a CFMutableData.
public extern "C" u32 quasar_imageio_png_write(u64 closure, u64 bytes, u32 n) {
    cfdata.quasar_CFDataAppendBytes(closure, bytes, i64(n));
    return 0;
}

public extern "C" u64 quasar_imageio_sink(u64 closure, u64 bytes, u64 n) {
    cfdata.quasar_CFDataAppendBytes(closure, bytes, i64(n));
    return 0;
}

// The encoded image (a new CFData), or 0.
public u64 encode(u64 kind, u64 img, f64 quality) {
    u64 out = cfdata.quasar_CFDataCreateMutable(0, 0);
    bool ok = false;
    if (kind == KIND_PNG) {
        ok = cairo.png_write(image.surface(img), base.fn_addr(quasar_imageio_png_write), out) == 0;
    } else {
        ok = pixbuf.encode_jpeg(image.surface(img), quality, base.fn_addr(quasar_imageio_sink), out);
        if (!ok && !pixbuf.available()) log.warn("CGImageDestinationFinalize: {}", pixbuf.why());
    }
    if (!ok) {
        object.release(out);
        return 0;
    }
    return out;
}

bool write_file(u64 u, u64 bytes, u64 n) {
    buf.Buf b = buf.make();
    if (!image.url_path(u, &mut b)) {
        buf.release(&mut b);
        return false;
    }
    c_int fd = -1;
    unsafe { fd = open(ptr_from_addr::<c_char>(usize(b.p)), 0x80241, 0x1a4); }   // O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644
    buf.release(&mut b);
    if (fd < 0) return false;
    u64 done = 0;
    bool ok = true;
    while (done < n) {
        c_long w = 0;
        unsafe { w = write(fd, ptr_from_addr::<u8>(usize(bytes + done)), c_ulong(n - done)); }
        if (w < 0) {
            i32 e = 0;
            unsafe { e = i32(*__errno_location()); }
            if (e == 4) continue;
            ok = false;
            break;
        }
        done = done + u64(w);
    }
    unsafe { if (close(fd) != 0) ok = false; }
    return ok;
}

public extern "C" u64 quasar_CGImageDestinationFinalize(u64 d) {
    if (!is_dest(d) || base.load64(d + 64) != 0) return 0;
    base.store64(d + 64, 1);
    u64 img = base.load64(d + 48);
    if (img == 0) {
        log.warn("CGImageDestinationFinalize: no image was added");
        return 0;
    }
    u64 out = encode(base.load64(d + 32), img, bitcast::<f64>(base.load64(d + 56)));
    if (out == 0) return 0;
    bool ok = true;
    if (base.load64(d + 24) != 0) {
        cfdata.quasar_CFDataAppendBytes(base.load64(d + 24), cfdata.bytes(out), cfdata.length(out));
    } else {
        ok = write_file(base.load64(d + 16), cfdata.bytes(out), u64(cfdata.length(out)));
    }
    object.release(out);
    return ok ? 1 : 0;
}

public extern "C" u64 quasar_CGImageDestinationCopyTypeIdentifiers() { return identifiers(); }

public extern "C" void quasar_imageio_dest_finalize(u64 d) {
    if (base.load64(d + 16) != 0) object.release(base.load64(d + 16));
    if (base.load64(d + 24) != 0) object.release(base.load64(d + 24));
    if (base.load64(d + 48) != 0) object.release(base.load64(d + 48));
}

// ---- set-up and exports -----------------------------------------------------------------------

u64 immortal(u64 s) {
    base.store32(s + 12, 0xffffffff);
    return s;
}

public void init() {
    base.register(TYPE_SOURCE, "CGImageSource", base.fn_addr(quasar_imageio_source_finalize), 0, 0, 0);
    base.register(TYPE_DESTINATION, "CGImageDestination", base.fn_addr(quasar_imageio_dest_finalize), 0, 0, 0);
    unsafe {
        if (STRINGS[0] != 0) return;
        for (u32 i = 0; i < NSTRINGS; i++) STRINGS[usize(i)] = immortal(string.from_str(string_text(i)));
    }
}

public constexpr u32 NFUNCTIONS = 17;
public constexpr u32 COUNT = 21;   // and four data symbols: the quality and property keys

static u64[4] CELLS = {};
u64 cell(u32 i) {
    unsafe {
        CELLS[usize(i)] = STRINGS[usize(i + 2)];
        return u64(addr(&CELLS[usize(i)]));
    }
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGImageSourceGetTypeID";
        case 1: return "_CGImageSourceCreateWithData";
        case 2: return "_CGImageSourceCreateWithDataProvider";
        case 3: return "_CGImageSourceCreateWithURL";
        case 4: return "_CGImageSourceGetType";
        case 5: return "_CGImageSourceGetCount";
        case 6: return "_CGImageSourceGetStatus";
        case 7: return "_CGImageSourceCreateImageAtIndex";
        case 8: return "_CGImageSourceCopyPropertiesAtIndex";
        case 9: return "_CGImageSourceCopyTypeIdentifiers";
        case 10: return "_CGImageDestinationGetTypeID";
        case 11: return "_CGImageDestinationCreateWithURL";
        case 12: return "_CGImageDestinationCreateWithData";
        case 13: return "_CGImageDestinationAddImage";
        case 14: return "_CGImageDestinationFinalize";
        case 15: return "_CGImageDestinationCopyTypeIdentifiers";
        case 16: return "_CGImageSourceGetStatusAtIndex";
        case 17: return "_kCGImageDestinationLossyCompressionQuality";
        case 18: return "_kCGImagePropertyPixelWidth";
        case 19: return "_kCGImagePropertyPixelHeight";
        case 20: return "_kCGImagePropertyHasAlpha";
        default: return "";
    }
}

public extern "C" i32 quasar_CGImageSourceGetStatusAtIndex(u64 s, u64 index) {
    if (!is_source(s) || index != 0) return i32(STATUS_UNKNOWN_TYPE);
    return quasar_CGImageSourceGetStatus(s);
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGImageSourceGetTypeID);
        case 1: return base.fn_addr(quasar_CGImageSourceCreateWithData);
        case 2: return base.fn_addr(quasar_CGImageSourceCreateWithDataProvider);
        case 3: return base.fn_addr(quasar_CGImageSourceCreateWithURL);
        case 4: return base.fn_addr(quasar_CGImageSourceGetType);
        case 5: return base.fn_addr(quasar_CGImageSourceGetCount);
        case 6: return base.fn_addr(quasar_CGImageSourceGetStatus);
        case 7: return base.fn_addr(quasar_CGImageSourceCreateImageAtIndex);
        case 8: return base.fn_addr(quasar_CGImageSourceCopyPropertiesAtIndex);
        case 9: return base.fn_addr(quasar_CGImageSourceCopyTypeIdentifiers);
        case 10: return base.fn_addr(quasar_CGImageDestinationGetTypeID);
        case 11: return base.fn_addr(quasar_CGImageDestinationCreateWithURL);
        case 12: return base.fn_addr(quasar_CGImageDestinationCreateWithData);
        case 13: return base.fn_addr(quasar_CGImageDestinationAddImage);
        case 14: return base.fn_addr(quasar_CGImageDestinationFinalize);
        case 15: return base.fn_addr(quasar_CGImageDestinationCopyTypeIdentifiers);
        case 16: return base.fn_addr(quasar_CGImageSourceGetStatusAtIndex);
        default: return i < COUNT ? cell(i - NFUNCTIONS) : 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public bool is_data(str n) {
    for (u32 i = NFUNCTIONS; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
