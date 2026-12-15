// desktop.settings.model: what QuasarOS Settings shows and changes
// (docs/DESKTOP.md D4, DD-9), as pure functions over the text that
// Debian's tools print, so that the unit tests cover every rule. Nothing
// here runs a command or touches a file.
//
// Sources:
//   network   nmcli -t (terse: fields separated by ':', with '\:' and '\\'
//             inside a field)
//   sound     wpctl status (the "Audio" section's "Sinks:") and
//             wpctl get-volume
//   display   wlr-randr (text output), and the user's saved choices,
//             ~/.config/quasaros/displays: one "OUTPUT WIDTHxHEIGHT SCALE"
//             line per output
//   about     /etc/os-release, /proc/meminfo, /proc/cpuinfo
@mode(controlled) module desktop.settings.model;
import core.fmt;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

public String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// ---- Text helpers ----------------------------------------------------------

public bool starts_with(str s, str p) { return s.len >= p.len && s.sub(0, p.len) == p; }

public bool ends_with(str s, str p) { return s.len >= p.len && s.sub(s.len - p.len, s.len) == p; }

bool space(u8 c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

// s without leading and trailing white space.
public str<'a> trim<'a>(str<'a> s) {
    usize a = 0;
    usize b = s.len;
    while (a < b && space(s[a])) a++;
    while (b > a && space(s[b - 1])) b--;
    return s.sub(a, b);
}

// The end of the line that starts at start (the index of its '\n', or
// t.len).
public usize line_end(str t, usize start) {
    usize e = start;
    while (e < t.len && t[e] != '\n') e++;
    return e;
}

// The index of byte c in s at or after from, or s.len.
public usize find_byte(str s, u8 c, usize from) {
    usize i = from;
    while (i < s.len && s[i] != c) i++;
    return i;
}

// The index of p in s at or after from, or s.len.
public usize find(str s, str p, usize from) {
    if (p.len == 0) return from;
    usize i = from;
    while (i + p.len <= s.len) {
        if (s.sub(i, i + p.len) == p) return i;
        i++;
    }
    return s.len;
}

// A decimal number of at most 9 digits; false for anything else.
public bool parse_u32(str s, u32& out) {
    if (s.len == 0 || s.len > 9) return false;
    u32 v = 0;
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < '0' || s[i] > '9') return false;
        v = v * 10 + u32(s[i] - '0');
    }
    *out = v;
    return true;
}

// Appends s quoted for /bin/sh (single quotes).
public void push_shell_quoted(String<Heap>& out, str s) {
    out->push('\'');
    for (usize i = 0; i < s.len; i++) {
        if (s[i] == '\'') { out->push_str("'\\''"); } else { out->push(s[i]); }
    }
    out->push('\'');
}

// ---- Network (nmcli -t) ----------------------------------------------------

// Splits one line of nmcli's terse output into its fields, undoing the
// '\:' and '\\' escapes.
public void terse_fields(str line, Vec<String<Heap>, Heap>& out) {
    out->clear();
    String<Heap> f = owned("");
    usize i = 0;
    while (i < line.len) {
        u8 c = line[i];
        if (c == '\\' && i + 1 < line.len) {
            f.push(line[i + 1]);
            i += 2;
            continue;
        }
        if (c == ':') {
            out->push(f);
            f = owned("");
            i++;
            continue;
        }
        f.push(c);
        i++;
    }
    out->push(f);
}

// One network interface: nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device.
public struct Device {
    public String<Heap> name;
    public String<Heap> kind;
    public String<Heap> state;
    public String<Heap> connection;
}

