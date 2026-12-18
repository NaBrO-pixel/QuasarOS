// desktop.gtk.layer: the part of gtk4-layer-shell (1.0, Debian:
// libgtk4-layer-shell-dev; MIT licence) QuasarOS Launcher uses, declared
// with the C signatures of its header (docs/DESKTOP.md DD-11). It makes a
// GTK window a wlr-layer-shell surface: drawn above other windows, with
// no border, placed by the compositor.
//
// A program that uses it links -lgtk4-layer-shell before GTK, so that the
// library is loaded before libwayland-client, as its documentation asks.
@mode(controlled) module desktop.gtk.layer;

constexpr c_int LAYER_OVERLAY = 3;
constexpr c_int KEYBOARD_ON_DEMAND = 2;

extern "C" {
    c_int gtk_layer_is_supported();
    void gtk_layer_init_for_window(c_void* win);
    void gtk_layer_set_layer(c_void* win, c_int layer);
    void gtk_layer_set_keyboard_mode(c_void* win, c_int mode);
    void gtk_layer_set_namespace(c_void* win, const c_char* name_space);
}

// Whether the compositor offers wlr-layer-shell (false outside Wayland).
// Call it after GTK has opened the display.
public bool supported() { unsafe { return gtk_layer_is_supported() != 0; } }

// Makes win, not shown yet, an overlay in the middle of the screen that
// takes the keyboard while it is focused. namespace is a literal (the
// compositor's rules can match it).
public void overlay(c_void* win, const c_char* name_space) {
    unsafe {
        gtk_layer_init_for_window(win);
        gtk_layer_set_layer(win, LAYER_OVERLAY);
        gtk_layer_set_keyboard_mode(win, KEYBOARD_ON_DEMAND);
        gtk_layer_set_namespace(win, name_space);
    }
}
