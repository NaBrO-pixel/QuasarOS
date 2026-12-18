// desktop.gtk.gtk: the part of GTK 4, GLib and GIO that QuasarOS Settings
// and Files use, declared directly (docs/DESKTOP.md DD-9, DD-10). NovaC has no
// binding generator for C headers that use GObject's macros, so each
// function is declared here with its C signature from GTK 4.18's headers.
// Widgets are opaque pointers. The functions below the declarations take
// NovaC strings and keep every unsafe call in this module.
@mode(controlled) module desktop.gtk.gtk;
import core.ffi;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

public constexpr c_int VERTICAL = 1;
public constexpr c_int HORIZONTAL = 0;
public constexpr c_int ALIGN_START = 1;
public constexpr c_int ALIGN_CENTER = 3;
public constexpr c_int APPLICATION_HANDLES_COMMAND_LINE = 8;
public constexpr c_int POLICY_NEVER = 2;
public constexpr c_int POLICY_AUTOMATIC = 1;
public constexpr c_uint STYLE_PRIORITY_APPLICATION = 600;
public constexpr c_uint INVALID_LIST_POSITION = 0xffffffff;
public constexpr c_int STACK_TRANSITION_NONE = 0;
public constexpr c_int SELECTION_MULTIPLE = 3;
public constexpr c_int ELLIPSIZE_MIDDLE = 2;
public constexpr c_int ELLIPSIZE_END = 3;
public constexpr c_int ALIGN_END = 2;
public constexpr c_int SELECTION_SINGLE = 1;
public constexpr c_int PHASE_CAPTURE = 1;

