// desktop.wayland.proto: the interface tables libwayland-client needs for
// wlr-foreign-toplevel-management-unstable-v1, version 3 (docs/DESKTOP.md
// DD-11).
//
// wayland-scanner writes these tables as static C data that point at one
// another. NovaC does not accept the address of a static in a static's
// initialiser (E4082), so build() fills them at start-up, in memory that
// is never freed, from the protocol's XML transcribed by hand. The
// messages, their order (the opcodes), their signatures and the interfaces
// of their object arguments follow the XML exactly; the XML came from
// Debian's wlroots 0.18.2 source (protocol/wlr-foreign-toplevel-management-
// unstable-v1.xml), whose notice follows. Only these tables are taken from
// it.
//
//     Copyright © 2018 Ilia Bozhinov
//
//     Permission to use, copy, modify, distribute, and sell this
//     software and its documentation for any purpose is hereby granted
//     without fee, provided that the above copyright notice appear in
//     all copies and that both that copyright notice and this permission
//     notice appear in supporting documentation, and that the name of
//     the copyright holders not be used in advertising or publicity
//     pertaining to distribution of the software without specific,
//     written prior permission.  The copyright holders make no
//     representations about the suitability of this software for any
//     purpose.  It is provided "as is" without express or implied
//     warranty.
//
//     THE COPYRIGHT HOLDERS DISCLAIM ALL WARRANTIES WITH REGARD TO THIS
//     SOFTWARE, INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND
//     FITNESS, IN NO EVENT SHALL THE COPYRIGHT HOLDERS BE LIABLE FOR ANY
//     SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
//     WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN
//     AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
//     ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
//     THIS SOFTWARE.
//
// The core interfaces the messages refer to (wl_registry, wl_seat,
// wl_surface, wl_output) are libwayland-client's own data, found with
// dlsym. Every unsafe operation of this module writes the tables.
@mode(controlled) module desktop.wayland.proto;

extern "C" {
    c_void* calloc(usize n, usize size);
    c_void* dlsym(c_void* handle, const c_char* name);
}

// The version of the protocol these tables describe.
public constexpr u32 VERSION = 3;

// Opcodes of zwlr_foreign_toplevel_handle_v1's requests.
public constexpr u32 SET_MINIMIZED = 2;
public constexpr u32 UNSET_MINIMIZED = 3;
public constexpr u32 ACTIVATE = 4;
public constexpr u32 CLOSE = 5;
public constexpr u32 DESTROY = 7;
// Opcode of zwlr_foreign_toplevel_manager_v1's request "stop".
public constexpr u32 STOP = 0;

// Event counts: the listeners in desktop.wayland.client have one function
// for each, in this order.
public constexpr usize MANAGER_EVENTS = 2;  // toplevel, finished
public constexpr usize HANDLE_EVENTS = 8;   // title, app_id, output_enter, output_leave, state, done, closed, parent

// sizeof(struct wl_message) and sizeof(struct wl_interface) on x86_64.
constexpr usize MESSAGE = 24;
constexpr usize INTERFACE = 40;

static c_void* MANAGER = null;
static c_void* HANDLE = null;
static c_void* REGISTRY = null;
static c_void* SEAT = null;

public c_void* manager() { unsafe { return MANAGER; } }
public c_void* handle() { unsafe { return HANDLE; } }
public c_void* registry() { unsafe { return REGISTRY; } }
public c_void* seat() { unsafe { return SEAT; } }

void put(c_void* base, usize off, usize v) { unsafe { *ptr_from_addr::<usize>(addr(base) + off) = v; } }
void put32(c_void* base, usize off, u32 v) { unsafe { *ptr_from_addr::<u32>(addr(base) + off) = v; } }
usize a(c_void* p) { unsafe { return addr(p); } }
usize cs(const c_char* p) { unsafe { return addr(p); } }

