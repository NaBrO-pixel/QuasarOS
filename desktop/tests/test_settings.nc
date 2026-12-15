// Unit tests of desktop.settings.model (the program is tested in
// tests/settings.sh and in the image test).
@mode(controlled) module desktop.tests.test_settings;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.settings.model;

static u32 PASSED = 0;
static u32 FAILED = 0;

void that(bool ok, str what) {
    unsafe {
        if (ok) { PASSED++; } else { FAILED++; io.println("FAIL: {}", what); }
    }
}

void str_eq(str got, str want, str what) {
    that(got == want, what);
    if (got != want) io.println("  got:  [{}]\n  want: [{}]", got, want);
}

void u32_eq(u32 got, u32 want, str what) {
    that(got == want, what);
    if (got != want) io.println("  got:  {}\n  want: {}", got, want);
}

void volume(str s, bool ok, u32 want, str what) {
    u32 v = 7777;
    bool r = model.parse_volume_number(s, &mut v);
    that(r == ok, what);
    if (ok && r) u32_eq(v, want, what);
}

int main(void) {
    // ---- text helpers
    str_eq(model.trim("  a b \t\n"), "a b", "trim");
    str_eq(model.trim(""), "", "trim empty");
    str_eq(model.trim("   "), "", "trim blank");
    u32 n = 0;
    that(model.parse_u32("1280", &mut n) && n == 1280, "parse_u32");
    that(!model.parse_u32("", &mut n), "parse_u32 empty");
    that(!model.parse_u32("12a", &mut n), "parse_u32 letter");
    that(!model.parse_u32("-1", &mut n), "parse_u32 sign");
    that(!model.parse_u32("1234567890", &mut n), "parse_u32 too long");
    u32_eq(u32(model.find("abcabc", "ca", 0)), 2, "find");
    u32_eq(u32(model.find("abc", "x", 0)), 3, "find missing");
    String<Heap> q = model.owned("x ");
    model.push_shell_quoted(&mut q, "it's");
    str_eq(q.as_str(), "x 'it'\\''s'", "shell quoting");

    // ---- nmcli terse fields
    Vec<String<Heap>, Heap> f = Vec::<String<Heap>, Heap>.with(Heap.new());
    model.terse_fields("enp0s2:ethernet:connected:Wired connection 1", &mut f);
    that(f.len() == 4, "four fields");
    str_eq(f.at(3)->as_str(), "Wired connection 1", "field with spaces");
    model.terse_fields("a\\:b:c\\\\d:", &mut f);
    that(f.len() == 3, "escaped colon is not a separator");
    str_eq(f.at(0)->as_str(), "a:b", "escaped colon");
    str_eq(f.at(1)->as_str(), "c\\d", "escaped backslash");
    str_eq(f.at(2)->as_str(), "", "empty last field");

    Vec<model.Device, Heap> devs = Vec::<model.Device, Heap>.with(Heap.new());
    model.parse_devices("enp0s2:ethernet:connected:Wired connection 1\nlo:loopback:connected (externally):lo\nwlp1s0:wifi:disconnected:\nbad line\n", &mut devs);
    that(devs.len() == 2, "devices without loopback and bad lines");
    str_eq(devs.at(0)->name.as_str(), "enp0s2", "device name");
    str_eq(devs.at(0)->connection.as_str(), "Wired connection 1", "device connection");
    str_eq(devs.at(1)->kind.as_str(), "wifi", "second device kind");
    str_eq(devs.at(1)->connection.as_str(), "", "no connection");

    Vec<model.Connection, Heap> cons = Vec::<model.Connection, Heap>.with(Heap.new());
    model.parse_connections("Wired connection 1:3c1e0d3a-1b2c-4d5e-8f90-123456789abc:802-3-ethernet:enp0s2\nHome\\: 5G:0a1b2c3d-0000-4000-8000-000000000001:802-11-wireless:\nlo:6b0f6f6a-0000-4000-8000-000000000002:loopback:lo\n", &mut cons);
    that(cons.len() == 2, "connections without loopback");
    str_eq(cons.at(1)->name.as_str(), "Home: 5G", "connection name with colon");
    str_eq(cons.at(1)->device.as_str(), "", "inactive connection");
    str_eq(model.kind_label(cons.at(0)->kind.as_str()), "Wired", "wired label");
    str_eq(model.kind_label(cons.at(1)->kind.as_str()), "Wi-Fi", "wifi label");
    str_eq(model.kind_label("something"), "Other", "other label");
    str_eq(model.first_ip4("IP4.ADDRESS[1]:10.0.2.15/24\nIP4.ADDRESS[2]:192.168.1.2/24\n"), "10.0.2.15/24", "first address");
    str_eq(model.first_ip4("IP4.GATEWAY:10.0.2.2\n"), "", "no address");
    that(model.networking_enabled("enabled\n"), "networking enabled");
    that(!model.networking_enabled("disabled\n"), "networking disabled");
    str_eq(model.state_label("connected"), "Connected", "state connected");
    str_eq(model.state_label("connected (site only)"), "Connected, limited", "state limited");
    str_eq(model.state_label("connecting (getting IP configuration)"), "Connecting", "state connecting");
    str_eq(model.state_label("unavailable"), "Unavailable", "state unavailable");
    str_eq(model.state_label("weird"), "Unknown", "state unknown");

    // ---- volumes
    volume("0.40", true, 40, "0.40");
    volume("1.00", true, 100, "1.00");
    volume("0.4", true, 40, "0.4");
    volume("0.455", true, 46, "rounds half up");
    volume("1.5", true, 150, "above 100");
    volume("1", true, 100, "whole number");
    volume("abc", false, 0, "not a number");
    volume("0.", false, 0, "no fraction digits");
    volume("", false, 0, "empty");
    str_eq(model.volume_arg(45).as_str(), "0.45", "volume argument");
    str_eq(model.volume_arg(5).as_str(), "0.05", "small volume argument");
    str_eq(model.volume_arg(100).as_str(), "1.00", "full volume argument");
    str_eq(model.volume_arg(140).as_str(), "1.00", "volume argument is clamped");
    u32 v = 0;
    bool m = true;
    that(model.parse_get_volume("Volume: 0.35\n", &mut v, &mut m) && v == 35 && !m, "get-volume");
    that(model.parse_get_volume("Volume: 0.35 [MUTED]\n", &mut v, &mut m) && v == 35 && m, "get-volume muted");
    that(!model.parse_get_volume("Translate ID failed\n", &mut v, &mut m), "get-volume error");

    // ---- wpctl status
    str status = "PipeWire 'pipewire-0' [1.4.2, ada@quasaros, cookie:12345]\n └─ Clients:\n        33. WirePlumber                         [1.4.2, ada@quasaros, pid:801]\n\nAudio\n ├─ Devices:\n │      45. Built-in Audio                      [alsa]\n │  \n ├─ Sinks:\n │  *   46. Built-in Audio Analog Stereo        [vol: 0.40]\n │      52. HDMI / DisplayPort 2 Output         [vol: 1.00 MUTED]\n │  \n ├─ Sources:\n │  *   47. Built-in Audio Analog Stereo        [vol: 1.00]\n │  \n ├─ Filters:\n │  \n └─ Streams:\n\nVideo\n ├─ Devices:\n │  \n ├─ Sinks:\n │      60. Not audio                           [vol: 1.00]\n │  \n └─ Streams:\n\nSettings\n └─ Default Configured Devices:\n         0. Audio/Sink    alsa_output.pci-0000_00_1b.0.analog-stereo\n";
    Vec<model.Sink, Heap> sinks = Vec::<model.Sink, Heap>.with(Heap.new());
    model.parse_sinks(status, &mut sinks);
    that(sinks.len() == 2, "two audio sinks, not sources or video");
    if (sinks.len() == 2) {
        u32_eq(sinks.at(0)->id, 46, "sink id");
        str_eq(sinks.at(0)->name.as_str(), "Built-in Audio Analog Stereo", "sink name");
        that(sinks.at(0)->is_default, "default sink");
        u32_eq(sinks.at(0)->volume, 40, "sink volume");
        that(!sinks.at(0)->muted, "sink not muted");
        str_eq(sinks.at(1)->name.as_str(), "HDMI / DisplayPort 2 Output", "second sink name");
        that(!sinks.at(1)->is_default, "second sink not default");
        that(sinks.at(1)->muted, "second sink muted");
    }
    model.parse_sinks("Audio\n ├─ Sinks:\n │  \n └─ Streams:\n", &mut sinks);
    that(sinks.len() == 0, "no sinks");
    model.parse_sinks("", &mut sinks);
    that(sinks.len() == 0, "empty status");

    // ---- wlr-randr
    str randr = "Virtual-1 \"Red Hat, Inc. QEMU Monitor (Virtual-1)\"\n  Make: Red Hat, Inc.\n  Model: QEMU Monitor\n  Serial: (null)\n  Physical size: 0x0 mm\n  Enabled: yes\n  Modes:\n    1280x800 px, 74.994003 Hz (preferred, current)\n    1024x768 px, 60.004002 Hz\n    800x600 px, 60.316540 Hz\n  Position: 0,0\n  Transform: normal\n  Scale: 1.500000\n  Adaptive Sync: disabled\nHEADLESS-1 \"Headless output 1\"\n  Enabled: no\n  Modes:\n    1280x720 px (current)\n  Scale: 1.000000\n";
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    model.parse_outputs(randr, &mut outs);
    that(outs.len() == 2, "two outputs");
    if (outs.len() == 2) {
        const model.Output& o = outs.at(0);
        str_eq(o->name.as_str(), "Virtual-1", "output name");
        str_eq(o->description.as_str(), "Red Hat, Inc. QEMU Monitor (Virtual-1)", "output description");
        that(o->enabled, "output enabled");
        that(o->modes.len() == 3, "three modes");
        if (o->modes.len() == 3) {
            u32_eq(o->modes.at(0)->width, 1280, "mode width");
            u32_eq(o->modes.at(0)->height, 800, "mode height");
            str_eq(o->modes.at(0)->refresh.as_str(), "74.994003", "mode refresh");
            that(o->modes.at(0)->preferred && o->modes.at(0)->current, "preferred and current");
            that(!o->modes.at(1)->current && !o->modes.at(1)->preferred, "other mode");
        }
        str_eq(o->scale.as_str(), "1.500000", "scale");
        that(model.has_mode(o, 1024, 768), "has mode");
        that(!model.has_mode(o, 1920, 1080), "has no mode");
        const model.Output& h = outs.at(1);
        that(!h->enabled, "second output disabled");
        that(h->modes.len() == 1 && h->modes.at(0)->current, "mode without refresh");
        str_eq(h->modes.at(0)->refresh.as_str(), "", "no refresh");
    }
    model.Mode md = model.Mode{.width = 0, .height = 0, .refresh = model.owned(""), .preferred = false, .current = false};
    that(!model.parse_mode_line("Position: 0,0", &mut md), "not a mode line");
    that(!model.parse_mode_line("1280x800", &mut md), "mode line without px");
    u32_eq(u32(model.scale_index("1.500000")), 2, "scale index 1.5");
    u32_eq(u32(model.scale_index("1.000000")), 0, "scale index 1");
    u32_eq(u32(model.scale_index("2.000000")), 4, "scale index 2");
    u32_eq(u32(model.scale_index("1.300000")), 1, "nearest scale");
    u32_eq(u32(model.scale_index("junk")), 0, "scale index of junk");
    str_eq(model.mode_name(1024, 768).as_str(), "1024x768", "mode name");

    // ---- saved display choices
    Vec<model.DisplayChoice, Heap> ch = Vec::<model.DisplayChoice, Heap>.with(Heap.new());
    usize bad = 99;
    model.parse_choices("# comment\n\nVirtual-1 1024x768 1.5\nHDMI-A-1 1920x1080 2\nbad\nX 10x10 3\nY 0x768 1\nZ$ 10x10 1\nW 10y10 1\n", &mut ch, &mut bad);
    that(ch.len() == 2, "two valid choices");
    u32_eq(u32(bad), 5, "five bad lines");
    if (ch.len() == 2) {
        str_eq(ch.at(0)->output.as_str(), "Virtual-1", "choice output");
        u32_eq(ch.at(0)->width, 1024, "choice width");
        str_eq(ch.at(0)->scale.as_str(), "1.5", "choice scale");
    }
    model.set_choice(&mut ch, "Virtual-1", 800, 600, "1");
    model.set_choice(&mut ch, "DP-1", 2560, 1440, "1.25");
    that(ch.len() == 3, "set replaces and adds");
    str_eq(model.format_choices(&ch).as_str(),
           "# QuasarOS Settings: display choices, applied at login (quasaros-settings(1)).\nVirtual-1 800x600 1\nHDMI-A-1 1920x1080 2\nDP-1 2560x1440 1.25\n",
           "format choices");
    Vec<model.DisplayChoice, Heap> again = Vec::<model.DisplayChoice, Heap>.with(Heap.new());
    model.parse_choices(model.format_choices(&ch).as_str(), &mut again, &mut bad);
    that(again.len() == 3 && bad == 0, "formatted choices parse back");
    that(model.randr_cancelled("configuration cancelled, please try again\n"), "cancelled change");
    that(!model.randr_cancelled("failed to apply configuration\n"), "failed change is not cancelled");
    that(!model.randr_cancelled(""), "no message");
    str_eq(model.apply_command("Virtual-1", 1024, 768, "1.5").as_str(),
           "wlr-randr --output 'Virtual-1' --mode 1024x768 --scale 1.5", "apply command");

    // ---- mode names
    u32 mw = 0;
    u32 mh = 0;
    that(model.parse_mode_name("1920x1080", &mut mw, &mut mh) && mw == 1920 && mh == 1080, "mode name");
    that(!model.parse_mode_name("1920x0", &mut mw, &mut mh), "zero height rejected");
    that(!model.parse_mode_name("1920", &mut mw, &mut mh), "no x rejected");
    that(!model.parse_mode_name("x1080", &mut mw, &mut mh), "no width rejected");
    that(!model.parse_mode_name("19a0x1080", &mut mw, &mut mh), "non-digit rejected");
    str dup = "HDMI-A-1 \"Monitor\"\n  Enabled: yes\n  Modes:\n    1920x1080 px, 60.000000 Hz (preferred)\n    1920x1080 px, 50.000000 Hz\n    1280x720 px, 60.000000 Hz (current)\n    1280x720 px, 50.000000 Hz\n    800x600 px, 60.317001 Hz\n  Scale: 1.000000\n";
    Vec<model.Output, Heap> douts = Vec::<model.Output, Heap>.with(Heap.new());
    model.parse_outputs(dup, &mut douts);
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    that(douts.len() == 1, "duplicate-mode output parsed");
    if (douts.len() == 1) {
        usize cur = model.mode_names(douts.at(0), &mut names);
        that(names.len() == 3, "distinct mode sizes");
        that(cur == 1, "current size index");
        if (names.len() == 3) {
            str_eq(names.at(0)->as_str(), "1920x1080", "first size");
            str_eq(names.at(2)->as_str(), "800x600", "last size");
        }
        douts.at_mut(0)->modes.at_mut(2)->current = false;
        that(model.mode_names(douts.at(0), &mut names) == 3, "no current mode gives the length");
        douts.at_mut(0)->modes.clear();
        that(model.mode_names(douts.at(0), &mut names) == 0 && names.len() == 0, "no modes");
    }

    // ---- about
    str osr = "PRETTY_NAME=\"Debian GNU/Linux 13 (trixie)\"\nNAME=\"Debian GNU/Linux\"\nVERSION_ID=\"13\"\nID=debian\nPRETTY=x\n";
    str_eq(model.os_release_value(osr, "PRETTY_NAME"), "Debian GNU/Linux 13 (trixie)", "os-release quoted");
    str_eq(model.os_release_value(osr, "ID"), "debian", "os-release plain");
    str_eq(model.os_release_value(osr, "PRETTY"), "x", "os-release key prefix");
    str_eq(model.os_release_value(osr, "MISSING"), "", "os-release missing");
    that(model.mem_total_kib("MemTotal:        2012345 kB\nMemFree: 1 kB\n") == 2012345, "MemTotal");
    that(model.mem_total_kib("MemFree: 1 kB\n") == 0, "no MemTotal");
    str_eq(model.memory_label(2012345).as_str(), "1.9 GiB", "GiB label");
    str_eq(model.memory_label(524288).as_str(), "512 MiB", "MiB label");
    str cpu = "processor\t: 0\nmodel name\t: QEMU Virtual CPU version 2.5+\nprocessor\t: 1\nmodel name\t: QEMU Virtual CPU version 2.5+\n";
    str_eq(model.cpu_model(cpu), "QEMU Virtual CPU version 2.5+", "cpu model");
    u32_eq(model.cpu_count(cpu), 2, "cpu count");
    str_eq(model.cpu_model(""), "", "no cpu model");

    unsafe {
        io.println("test_settings: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
