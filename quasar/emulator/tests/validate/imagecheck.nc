// Image checker for the validation suite (docs/VALIDATION.md §5,
// docs/APPKIT.md A2): damaged PNG and JPEG files must be refused, never
// crash Quasar.
//
//   imagecheck --fixtures DIR   writes PNG and JPEG fixtures to DIR
//   imagecheck FILE...          reads each file as ImageIO does
//
// Reading must end in no image or in an image of a sane size that can be
// written as PNG and read back at the same size. Exit status 0, or 1 when
// one of these does not hold. A crash or a NovaC panic is the suite's
// failure.
@mode(controlled) module emulator.tests.validate.imagecheck;
import std.io;
import std.env;
import std.heap.{Heap};
import alloc.string.{String};
import emulator.core.text;
import emulator.graphics.cairo;
import emulator.graphics.image;
import emulator.graphics.imageio;
import emulator.libraries.frameworks;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int close(c_int fd);
}

// A 23x17 image with smooth colours, an alpha ramp in its right half
// (when alpha) and a hard edge.
u64 sample(bool alpha) {
    u64 w = 23;
    u64 h = 17;
    u64 s = cairo.image_surface(alpha ? cairo.FORMAT_ARGB32 : cairo.FORMAT_RGB24, w, h);
    cairo.flush(s);
    u64 d = cairo.surface_data(s);
    u64 stride = cairo.surface_stride(s);
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u64 a = alpha && x > 11 ? 255 - (x - 11) * 20 : 255;
            u64 r = (x * 11) * a / 255;
            u64 g = (y * 15) * a / 255;
            u64 b = (y > 8 ? 200 : 40) * a / 255;
            base.store32(d + y * stride + x * 4, u32((a << 24) | (r << 16) | (g << 8) | b));
        }
    }
    cairo.mark_dirty(s);
    return image.from_surface(s);
}

u64 c_path(str p, String<Heap>& s) {
    s->push_str(p);
    s->push_str("\0");
    unsafe { return u64(usize(addr(s->as_str().as_ptr()))); }
}

void put(str dir, str name, u64 data) {
    String<Heap> p = String::<Heap>.from(dir, Heap.new());
    p.push_str("/");
    p.push_str(name);
    p.push_str("\0");
    c_int fd = -1;
    unsafe { fd = open(ptr_from_addr::<c_char>(usize(addr(p.as_str().as_ptr()))), 0x80241, 0x1a4); }
    bool ok = fd >= 0;
    if (ok) {
        u64 n = u64(cfdata.length(data));
        unsafe { ok = write(fd, ptr_from_addr::<u8>(usize(cfdata.bytes(data))), c_ulong(n)) == c_long(n); }
        unsafe { close(fd); }
    }
    if (!ok) io.eprintln("imagecheck: cannot write {}", name);
}

void fixtures(str dir) {
    u64 opaque = sample(false);
    u64 alpha = sample(true);
    u64 a = imageio.encode(imageio.KIND_PNG, alpha, 0.9);
    u64 b = imageio.encode(imageio.KIND_PNG, opaque, 0.9);
    u64 c = imageio.encode(imageio.KIND_JPEG, opaque, 0.9);
    u64 e = imageio.encode(imageio.KIND_JPEG, opaque, 0.2);
    if (a == 0 || b == 0 || c == 0 || e == 0) io.eprintln("imagecheck: an image could not be encoded");
    if (a != 0) put(dir, "alpha.png", a);
    if (b != 0) put(dir, "opaque.png", b);
    if (c != 0) put(dir, "good.jpg", c);
    if (e != 0) put(dir, "poor.jpg", e);
}

// The first broken property of n bytes at p, or "".
str<'static> check_bytes(u64 p, u64 n) {
    u64 kind = imageio.detect(p, n);
    if (kind == imageio.KIND_UNKNOWN) return "";
    u64 img = imageio.decode(kind, p, n);
    if (img == 0) return "";
    u64 w = image.width(img);
    u64 h = image.height(img);
    str<'static> broken = "";
    if (w == 0 || h == 0 || w > 32767 || h > 32767) {
        broken = "an image of an impossible size";
    } else {
        u64 png = imageio.encode(imageio.KIND_PNG, img, 0.9);
        if (png == 0) {
            broken = "a decoded image cannot be written as PNG";
        } else {
            u64 back = imageio.decode(imageio.KIND_PNG, cfdata.bytes(png), u64(cfdata.length(png)));
            if (back == 0) {
                broken = "the PNG written does not read";
            } else {
                if (image.width(back) != w || image.height(back) != h) broken = "the PNG written reads at another size";
                object.release(back);
            }
            object.release(png);
        }
    }
    object.release(img);
    return broken;
}

i32 run() {
    frameworks.init();
    if (!cairo.available()) {
        io.eprintln("imagecheck: {}", cairo.why());
        return 2;
    }
    if (env.args_len() == 3 && text.equals(env.arg(1).unwrap(), "--fixtures")) {
        fixtures(env.arg(2).unwrap());
        return 0;
    }
    if (env.args_len() < 2) {
        io.eprintln("usage: imagecheck --fixtures DIR | imagecheck FILE...");
        return 2;
    }
    i32 st = 0;
    for (usize i = 1; i < env.args_len(); i++) {
        str path = env.arg(i).unwrap();
        String<Heap> s = String::<Heap>.with(Heap.new());
        u64[1] size = {0};
        u64 bytes = 0;
        unsafe { bytes = image.read_path(c_path(path, &mut s), &mut size[0]); }
        if (bytes == 0) {
            io.eprintln("imagecheck: cannot read {}", path);
            st = 1;
            continue;
        }
        str<'static> broken = check_bytes(bytes, size[0]);
        base.mem_free(bytes);
        if (broken.len > 0) {
            io.eprintln("imagecheck: {}: {}", path, broken);
            st = 1;
        }
    }
    return st;
}

int main(void) {
    return run();
}