// struct wl_message { const char* name; const char* signature; const struct wl_interface** types; }
void message(c_void* msgs, usize i, const c_char* name, const c_char* sig, c_void* types) {
    put(msgs, i * MESSAGE, cs(name));
    put(msgs, i * MESSAGE + 8, cs(sig));
    put(msgs, i * MESSAGE + 16, a(types));
}

// struct wl_interface { const char* name; int version; int method_count;
//     const struct wl_message* methods; int event_count; const struct wl_message* events; }
void interface_(c_void* i, const c_char* name, u32 nreq, c_void* reqs, u32 nev, c_void* evs) {
    put(i, 0, cs(name));
    put32(i, 8, VERSION);
    put32(i, 12, nreq);
    put(i, 16, a(reqs));
    put32(i, 24, nev);
    put(i, 32, a(evs));
}

// One types array: the interface of each argument (null for the others).
c_void* types(c_void* first) {
    c_void* t = null;
    unsafe { t = calloc(5, 8); }
    put(t, 0, a(first));
    return t;
}

// Fills the tables once. False when libwayland-client's own interfaces
// cannot be found or memory runs out.
public bool build() {
    unsafe {
        if (MANAGER != null) return true;
        REGISTRY = dlsym(null, c"wl_registry_interface");
        SEAT = dlsym(null, c"wl_seat_interface");
        c_void* surface = dlsym(null, c"wl_surface_interface");
        c_void* output = dlsym(null, c"wl_output_interface");
        if (REGISTRY == null || SEAT == null || surface == null || output == null) return false;
        c_void* m = calloc(1, INTERFACE);
        c_void* h = calloc(1, INTERFACE);
        c_void* nul = calloc(5, 8);   // the types of messages without object arguments
        c_void* mreq = calloc(1, MESSAGE);
        c_void* mev = calloc(MANAGER_EVENTS, MESSAGE);
        c_void* hreq = calloc(10, MESSAGE);
        c_void* hev = calloc(HANDLE_EVENTS, MESSAGE);
        if (m == null || h == null || nul == null || mreq == null || mev == null || hreq == null || hev == null) return false;
        c_void* t_handle = types(h);
        c_void* t_seat = types(SEAT);
        c_void* t_surface = types(surface);   // set_rectangle: surface, then four ints
        c_void* t_output = types(output);

        message(mreq, 0, c"stop", c"", nul);
        message(mev, 0, c"toplevel", c"n", t_handle);
        message(mev, 1, c"finished", c"", nul);
        interface_(m, c"zwlr_foreign_toplevel_manager_v1", 1, mreq, u32(MANAGER_EVENTS), mev);

        message(hreq, 0, c"set_maximized", c"", nul);
        message(hreq, 1, c"unset_maximized", c"", nul);
        message(hreq, 2, c"set_minimized", c"", nul);
        message(hreq, 3, c"unset_minimized", c"", nul);
        message(hreq, 4, c"activate", c"o", t_seat);
        message(hreq, 5, c"close", c"", nul);
        message(hreq, 6, c"set_rectangle", c"oiiii", t_surface);
        message(hreq, 7, c"destroy", c"", nul);
        message(hreq, 8, c"set_fullscreen", c"2?o", t_output);
        message(hreq, 9, c"unset_fullscreen", c"2", nul);
        message(hev, 0, c"title", c"s", nul);
        message(hev, 1, c"app_id", c"s", nul);
        message(hev, 2, c"output_enter", c"o", t_output);
        message(hev, 3, c"output_leave", c"o", t_output);
        message(hev, 4, c"state", c"a", nul);
        message(hev, 5, c"done", c"", nul);
        message(hev, 6, c"closed", c"", nul);
        message(hev, 7, c"parent", c"3?o", t_handle);
        interface_(h, c"zwlr_foreign_toplevel_handle_v1", 10, hreq, u32(HANDLE_EVENTS), hev);
        HANDLE = h;
        MANAGER = m;
    }
    return true;
}