// The interfaces in text, without the loopback interface. Lines that do
// not have four fields are skipped.
public void parse_devices(str text, Vec<Device, Heap>& out) {
    out->clear();
    Vec<String<Heap>, Heap> f = Vec::<String<Heap>, Heap>.with(Heap.new());
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str line = text.sub(p, e);
        p = e + 1;
        if (trim(line).len == 0) continue;
        terse_fields(line, &mut f);
        if (f.len() != 4) continue;
        if (f.at(1)->as_str() == "loopback") continue;
        out->push(Device{.name = owned(f.at(0)->as_str()), .kind = owned(f.at(1)->as_str()),
                         .state = owned(f.at(2)->as_str()), .connection = owned(f.at(3)->as_str())});
    }
}

// A saved connection: nmcli -t -f NAME,UUID,TYPE,DEVICE connection show.
// device is empty when the connection is not active.
public struct Connection {
    public String<Heap> name;
    public String<Heap> uuid;
    public String<Heap> kind;
    public String<Heap> device;
}

public void parse_connections(str text, Vec<Connection, Heap>& out) {
    out->clear();
    Vec<String<Heap>, Heap> f = Vec::<String<Heap>, Heap>.with(Heap.new());
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str line = text.sub(p, e);
        p = e + 1;
        if (trim(line).len == 0) continue;
        terse_fields(line, &mut f);
        if (f.len() != 4) continue;
        if (f.at(2)->as_str() == "loopback") continue;
        out->push(Connection{.name = owned(f.at(0)->as_str()), .uuid = owned(f.at(1)->as_str()),
                             .kind = owned(f.at(2)->as_str()), .device = owned(f.at(3)->as_str())});
    }
}

// The first address in nmcli -t -f IP4.ADDRESS device show DEVICE
// ("IP4.ADDRESS[1]:10.0.2.15/24"), or "".
public str<'a> first_ip4<'a>(str<'a> text) {
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str<'a> line = text.sub(p, e);
        p = e + 1;
        if (!starts_with(line, "IP4.ADDRESS[")) continue;
        usize c = find_byte(line, ':', 0);
        if (c < line.len) return trim(line.sub(c + 1, line.len));
    }
    return "";
}

// nmcli -t networking prints "enabled" or "disabled".
public bool networking_enabled(str text) { return trim(text) == "enabled"; }

// A readable name for an nmcli device type or connection type.
public str<'static> kind_label(str kind) {
    if (kind == "ethernet" || kind == "802-3-ethernet") return "Wired";
    if (kind == "wifi" || kind == "802-11-wireless") return "Wi-Fi";
    if (kind == "bridge") return "Bridge";
    if (kind == "vpn" || kind == "wireguard") return "VPN";
    if (kind == "gsm") return "Mobile broadband";
    if (kind == "bt") return "Bluetooth";
    return "Other";
}

// A readable device state. nmcli prints states such as "connected",
// "connecting (getting IP configuration)", "disconnected", "unavailable",
// "unmanaged".
public str<'static> state_label(str state) {
    if (state == "connected") return "Connected";
    if (starts_with(state, "connected")) return "Connected, limited";
    if (starts_with(state, "connecting")) return "Connecting";
    if (state == "disconnected") return "Disconnected";
    if (state == "unavailable") return "Unavailable";
    if (state == "unmanaged") return "Not managed";
    return "Unknown";
}

// ---- Sound (wpctl) ---------------------------------------------------------

// One output (a PipeWire sink). volume is in percent.
public struct Sink {
    public u32 id;
    public String<Heap> name;
    public bool is_default;
    public u32 volume;
    public bool muted;
}

// A volume as wpctl prints it ("0.40", "1.00", "0.4") in percent,
// rounded to the nearest whole percent; false for anything else.
public bool parse_volume_number(str s, u32& out) {
    usize dot = find_byte(s, '.', 0);
    u32 whole = 0;
    if (!parse_u32(s.sub(0, dot), &mut whole)) return false;
    u32 frac = 0;
    u32 digits = 0;
    if (dot < s.len) {
        str f = s.sub(dot + 1, s.len);
        if (f.len == 0) return false;
        for (usize i = 0; i < f.len; i++) {
            if (f[i] < '0' || f[i] > '9') return false;
            // Keep three digits: percent plus one for rounding.
            if (digits < 3) { frac = frac * 10 + u32(f[i] - '0'); digits++; }
        }
    }
    while (digits < 3) { frac = frac * 10; digits++; }
    *out = whole * 100 + (frac + 5) / 10;
    return true;
}