extern "C" {
    // GLib and GObject
    c_void* g_strdup(const c_char* s);
    void g_free(c_void* p);
    void g_strfreev(c_void* v);
    void g_object_unref(c_void* obj);
    void g_object_set_data_full(c_void* obj, const c_char* key, c_void* data, @callconv(c) void fn(c_void*) destroy);
    c_void* g_object_get_data(c_void* obj, const c_char* key);
    void g_object_set_data(c_void* obj, const c_char* key, c_void* data);
    void g_object_set(c_void* obj, const c_char* name, ...);
    // The handler is a GCallback: any C function, called with the
    // signal's own arguments (see connect_2, connect_3, connect_cmdline).
    c_ulong g_signal_connect_data(c_void* inst, const c_char* sig, c_void* handler, c_void* data, c_void* destroy, c_int flags);
    c_uint g_timeout_add(c_uint ms, @callconv(c) c_int fn(c_void*) f, c_void* data);
    c_uint g_idle_add(@callconv(c) c_int fn(c_void*) f, c_void* data);
    c_uint g_timeout_add_seconds(c_uint interval, @callconv(c) c_int fn(c_void*) f, c_void* data);
    c_void* g_application_command_line_get_arguments(c_void* cmdline, c_int* argc);
    c_int g_application_run(c_void* app, c_int argc, const c_char** argv);
    void g_application_hold(c_void* app);
    void g_application_release(c_void* app);

    // GTK
    c_void* gtk_application_new(const c_char* id, c_int flags);
    c_void* gtk_application_window_new(c_void* app);
    void gtk_window_set_title(c_void* win, const c_char* title);
    void gtk_window_set_default_size(c_void* win, c_int w, c_int h);
    void gtk_window_set_child(c_void* win, c_void* child);
    void gtk_window_present(c_void* win);
    c_void* gtk_box_new(c_int orientation, c_int spacing);
    void gtk_box_append(c_void* box, c_void* child);
    void gtk_box_remove(c_void* box, c_void* child);
    c_void* gtk_widget_get_first_child(c_void* w);
    void gtk_widget_set_margin_start(c_void* w, c_int m);
    void gtk_widget_set_margin_end(c_void* w, c_int m);
    void gtk_widget_set_margin_top(c_void* w, c_int m);
    void gtk_widget_set_margin_bottom(c_void* w, c_int m);
    void gtk_widget_set_hexpand(c_void* w, c_int e);
    void gtk_widget_set_vexpand(c_void* w, c_int e);
    void gtk_widget_set_halign(c_void* w, c_int a);
    void gtk_widget_set_valign(c_void* w, c_int a);
    void gtk_widget_set_size_request(c_void* w, c_int width, c_int height);
    void gtk_widget_add_css_class(c_void* w, const c_char* cls);
    void gtk_widget_set_sensitive(c_void* w, c_int s);
    c_void* gtk_label_new(const c_char* text);
    c_void* gtk_label_new_with_mnemonic(const c_char* text);
    void gtk_label_set_text(c_void* label, const c_char* text);
    void gtk_label_set_xalign(c_void* label, f32 x);
    void gtk_label_set_wrap(c_void* label, c_int wrap);
    void gtk_label_set_selectable(c_void* label, c_int s);
    void gtk_label_set_mnemonic_widget(c_void* label, c_void* w);
    c_void* gtk_button_new_with_mnemonic(const c_char* text);
    c_void* gtk_toggle_button_new_with_mnemonic(const c_char* text);
    void gtk_toggle_button_set_group(c_void* b, c_void* group);
    void gtk_toggle_button_set_active(c_void* b, c_int a);
    c_int gtk_toggle_button_get_active(c_void* b);
    c_void* gtk_switch_new();
    void gtk_switch_set_active(c_void* s, c_int a);
    c_int gtk_switch_get_active(c_void* s);
    c_void* gtk_scale_new_with_range(c_int orientation, f64 min, f64 max, f64 step);
    void gtk_scale_set_digits(c_void* s, c_int d);
    void gtk_scale_set_draw_value(c_void* s, c_int d);
    void gtk_range_set_value(c_void* r, f64 v);
    f64 gtk_range_get_value(c_void* r);
    void gtk_range_set_increments(c_void* r, f64 step, f64 page);
    c_void* gtk_drop_down_new_from_strings(const c_char** strings);
    c_uint gtk_drop_down_get_selected(c_void* d);
    void gtk_drop_down_set_selected(c_void* d, c_uint pos);
    c_void* gtk_stack_new();
    c_void* gtk_stack_add_titled(c_void* stack, c_void* child, const c_char* name, const c_char* title);
    void gtk_stack_set_visible_child_name(c_void* stack, const c_char* name);
    void gtk_stack_set_transition_type(c_void* stack, c_int t);
    c_void* gtk_stack_sidebar_new();
    void gtk_stack_sidebar_set_stack(c_void* sidebar, c_void* stack);
    c_void* gtk_scrolled_window_new();
    void gtk_scrolled_window_set_child(c_void* sw, c_void* child);
    void gtk_scrolled_window_set_policy(c_void* sw, c_int h, c_int v);
    c_void* gtk_separator_new(c_int orientation);
    c_void* gtk_picture_new_for_filename(const c_char* path);
    void gtk_picture_set_can_shrink(c_void* p, c_int s);
    c_void* gtk_css_provider_new();
    void gtk_css_provider_load_from_path(c_void* p, const c_char* path);
    void gtk_style_context_add_provider_for_display(c_void* display, c_void* provider, c_uint priority);
    void gtk_style_context_remove_provider_for_display(c_void* display, c_void* provider);
    c_void* gdk_display_get_default();
    c_void* gtk_settings_get_default();

    // Used by QuasarOS Files
    c_void* gtk_widget_get_parent(c_void* w);
    void gtk_widget_set_visible(c_void* w, c_int v);
    c_int gtk_widget_grab_focus(c_void* w);
    void gtk_widget_add_controller(c_void* w, c_void* controller);
    void gtk_widget_set_tooltip_text(c_void* w, const c_char* text);
    void gtk_label_set_ellipsize(c_void* label, c_int mode);
    c_void* gtk_button_get_child(c_void* b);
    c_void* gtk_list_box_new();
    void gtk_list_box_set_selection_mode(c_void* lb, c_int mode);
    void gtk_list_box_set_activate_on_single_click(c_void* lb, c_int single);
    void gtk_list_box_append(c_void* lb, c_void* child);
    void gtk_list_box_remove_all(c_void* lb);
    c_void* gtk_list_box_get_row_at_index(c_void* lb, c_int i);
    void gtk_list_box_select_row(c_void* lb, c_void* row);
    void gtk_list_box_unselect_all(c_void* lb);
    c_void* gtk_list_box_get_selected_rows(c_void* lb);
    c_void* gtk_list_box_row_get_child(c_void* row);
    void g_list_free(c_void* list);
    c_void* gtk_entry_new();
    const c_char* gtk_editable_get_text(c_void* e);
    void gtk_editable_set_text(c_void* e, const c_char* text);
    void gtk_editable_select_region(c_void* e, c_int start, c_int end);
    void gtk_editable_set_position(c_void* e, c_int pos);
    c_void* gtk_image_new_from_file(const c_char* path);
    void gtk_image_set_pixel_size(c_void* image, c_int size);
    c_void* gtk_shortcut_controller_new();
    void gtk_shortcut_controller_add_shortcut(c_void* c, c_void* shortcut);
    c_void* gtk_shortcut_trigger_parse_string(const c_char* s);
    c_void* gtk_callback_action_new(@callconv(c) c_int fn(c_void*, c_void*, c_void*) cb, c_void* data, c_void* destroy);
    c_void* gtk_shortcut_new(c_void* trigger, c_void* action);
    c_void* g_file_new_for_path(const c_char* path);
    c_void* g_file_monitor_directory(c_void* file, c_int flags, c_void* cancellable, c_void** error);
    c_int g_file_monitor_cancel(c_void* monitor);
    void g_error_free(c_void* err);

    // Used by QuasarOS Launcher
    void g_application_quit(c_void* app);
    void gtk_window_destroy(c_void* win);
    void gtk_window_set_resizable(c_void* win, c_int r);
    c_int gtk_window_is_active(c_void* win);
    c_void* g_icon_new_for_string(const c_char* s, c_void** error);
    c_void* gtk_image_new_from_gicon(c_void* icon);
    c_void* gtk_image_new_from_icon_name(const c_char* name);
    c_void* gtk_list_box_get_selected_row(c_void* lb);
    c_int gtk_list_box_row_get_index(c_void* row);
    void gtk_event_controller_set_propagation_phase(c_void* c, c_int phase);
    void gtk_viewport_scroll_to(c_void* viewport, c_void* w, c_void* scroll);
    void gtk_entry_set_placeholder_text(c_void* e, const c_char* text);

    // Used by QuasarOS Dock
    c_void* gtk_button_new();
    void gtk_button_set_child(c_void* b, c_void* child);
    c_void* gtk_gesture_click_new();
    void gtk_gesture_single_set_button(c_void* g, c_uint button);
    c_void* gtk_event_controller_get_widget(c_void* c);
    c_void* gtk_popover_new();
    void gtk_popover_set_child(c_void* p, c_void* child);
    void gtk_popover_set_position(c_void* p, c_int pos);
    void gtk_popover_popup(c_void* p);
    void gtk_popover_popdown(c_void* p);
    void gtk_widget_set_parent(c_void* w, c_void* parent);
    void gtk_widget_unparent(c_void* w);
    void gtk_widget_remove_css_class(c_void* w, const c_char* cls);
    c_uint g_unix_fd_add(c_int fd, c_int condition, @callconv(c) c_int fn(c_int, c_int, c_void*) f, c_void* data);
    c_void* g_app_info_monitor_get();
}

