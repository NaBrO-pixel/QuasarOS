// emulator.loader.dyld: the image-notification function of dyld(3) that
// real binaries call (docs/LOADING.md, docs/REAL_APPLICATIONS.md R3).
//
// _dyld_register_func_for_add_image(func): dyld(3) says the function is
// called once for each image already part of the process when it is
// registered, and again whenever an image is added. Quasar calls it with
// each guest image's Mach header and slide, in the order the images were
// initialized (dependencies first). Quasar's own frameworks are not Mach-O
// images and are not reported. Quasar adds no image after start-up (it
// does not load bundles or plug-ins), so registration is when the calls
// happen. Loading images later would have to tell the registered
// functions too.
//
// Statically linked compatibility code in binaries built for older
// systems (Platypus's platypus_clt) registers such a function at start-up
// and reads the image's symbol tables and lazy pointers, which Quasar maps
// with the rest of the image.
@mode(controlled) module emulator.loader.dyld;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.runtime.libc;

constexpr u32 MAX_IMAGES = 64;

static u64[64] HEADER = {};
static u64[64] SLIDE = {};
static u32 IMAGES = 0;

// Records a guest image that is part of the process. The loader records
// every image before any guest code runs, and Quasar adds no image later,
// so a registered function is only called for the images recorded when it
// is registered, and needs not be kept.
public void added(u64 header, u64 slide) {
    unsafe {
        if (IMAGES >= MAX_IMAGES) return;
        HEADER[IMAGES] = header;
        SLIDE[IMAGES] = slide;
        IMAGES++;
    }
}

// How many images added() has recorded.
public u32 image_count() { unsafe { return IMAGES; } }

public extern "C" void quasar_dyld_register_func_for_add_image(u64 func) {
    if (func == 0) return;
    unsafe {
        u32 n = IMAGES;
        for (u32 i = 0; i < n; i++) {
            u64 r = base.call2(func, HEADER[i], SLIDE[i]);
        }
    }
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "__dyld_register_func_for_add_image")) return some(libc.fn_addr(quasar_dyld_register_func_for_add_image));
    return none;
}

public constexpr u32 COUNT = 1;