// Parses one line of the "Sinks:" list, such as
//     " │  *   46. Built-in Audio Analog Stereo        [vol: 0.40]"
//     " │      47. HDMI Output                          [vol: 1.00 MUTED]"
public bool parse_sink_line(str line, Sink& out) {
    // Drop the tree drawing: everything before the first digit, '*' or
    // letter after the vertical bar.
    usize i = 0;
    bool star = false;
    while (i < line.len) {
        u8 c = line[i];
        if (c == '*') { star = true; i++; continue; }
        if (c >= '0' && c <= '9') break;
        i++;
    }
    usize dot = find_byte(line, '.', i);
    if (dot >= line.len) return false;
    u32 id = 0;
    if (!parse_u32(line.sub(i, dot), &mut id)) return false;
    usize open = find(line, "[vol:", dot);
    str name = trim(line.sub(dot + 1, open));
    if (name.len == 0) return false;
    u32 vol = 0;
    bool muted = false;
    if (open < line.len) {
        usize close = find_byte(line, ']', open);
        str v = trim(line.sub(open + 5, close));
        if (ends_with(v, "MUTED")) { muted = true; v = trim(v.sub(0, v.len - 5)); }
        if (!parse_volume_number(v, &mut vol)) return false;
    }
    out->id = id;
    out->name = owned(name);
    out->is_default = star;
    out->volume = vol;
    out->muted = muted;
    return true;
}

// The sinks of wpctl status: the lines after "Sinks:" in the "Audio"
// section, up to the next heading or the end of the section.
public void parse_sinks(str text, Vec<Sink, Heap>& out) {
    out->clear();
    bool audio = false;
    bool sinks = false;
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str line = text.sub(p, e);
        p = e + 1;
        str t = trim(line);
        if (line.len > 0 && line[0] != ' ' && line[0] != '\t') {
            // A section heading: "Audio", "Video", "Settings", "PipeWire ...".
            audio = t == "Audio";
            sinks = false;
            continue;
        }
        if (!audio) continue;
        if (ends_with(t, "Sinks:")) { sinks = true; continue; }
        if (ends_with(t, ":")) { sinks = false; continue; }
        if (!sinks) continue;
        Sink s = Sink{.id = 0, .name = owned(""), .is_default = false, .volume = 0, .muted = false};
        if (parse_sink_line(line, &mut s)) out->push(s);
    }
}

// wpctl get-volume prints "Volume: 0.40" or "Volume: 0.40 [MUTED]".
public bool parse_get_volume(str text, u32& volume, bool& muted) {
    str t = trim(text);
    if (!starts_with(t, "Volume:")) return false;
    str rest = trim(t.sub(7, t.len));
    *muted = false;
    if (ends_with(rest, "[MUTED]")) { *muted = true; rest = trim(rest.sub(0, rest.len - 7)); }
    return parse_volume_number(rest, volume);
}

// A volume in percent as wpctl's argument: 45 gives "0.45", 100 "1.00".
// It is clamped to 0..100: Settings does not amplify.
public String<Heap> volume_arg(u32 percent) {
    u32 p = percent > 100 ? 100 : percent;
    String<Heap> s = owned("");
    fmt.write_to(&mut s, "{}.{}{}", p / 100, (p % 100) / 10, p % 10);
    return s;
}

// ---- Display (wlr-randr) -----------------------------------------------------

public struct Mode {
    public u32 width;
    public u32 height;
    public String<Heap> refresh; // as printed, "74.994003"; "" when not given
    public bool preferred;
    public bool current;
}