// The type of a "clicked", "toggled" or "value-changed" handler.
public typedef @callconv(c) void fn(c_void*, c_void*) Handler2;
// The type of a "notify::..." handler (object, property, data).
public typedef @callconv(c) void fn(c_void*, c_void*, c_void*) Handler3;
// The type of GApplication's "command-line" handler.
public typedef @callconv(c) c_int fn(c_void*, c_void*, c_void*) CommandLine;

public void connect_2(c_void* w, const c_char* sig, Handler2 h, c_void* data) {
    unsafe { g_signal_connect_data(w, sig, ptr_cast::<c_void*>(h), data, null, 0); }
}
public void connect_3(c_void* w, const c_char* sig, Handler3 h, c_void* data) {
    unsafe { g_signal_connect_data(w, sig, ptr_cast::<c_void*>(h), data, null, 0); }
}
public void connect_cmdline(c_void* app, CommandLine h) {
    unsafe { g_signal_connect_data(app, c"command-line", ptr_cast::<c_void*>(h), null, null, 0); }
}

constexpr usize TEXT_MAX = 8192;

// A NUL-terminated copy of s in buf: s up to its first NUL byte, cut at
// TEXT_MAX - 1 bytes. GTK copies the text it is given.
const c_char* cstr(str s, u8[TEXT_MAX]& buf) {
    usize n = s.len < TEXT_MAX - 1 ? s.len : TEXT_MAX - 1;
    for (usize i = 0; i < n; i++) {
        if (s[i] == 0) { n = i; break; }
        (*buf)[i] = s[i];
    }
    (*buf)[n] = 0;
    return ptr_cast::<const c_char*>(&(*buf)[0]);
}

public c_void* label(str text) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* l = gtk_label_new(cstr(text, &mut b));
        gtk_label_set_xalign(l, 0.0);
        gtk_label_set_wrap(l, 1);
        return l;
    }
}

// A label whose underlined letter (after '_') focuses or activates w.
public c_void* mnemonic_label(str text, c_void* w) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* l = gtk_label_new_with_mnemonic(cstr(text, &mut b));
        gtk_label_set_xalign(l, 0.0);
        gtk_label_set_mnemonic_widget(l, w);
        return l;
    }
}

public void set_text(c_void* l, str text) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_label_set_text(l, cstr(text, &mut b)); }
}

