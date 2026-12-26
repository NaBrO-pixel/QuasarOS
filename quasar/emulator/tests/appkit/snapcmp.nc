// Snapshot checker for the AppKit suite (docs/APPKIT.md AD-10): compares
// a snapshot the offscreen backend wrote with the expected image.
//
//   snapcmp [--tolerance N] [--pixels M] EXPECTED.png ACTUAL.png
//
// The images must have the same size; a pixel differs when one of its
// four channels (premultiplied, as decoded) differs by more than N (0 by
// default); at most M pixels may differ (0 by default: exact). Exit
// status 0 when the images match, 1 when they do not (the size, or the
// number of differing pixels and the first one, on standard error), 2
// for a usage error or a file that cannot be read as PNG.
@mode(controlled) module emulator.tests.appkit.snapcmp;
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
import emulator.libraries.cf.object;

u64 c_path(str p, String<Heap>& s) {
    s->push_str(p);
    s->push_str("\0");
    unsafe { return u64(usize(addr(s->as_str().as_ptr()))); }
}

// The image in the PNG file at path, or 0.
u64 load(str path) {
    String<Heap> s = String::<Heap>.with(Heap.new());
    u64[1] size = {0};
    u64 bytes = 0;
    unsafe { bytes = image.read_path(c_path(path, &mut s), &mut size[0]); }
    if (bytes == 0) return 0;
    u64 img = 0;
    if (imageio.detect(bytes, size[0]) == imageio.KIND_PNG) img = imageio.decode(imageio.KIND_PNG, bytes, size[0]);
    base.mem_free(bytes);
    return img;
}

// A non-negative decimal number, or -1.
i64 number(str s) {
    if (s.len == 0 || s.len > 9) return -1;
    i64 v = 0;
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < 48 || s[i] > 57) return -1;
        v = v * 10 + i64(s[i] - 48);
    }
    return v;
}

u64 channel(u32 p, u32 shift) { return u64((p >> shift) & 255); }
u64 diff(u64 a, u64 b) { return a > b ? a - b : b - a; }

i32 run() {
    frameworks.init();
    if (!cairo.available()) {
        io.eprintln("snapcmp: {}", cairo.why());
        return 2;
    }
    i64 tolerance = 0;
    i64 allowed = 0;
    usize i = 1;
    while (i + 1 < env.args_len()) {
        str a = env.arg(i).unwrap();
        if (text.equals(a, "--tolerance")) {
            tolerance = number(env.arg(i + 1).unwrap());
        } else if (text.equals(a, "--pixels")) {
            allowed = number(env.arg(i + 1).unwrap());
        } else {
            break;
        }
        if (tolerance < 0 || tolerance > 255 || allowed < 0) {
            io.eprintln("snapcmp: --tolerance takes 0 to 255, --pixels a count");
            return 2;
        }
        i = i + 2;
    }
    if (env.args_len() != i + 2) {
        io.eprintln("usage: snapcmp [--tolerance N] [--pixels M] EXPECTED.png ACTUAL.png");
        return 2;
    }
    str ep = env.arg(i).unwrap();
    str ap = env.arg(i + 1).unwrap();
    u64 want = load(ep);
    if (want == 0) {
        io.eprintln("snapcmp: {} is not a readable PNG file", ep);
        return 2;
    }
    u64 got = load(ap);
    if (got == 0) {
        io.eprintln("snapcmp: {} is not a readable PNG file", ap);
        object.release(want);
        return 2;
    }
    u64 w = image.width(want);
    u64 h = image.height(want);
    i32 st = 0;
    if (image.width(got) != w || image.height(got) != h) {
        io.eprintln("snapcmp: {} is {}x{}, {} is {}x{}", ep, w, h, ap, image.width(got), image.height(got));
        st = 1;
    } else {
        u64 sa = image.surface(want);
        u64 sb = image.surface(got);
        cairo.flush(sa);
        cairo.flush(sb);
        u64 da = cairo.surface_data(sa);
        u64 db = cairo.surface_data(sb);
        u64 ra = cairo.surface_stride(sa);
        u64 rb = cairo.surface_stride(sb);
        u64 count = 0;
        u64 fx = 0;
        u64 fy = 0;
        u32 fa = 0;
        u32 fb = 0;
        for (u64 y = 0; y < h; y++) {
            for (u64 x = 0; x < w; x++) {
                u32 pa = base.load32(da + y * ra + x * 4);
                u32 pb = base.load32(db + y * rb + x * 4);
                bool off = false;
                for (u32 k = 0; k < 4; k++) {
                    if (diff(channel(pa, k * 8), channel(pb, k * 8)) > u64(tolerance)) off = true;
                }
                if (off) {
                    if (count == 0) {
                        fx = x;
                        fy = y;
                        fa = pa;
                        fb = pb;
                    }
                    count++;
                }
            }
        }
        if (count > u64(allowed)) {
            io.eprintln("snapcmp: {} of {} pixels differ (more than {} by over {}); the first at ({}, {}) from the top: ARGB {} expected, {} found",
                        count, w * h, allowed, tolerance, fx, fy, fa, fb);
            st = 1;
        }
    }
    object.release(want);
    object.release(got);
    return st;
}

int main(void) {
    return run();
}