public struct Output {
    public String<Heap> name;
    public String<Heap> description;
    public bool enabled;
    public Vec<Mode, Heap> modes;
    public String<Heap> scale; // as printed, "1.000000"
}

// "1280x800 px, 74.994003 Hz (preferred, current)" or "1280x720 px (current)".
public bool parse_mode_line(str line, Mode& out) {
    str t = trim(line);
    usize x = find_byte(t, 'x', 0);
    usize sp = find_byte(t, ' ', 0);
    if (x >= sp || sp >= t.len) return false;
    u32 w = 0;
    u32 h = 0;
    if (!parse_u32(t.sub(0, x), &mut w) || !parse_u32(t.sub(x + 1, sp), &mut h)) return false;
    if (!starts_with(t.sub(sp, t.len), " px")) return false;
    out->width = w;
    out->height = h;
    out->refresh = owned("");
    usize comma = find(t, ", ", sp);
    usize hz = find(t, " Hz", sp);
    if (comma < t.len && hz < t.len && comma < hz) out->refresh = owned(t.sub(comma + 2, hz));
    usize paren = find_byte(t, '(', sp);
    str flags = paren < t.len ? t.sub(paren, t.len) : "";
    out->preferred = find(flags, "preferred", 0) < flags.len;
    out->current = find(flags, "current", 0) < flags.len;
    return true;
}

Output new_output(str name, str description) {
    return Output{.name = owned(name), .description = owned(description), .enabled = false,
                  .modes = Vec::<Mode, Heap>.with(Heap.new()), .scale = owned("")};
}

// The outputs wlr-randr lists. An output starts at a line that does not
// begin with a space: its name, then its description in quotes.
public void parse_outputs(str text, Vec<Output, Heap>& out) {
    out->clear();
    bool in_modes = false;
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str line = text.sub(p, e);
        p = e + 1;
        if (trim(line).len == 0) continue;
        if (line[0] != ' ') {
            usize sp = find_byte(line, ' ', 0);
            str desc = trim(line.sub(sp, line.len));
            if (desc.len >= 2 && desc[0] == '"' && desc[desc.len - 1] == '"') desc = desc.sub(1, desc.len - 1);
            out->push(new_output(line.sub(0, sp), desc));
            in_modes = false;
            continue;
        }
        if (out->len() == 0) continue;
        usize last = out->len() - 1;
        Output& o = out->at_mut(last);
        str t = trim(line);
        if (starts_with(t, "Modes:")) { in_modes = true; continue; }
        // Mode lines are indented further than the output's properties.
        if (in_modes && line.len > 4 && line.sub(0, 4) == "    ") {
            Mode m = Mode{.width = 0, .height = 0, .refresh = owned(""), .preferred = false, .current = false};
            if (parse_mode_line(t, &mut m)) o->modes.push(m);
            continue;
        }
        in_modes = false;
        if (starts_with(t, "Enabled:")) { o->enabled = trim(t.sub(8, t.len)) == "yes"; continue; }
        if (starts_with(t, "Scale:")) { o->scale = owned(trim(t.sub(6, t.len))); continue; }
    }
}

// The scales Settings offers, as wlr-randr takes them.
public str<'static> scale_choice(usize i) {
    str<'static>[5] s = {"1", "1.25", "1.5", "1.75", "2"};
    return i < 5 ? s[i] : "";
}
public usize scale_choices() { return 5; }

// The index of the offered scale nearest to wlr-randr's "1.500000"; 0
// for anything that is not a number.
public usize scale_index(str printed) {
    u32 v = 0;
    if (!parse_volume_number(printed, &mut v)) return 0;   // the same x.yy rule, in hundredths
    u32[5] h = {100, 125, 150, 175, 200};
    usize best = 0;
    u32 dist = 0xffffffff;
    for (usize i = 0; i < 5; i++) {
        u32 d = v > h[i] ? v - h[i] : h[i] - v;
        if (d < dist) { dist = d; best = i; }
    }
    return best;
}