public c_void* button(str mnemonic, Handler2 h, c_void* data) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* w = gtk_button_new_with_mnemonic(cstr(mnemonic, &mut b));
        connect_2(w, c"clicked", h, data);
        return w;
    }
}

public c_void* toggle(str mnemonic) {
    u8[TEXT_MAX] b = {};
    unsafe { return gtk_toggle_button_new_with_mnemonic(cstr(mnemonic, &mut b)); }
}

public void on_toggled(c_void* w, Handler2 h) { connect_2(w, c"toggled", h, null); }
public void on_value_changed(c_void* w, Handler2 h) { connect_2(w, c"value-changed", h, null); }
public void on_notify(c_void* w, str property, Handler3 h) {
    String<Heap> sig = String::<Heap>.from("notify::", Heap.new());
    sig.push_str(property);
    u8[TEXT_MAX] b = {};
    connect_3(w, cstr(sig.as_str(), &mut b), h, null);
}

// Attaches text to w under key (freed with w).
public void set_tag(c_void* w, str key, str text) {
    u8[TEXT_MAX] k = {};
    u8[TEXT_MAX] b = {};
    unsafe { g_object_set_data_full(w, cstr(key, &mut k), g_strdup(cstr(text, &mut b)), g_free); }
}

// Attaches the object p to w under key (not owned: p must outlive w).
public void set_ptr(c_void* w, str key, c_void* p) {
    u8[TEXT_MAX] k = {};
    unsafe { g_object_set_data(w, cstr(key, &mut k), p); }
}

// The object attached to w under key, or null.
public c_void* ptr(c_void* w, str key) {
    u8[TEXT_MAX] k = {};
    unsafe { return g_object_get_data(w, cstr(key, &mut k)); }
}

// The text attached to w under key, or "".
public str<'static> tag(c_void* w, str key) {
    u8[TEXT_MAX] k = {};
    unsafe {
        c_void* p = g_object_get_data(w, cstr(key, &mut k));
        if (p == null) return "";
        return ffi.to_str(ptr_cast::<const c_char*>(p));
    }
}

public c_void* vbox(c_int spacing) { unsafe { return gtk_box_new(VERTICAL, spacing); } }
public c_void* hbox(c_int spacing) { unsafe { return gtk_box_new(HORIZONTAL, spacing); } }
public void append(c_void* box, c_void* child) { unsafe { gtk_box_append(box, child); } }

// Removes every child of box.
public void clear(c_void* box) {
    unsafe {
        c_void* c = gtk_widget_get_first_child(box);
        while (c != null) {
            gtk_box_remove(box, c);
            c = gtk_widget_get_first_child(box);
        }
    }
}

public void css_class(c_void* w, str cls) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_widget_add_css_class(w, cstr(cls, &mut b)); }
}

public void margins(c_void* w, c_int m) {
    unsafe {
        gtk_widget_set_margin_start(w, m);
        gtk_widget_set_margin_end(w, m);
        gtk_widget_set_margin_top(w, m);
        gtk_widget_set_margin_bottom(w, m);
    }
}

public void sensitive(c_void* w, bool s) { unsafe { gtk_widget_set_sensitive(w, s ? 1 : 0); } }

// A drop-down list of items (at most 63).
public c_void* drop_down(const Vec<String<Heap>, Heap>& items) {
    // GTK wants a NULL-terminated array of C strings; it copies them.
    c_void*[64] ptrs = {};
    usize count = items->len() < 63 ? items->len() : 63;
    for (usize i = 0; i < count; i++) {
        u8[TEXT_MAX] b = {};
        unsafe { ptrs[i] = g_strdup(cstr(items->at(i)->as_str(), &mut b)); }
    }
    ptrs[count] = null;
    unsafe {
        c_void* d = gtk_drop_down_new_from_strings(ptr_cast::<const c_char**>(&mut ptrs[0]));
        for (usize i = 0; i < count; i++) g_free(ptrs[i]);
        return d;
    }
}

public c_void* stack_page(c_void* stack, c_void* child, str name, str title) {
    u8[TEXT_MAX] n = {};
    u8[TEXT_MAX] t = {};
    unsafe { return gtk_stack_add_titled(stack, child, cstr(name, &mut n), cstr(title, &mut t)); }
}

public void show_page(c_void* stack, str name) {
    u8[TEXT_MAX] n = {};
    unsafe { gtk_stack_set_visible_child_name(stack, cstr(name, &mut n)); }
}

public c_void* picture(str path) {
    u8[TEXT_MAX] b = {};
    unsafe { return gtk_picture_new_for_filename(cstr(path, &mut b)); }
}

// Replaces the application's style sheet with the one at path (none when
// path is ""), and asks GTK for its dark or light widget style.
static c_void* PROVIDER = null;
public void style(str path, bool dark) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* display = gdk_display_get_default();
        if (display == null) return;
        if (PROVIDER != null) {
            gtk_style_context_remove_provider_for_display(display, PROVIDER);
            g_object_unref(PROVIDER);
            PROVIDER = null;
        }
        c_void* end = null;
        g_object_set(gtk_settings_get_default(), c"gtk-application-prefer-dark-theme", c_int(dark ? 1 : 0), end);
        if (path.len == 0) return;
        PROVIDER = gtk_css_provider_new();
        gtk_css_provider_load_from_path(PROVIDER, cstr(path, &mut b));
        gtk_style_context_add_provider_for_display(display, PROVIDER, STYLE_PRIORITY_APPLICATION);
    }
}

// Runs app with args as its command line (args[0] is the program name):
// GApplication passes them to the "command-line" handler of the first
// instance, in this process or in the one already running.
public i32 run_app(c_void* app, const Vec<String<Heap>, Heap>& args) {
    c_void*[64] ptrs = {};
    usize count = args->len() < 63 ? args->len() : 63;
    for (usize i = 0; i < count; i++) {
        u8[TEXT_MAX] b = {};
        unsafe { ptrs[i] = g_strdup(cstr(args->at(i)->as_str(), &mut b)); }
    }
    ptrs[count] = null;
    unsafe {
        c_int st = g_application_run(app, c_int(count), ptr_cast::<const c_char**>(&mut ptrs[0]));
        for (usize i = 0; i < count; i++) g_free(ptrs[i]);
        return i32(st);
    }
}

// The arguments of a GApplicationCommandLine, args[0] included.
public void command_line_args(c_void* cmdline, Vec<String<Heap>, Heap>& out) {
    out->clear();
    c_int argc = 0;
    unsafe {
        c_void* v = g_application_command_line_get_arguments(cmdline, &mut argc);
        if (v == null) return;
        c_char** a = ptr_cast::<c_char**>(v);
        for (c_int i = 0; i < argc; i++) {
            out->push(String::<Heap>.from(ffi.to_str(*(a + usize(i))), Heap.new()));
        }
        g_strfreev(v);
    }
}

// ---- Thin wrappers, so that the user interface needs no unsafe code -----

// The type of a GSourceFunc: returns 0 to run once.
public typedef @callconv(c) c_int fn(c_void*) Source;

public void idle(Source f) { unsafe { g_idle_add(f, null); } }
public void after_ms(u32 ms, Source f) { unsafe { g_timeout_add(c_uint(ms), f, null); } }
public void after_seconds(u32 seconds, Source f) { unsafe { g_timeout_add_seconds(c_uint(seconds), f, null); } }
public void unref(c_void* obj) { unsafe { g_object_unref(obj); } }

public c_void* application(str id, c_int flags) {
    u8[TEXT_MAX] b = {};
    unsafe { return gtk_application_new(cstr(id, &mut b), flags); }
}

public c_void* window(c_void* app, str title, c_int w, c_int h) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* win = gtk_application_window_new(app);
        gtk_window_set_title(win, cstr(title, &mut b));
        gtk_window_set_default_size(win, w, h);
        return win;
    }
}
public void set_child(c_void* win, c_void* child) { unsafe { gtk_window_set_child(win, child); } }
public void present(c_void* win) { unsafe { gtk_window_present(win); } }

public c_void* stack() {
    unsafe {
        c_void* s = gtk_stack_new();
        gtk_stack_set_transition_type(s, STACK_TRANSITION_NONE);
        gtk_widget_set_hexpand(s, 1);
        gtk_widget_set_vexpand(s, 1);
        return s;
    }
}
public c_void* sidebar(c_void* stack) {
    unsafe {
        c_void* sb = gtk_stack_sidebar_new();
        gtk_stack_sidebar_set_stack(sb, stack);
        gtk_widget_set_size_request(sb, 180, -1);
        return sb;
    }
}
// child in a vertically scrolling area.
public c_void* scrolled(c_void* child) {
    unsafe {
        c_void* sw = gtk_scrolled_window_new();
        gtk_scrolled_window_set_policy(sw, POLICY_NEVER, POLICY_AUTOMATIC);
        gtk_scrolled_window_set_child(sw, child);
        return sw;
    }
}
public c_void* separator(c_int orientation) { unsafe { return gtk_separator_new(orientation); } }