// "1280x800"
public String<Heap> mode_name(u32 w, u32 h) {
    String<Heap> s = owned("");
    fmt.write_to(&mut s, "{}x{}", w, h);
    return s;
}

// "1280x800" as width and height; false for anything else, and for a
// zero width or height.
public bool parse_mode_name(str s, u32& w, u32& h) {
    usize x = find_byte(s, 'x', 0);
    if (x >= s.len) return false;
    if (!parse_u32(s.sub(0, x), w) || !parse_u32(s.sub(x + 1, s.len), h)) return false;
    return *w > 0 && *h > 0;
}

// The distinct sizes of o's modes ("1280x800"), in wlr-randr's order: an
// output can list a size once per refresh rate. Returns the index of the
// current mode's size, or out's length when no mode is current.
public usize mode_names(const Output& o, Vec<String<Heap>, Heap>& out) {
    out->clear();
    usize current = 0;
    bool found = false;
    for (usize i = 0; i < o->modes.len(); i++) {
        const Mode& m = o->modes.at(i);
        String<Heap> name = mode_name(m->width, m->height);
        usize at = out->len();
        for (usize j = 0; j < out->len(); j++) {
            if (out->at(j)->as_str() == name.as_str()) { at = j; break; }
        }
        if (at == out->len()) out->push(name);
        if (m->current) { current = at; found = true; }
    }
    return found ? current : out->len();
}

// One saved choice: OUTPUT WIDTHxHEIGHT SCALE.
public struct DisplayChoice {
    public String<Heap> output;
    public u32 width;
    public u32 height;
    public String<Heap> scale;
}

bool valid_scale(str s) {
    for (usize i = 0; i < scale_choices(); i++) if (scale_choice(i) == s) return true;
    return false;
}

bool valid_output_name(str s) {
    if (s.len == 0 || s.len > 64) return false;
    for (usize i = 0; i < s.len; i++) {
        u8 c = s[i];
        bool ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.';
        if (!ok) return false;
    }
    return true;
}

// Parses one line of the displays file; false for a line that is not a
// valid choice (comments and blank lines are skipped by the caller).
public bool parse_choice(str line, DisplayChoice& out) {
    str t = trim(line);
    usize a = find_byte(t, ' ', 0);
    if (a >= t.len) return false;
    usize b = find_byte(t, ' ', a + 1);
    if (b >= t.len) return false;
    str name = t.sub(0, a);
    str mode = t.sub(a + 1, b);
    str scale = trim(t.sub(b + 1, t.len));
    if (!valid_output_name(name) || !valid_scale(scale)) return false;
    u32 w = 0;
    u32 h = 0;
    if (!parse_mode_name(mode, &mut w, &mut h)) return false;
    out->output = owned(name);
    out->width = w;
    out->height = h;
    out->scale = owned(scale);
    return true;
}

// The valid choices in a displays file. bad counts the other lines that
// are not blank and not comments.
public void parse_choices(str text, Vec<DisplayChoice, Heap>& out, usize& bad) {
    out->clear();
    *bad = 0;
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str t = trim(text.sub(p, e));
        p = e + 1;
        if (t.len == 0 || t[0] == '#') continue;
        DisplayChoice c = DisplayChoice{.output = owned(""), .width = 0, .height = 0, .scale = owned("")};
        if (parse_choice(t, &mut c)) { out->push(c); } else { *bad = *bad + 1; }
    }
}

// Sets output's choice in choices, replacing an earlier one.
public void set_choice(Vec<DisplayChoice, Heap>& choices, str output, u32 w, u32 h, str scale) {
    for (usize i = 0; i < choices->len(); i++) {
        DisplayChoice& c = choices->at_mut(i);
        if (c->output.as_str() == output) {
            c->width = w;
            c->height = h;
            c->scale = owned(scale);
            return;
        }
    }
    choices->push(DisplayChoice{.output = owned(output), .width = w, .height = h, .scale = owned(scale)});
}