public void hexpand(c_void* w) { unsafe { gtk_widget_set_hexpand(w, 1); } }
public void align_start(c_void* w) { unsafe { gtk_widget_set_halign(w, ALIGN_START); } }
public void center_vertically(c_void* w) { unsafe { gtk_widget_set_valign(w, ALIGN_CENTER); } }
public void width(c_void* w, c_int px) { unsafe { gtk_widget_set_size_request(w, px, -1); } }
public void selectable(c_void* label) { unsafe { gtk_label_set_selectable(label, 1); } }

public c_void* switch_(bool active) {
    unsafe {
        c_void* s = gtk_switch_new();
        gtk_switch_set_active(s, active ? 1 : 0);
        gtk_widget_set_valign(s, ALIGN_CENTER);
        return s;
    }
}
public bool switch_active(c_void* s) { unsafe { return gtk_switch_get_active(s) != 0; } }

public bool toggle_active(c_void* b) { unsafe { return gtk_toggle_button_get_active(b) != 0; } }
public void set_toggle_active(c_void* b, bool a) { unsafe { gtk_toggle_button_set_active(b, a ? 1 : 0); } }
// b joins group's radio group: one button of the group is active.
public void toggle_group(c_void* b, c_void* group) { unsafe { gtk_toggle_button_set_group(b, group); } }

// A horizontal scale from 0 to max in steps of 1, without its value drawn.
public c_void* scale(u32 max, u32 value) {
    unsafe {
        c_void* s = gtk_scale_new_with_range(HORIZONTAL, 0.0, f64(max), 1.0);
        gtk_scale_set_digits(s, 0);
        gtk_scale_set_draw_value(s, 0);
        gtk_range_set_increments(s, 1.0, 10.0);
        gtk_range_set_value(s, f64(value));
        gtk_widget_set_hexpand(s, 1);
        return s;
    }
}
public u32 scale_value(c_void* s) {
    unsafe {
        f64 v = gtk_range_get_value(s);
        if (v < 0.0) return 0;
        return u32(v + 0.5);
    }
}

public usize selected(c_void* d) {
    unsafe {
        c_uint s = gtk_drop_down_get_selected(d);
        return s == INVALID_LIST_POSITION ? 0 : usize(s);
    }
}
public void select(c_void* d, usize i) { unsafe { gtk_drop_down_set_selected(d, c_uint(i)); } }

// ---- Used by QuasarOS Files (docs/DESKTOP.md DD-10) -------------------------

// Puts the label of button b at its left edge.
public void button_text_left(c_void* b) {
    unsafe {
        c_void* l = gtk_button_get_child(b);
        if (l != null) gtk_label_set_xalign(l, 0.0);
    }
}
public c_void* parent(c_void* w) { unsafe { return gtk_widget_get_parent(w); } }
public void visible(c_void* w, bool v) { unsafe { gtk_widget_set_visible(w, v ? 1 : 0); } }
public void focus(c_void* w) { unsafe { gtk_widget_grab_focus(w); } }
public void tooltip(c_void* w, str text) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_widget_set_tooltip_text(w, cstr(text, &mut b)); }
}
public void vexpand(c_void* w) { unsafe { gtk_widget_set_vexpand(w, 1); } }
public void right_align(c_void* w) { unsafe { gtk_widget_set_halign(w, ALIGN_END); } }
public void center_horizontally(c_void* w) { unsafe { gtk_widget_set_halign(w, ALIGN_CENTER); } }

// A one-line label that is shortened with "…" (in the middle when middle)
// when it does not fit.
public c_void* short_label(str text, bool middle) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* l = gtk_label_new(cstr(text, &mut b));
        gtk_label_set_xalign(l, 0.0);
        gtk_label_set_ellipsize(l, middle ? ELLIPSIZE_MIDDLE : ELLIPSIZE_END);
        return l;
    }
}

// A list whose rows are activated by a double click or Enter, and of which
// several rows can be selected.
public c_void* list_box() {
    unsafe {
        c_void* lb = gtk_list_box_new();
        gtk_list_box_set_selection_mode(lb, SELECTION_MULTIPLE);
        gtk_list_box_set_activate_on_single_click(lb, 0);
        gtk_widget_set_vexpand(lb, 1);
        return lb;
    }
}
public void list_append(c_void* lb, c_void* child) { unsafe { gtk_list_box_append(lb, child); } }
public void list_clear(c_void* lb) { unsafe { gtk_list_box_remove_all(lb); } }
public c_void* list_row(c_void* lb, usize i) { unsafe { return gtk_list_box_get_row_at_index(lb, c_int(i)); } }
public void list_select(c_void* lb, c_void* row) { unsafe { gtk_list_box_select_row(lb, row); } }
public void list_unselect_all(c_void* lb) { unsafe { gtk_list_box_unselect_all(lb); } }
// The child that list_append added in row.
public c_void* row_child(c_void* row) { unsafe { return gtk_list_box_row_get_child(row); } }

// The children (as list_append added them) of the selected rows, in the
// list's order.
public void selected_rows(c_void* lb, Vec<c_void*, Heap>& out) {
    out->clear();
    unsafe {
        c_void* first = gtk_list_box_get_selected_rows(lb);
        c_void* l = first;
        // struct GList { gpointer data; GList* next; GList* prev; }
        while (l != null) {
            c_void** data = ptr_from_addr::<c_void*>(addr(l));
            c_void** next = ptr_from_addr::<c_void*>(addr(l) + 8);
            out->push(gtk_list_box_row_get_child(*data));
            l = *next;
        }
        g_list_free(first);
    }
}

public c_void* entry() { unsafe { return gtk_entry_new(); } }
public str<'static> entry_text(c_void* e) { unsafe { return ffi.to_str(gtk_editable_get_text(e)); } }
public void set_entry_text(c_void* e, str text) {
    u8[TEXT_MAX] b = {};
    unsafe {
        gtk_editable_set_text(e, cstr(text, &mut b));
        gtk_editable_set_position(e, -1);
    }
}
// Selects the bytes [start, end) of e's text: GTK counts characters, so
// the caller passes character positions.
public void entry_select(c_void* e, usize start, usize end) {
    unsafe { gtk_editable_select_region(e, c_int(start), c_int(end)); }
}

public c_void* image(str path, c_int size) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* i = gtk_image_new_from_file(cstr(path, &mut b));
        gtk_image_set_pixel_size(i, size);
        return i;
    }
}

// The type of a shortcut's function (GtkShortcutFunc: widget, arguments,
// data): returns 1 when it handled the key.
public typedef @callconv(c) c_int fn(c_void*, c_void*, c_void*) Shortcut;

// Calls f when keys (GTK's syntax: "<Control>c", "F2", "<Alt>Up") are
// pressed in w, unless the focused widget used them (a text field keeps
// its Delete and <Control>c).
public void shortcut(c_void* w, str keys, Shortcut f) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* c = gtk_shortcut_controller_new();
        c_void* t = gtk_shortcut_trigger_parse_string(cstr(keys, &mut b));
        if (t == null) return;
        gtk_shortcut_controller_add_shortcut(c, gtk_shortcut_new(t, gtk_callback_action_new(f, null, null)));
        gtk_widget_add_controller(w, c);
    }
}

// The type of a GFileMonitor "changed" handler (monitor, file, other file,
// event, data).
public typedef @callconv(c) void fn(c_void*, c_void*, c_void*, c_int, c_void*) Changed;

// A monitor that calls h when something in folder path changes, or null.
public c_void* watch_folder(str path, Changed h) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* f = g_file_new_for_path(cstr(path, &mut b));
        c_void* err = null;
        c_void* m = g_file_monitor_directory(f, 0, null, &mut err);
        g_object_unref(f);
        if (m == null) {
            if (err != null) g_error_free(err);
            return null;
        }
        g_signal_connect_data(m, c"changed", ptr_cast::<c_void*>(h), null, null, 0);
        return m;
    }
}
public void unwatch(c_void* m) {
    if (m == null) return;
    unsafe {
        g_file_monitor_cancel(m);
        g_object_unref(m);
    }
}

public void set_title(c_void* win, str title) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_window_set_title(win, cstr(title, &mut b)); }
}

// ---- Used by QuasarOS Launcher -------------------------------------------------

public void quit(c_void* app) { unsafe { g_application_quit(app); } }
public void destroy(c_void* win) { unsafe { gtk_window_destroy(win); } }
public void fixed_size(c_void* win) { unsafe { gtk_window_set_resizable(win, 0); } }
public bool is_active(c_void* win) { unsafe { return gtk_window_is_active(win) != 0; } }

// An image of size pixels of the icon g_icon_to_string described (a theme
// icon name or a file's path); the generic program icon when it cannot be
// read.
public c_void* icon(str description, c_int size) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* err = null;
        c_void* g = g_icon_new_for_string(cstr(description, &mut b), &mut err);
        c_void* i = null;
        if (g == null) {
            if (err != null) g_error_free(err);
            i = gtk_image_new_from_icon_name(c"application-x-executable");
        } else {
            i = gtk_image_new_from_gicon(g);
            g_object_unref(g);
        }
        gtk_image_set_pixel_size(i, size);
        return i;
    }
}