// The displays file for choices.
public String<Heap> format_choices(const Vec<DisplayChoice, Heap>& choices) {
    String<Heap> s = owned("# QuasarOS Settings: display choices, applied at login (quasaros-settings(1)).\n");
    for (usize i = 0; i < choices->len(); i++) {
        const DisplayChoice& c = choices->at(i);
        fmt.write_to(&mut s, "{} {}x{} {}\n", c->output.as_str(), c->width, c->height, c->scale.as_str());
    }
    return s;
}

// Whether output o has a mode of w x h.
public bool has_mode(const Output& o, u32 w, u32 h) {
    for (usize i = 0; i < o->modes.len(); i++) {
        const Mode& m = o->modes.at(i);
        if (m->width == w && m->height == h) return true;
    }
    return false;
}

// Whether wlr-randr's message says the compositor cancelled the change
// ("configuration cancelled, please try again").
public bool randr_cancelled(str message) { return find(message, "cancelled", 0) < message.len; }

// The wlr-randr command that applies a choice.
public String<Heap> apply_command(str output, u32 w, u32 h, str scale) {
    String<Heap> s = owned("wlr-randr --output ");
    push_shell_quoted(&mut s, output);
    fmt.write_to(&mut s, " --mode {}x{} --scale {}", w, h, scale);
    return s;
}

// ---- About -------------------------------------------------------------------

// The value of key in an os-release(5) file, without its quotes, or "".
public str<'a> os_release_value<'a>(str<'a> text, str key) {
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str<'a> line = trim(text.sub(p, e));
        p = e + 1;
        if (line.len <= key.len || line.sub(0, key.len) != key || line[key.len] != '=') continue;
        str<'a> v = line.sub(key.len + 1, line.len);
        if (v.len >= 2 && (v[0] == '"' || v[0] == '\'') && v[v.len - 1] == v[0]) v = v.sub(1, v.len - 1);
        return v;
    }
    return "";
}

// MemTotal from /proc/meminfo, in KiB; 0 when missing.
public u64 mem_total_kib(str text) {
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str line = text.sub(p, e);
        p = e + 1;
        if (!starts_with(line, "MemTotal:")) continue;
        str v = trim(line.sub(9, line.len));
        usize sp = find_byte(v, ' ', 0);
        u64 n = 0;
        str digits = v.sub(0, sp);
        for (usize i = 0; i < digits.len; i++) {
            if (digits[i] < '0' || digits[i] > '9') return 0;
            n = n * 10 + u64(digits[i] - '0');
        }
        return n;
    }
    return 0;
}

// KiB as "1.9 GiB" or "512 MiB".
public String<Heap> memory_label(u64 kib) {
    String<Heap> s = owned("");
    if (kib >= 1048576) {
        u64 tenths = (kib * 10 + 524288) / 1048576;
        fmt.write_to(&mut s, "{}.{} GiB", tenths / 10, tenths % 10);
    } else {
        fmt.write_to(&mut s, "{} MiB", (kib + 512) / 1024);
    }
    return s;
}

// The first "model name" in /proc/cpuinfo, or "".
public str<'a> cpu_model<'a>(str<'a> text) {
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        str<'a> line = text.sub(p, e);
        p = e + 1;
        if (!starts_with(line, "model name")) continue;
        usize c = find_byte(line, ':', 0);
        if (c < line.len) return trim(line.sub(c + 1, line.len));
    }
    return "";
}

// The number of "processor" lines in /proc/cpuinfo.
public u32 cpu_count(str text) {
    u32 n = 0;
    usize p = 0;
    while (p < text.len) {
        usize e = line_end(text, p);
        if (starts_with(text.sub(p, e), "processor")) n++;
        p = e + 1;
    }
    return n;
}