// A list of which one row is selected, activated by a click or Enter.
public c_void* single_list_box() {
    unsafe {
        c_void* lb = gtk_list_box_new();
        gtk_list_box_set_selection_mode(lb, SELECTION_SINGLE);
        gtk_list_box_set_activate_on_single_click(lb, 1);
        gtk_widget_set_vexpand(lb, 1);
        return lb;
    }
}

// The index of the selected row, or -1.
public i32 selected_index(c_void* lb) {
    unsafe {
        c_void* r = gtk_list_box_get_selected_row(lb);
        return r == null ? -1 : i32(gtk_list_box_row_get_index(r));
    }
}

// The index of a row (a GtkListBoxRow, as "row-activated" passes it).
public i32 row_index(c_void* row) { unsafe { return i32(gtk_list_box_row_get_index(row)); } }

// Scrolls the list in a scrolled() window so that row is visible.
public void scroll_to(c_void* lb, c_void* row) {
    unsafe {
        c_void* vp = gtk_widget_get_parent(lb);
        if (vp != null && row != null) gtk_viewport_scroll_to(vp, row, null);
    }
}

// Like shortcut, but before the focused widget sees the keys: the search
// field would use Up, Down and Page Up/Down otherwise.
public void key(c_void* w, str keys, Shortcut f) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* c = gtk_shortcut_controller_new();
        gtk_event_controller_set_propagation_phase(c, PHASE_CAPTURE);
        c_void* t = gtk_shortcut_trigger_parse_string(cstr(keys, &mut b));
        if (t == null) return;
        gtk_shortcut_controller_add_shortcut(c, gtk_shortcut_new(t, gtk_callback_action_new(f, null, null)));
        gtk_widget_add_controller(w, c);
    }
}

public void placeholder(c_void* e, str text) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_entry_set_placeholder_text(e, cstr(text, &mut b)); }
}

// ---- Used by QuasarOS Dock ---------------------------------------------------------

public constexpr c_int POS_TOP = 2;
// GIOCondition: G_IO_IN | G_IO_ERR | G_IO_HUP.
public constexpr c_int FD_READABLE = 1 | 8 | 16;

// A button showing child, with no frame.
public c_void* plain_button(c_void* child) {
    unsafe {
        c_void* b = gtk_button_new();
        gtk_button_set_child(b, child);
        gtk_widget_add_css_class(b, c"flat");
        return b;
    }
}

// The type of GtkGestureClick's "pressed" handler (gesture, presses, x, y,
// data).
public typedef @callconv(c) void fn(c_void*, c_int, f64, f64, c_void*) Pressed;

// Calls h when mouse button (2 middle, 3 right) is pressed on w.
public void on_press(c_void* w, u32 button, Pressed h) {
    unsafe {
        c_void* g = gtk_gesture_click_new();
        gtk_gesture_single_set_button(g, c_uint(button));
        g_signal_connect_data(g, c"pressed", ptr_cast::<c_void*>(h), null, null, 0);
        gtk_widget_add_controller(w, g);
    }
}

// The widget a gesture (as "pressed" passes it) is attached to.
public c_void* gesture_widget(c_void* g) { unsafe { return gtk_event_controller_get_widget(g); } }

// A popover above w showing child. The caller removes it with
// remove_popover before w goes.
public c_void* popover(c_void* w, c_void* child) {
    unsafe {
        c_void* p = gtk_popover_new();
        gtk_popover_set_child(p, child);
        gtk_popover_set_position(p, POS_TOP);
        gtk_widget_set_parent(p, w);
        return p;
    }
}
public void popup(c_void* p) { unsafe { gtk_popover_popup(p); } }
public void popdown(c_void* p) { unsafe { gtk_popover_popdown(p); } }
public void remove_popover(c_void* p) { unsafe { gtk_widget_unparent(p); } }

public void remove_css_class(c_void* w, str cls) {
    u8[TEXT_MAX] b = {};
    unsafe { gtk_widget_remove_css_class(w, cstr(cls, &mut b)); }
}

// The type of a GUnixFDSourceFunc (fd, condition, data): returns 0 to stop
// watching.
public typedef @callconv(c) c_int fn(c_int, c_int, c_void*) FdReady;

// Calls f from the main loop whenever fd can be read or is closed.
public void watch_fd(i32 fd, FdReady f) { unsafe { g_unix_fd_add(c_int(fd), FD_READABLE, f, null); } }

// Calls h (monitor, data) when the installed applications change. GIO
// sends it only after the list has been read once (g_app_info_get_all).
public void on_apps_changed(Handler2 h) {
    unsafe { g_signal_connect_data(g_app_info_monitor_get(), c"changed", ptr_cast::<c_void*>(h), null, null, 0); }
}
