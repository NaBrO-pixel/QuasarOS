// desktop.launcher.model: the applications QuasarOS Launcher offers, and
// how a search ranks them (docs/DESKTOP.md D6, DD-11). Pure functions, so
// the unit tests cover every rule; desktop.launcher.system fills the
// lists from GIO and from `quasar list --tsv`.
//
// An application is either a desktop entry (GIO's list, which every
// freedesktop.org launcher reads), or a macOS bundle that Quasar lists
// and no desktop entry stands for. Entries written by quasar-app-entries
// name their bundle (X-Quasar-Bundle), so the two are joined by the
// bundle's path, and the entry gets Quasar's status.
@mode(controlled) module desktop.launcher.model;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.entries.entry;

public String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The prefix of the ID of a bundle that has no desktop entry.
public str<'static> bundle_prefix() { return "quasar:"; }

public struct App {
    public String<Heap> id;          // desktop file ID ("foot.desktop"), or "quasar:" + bundle path
    public String<Heap> name;
    public String<Heap> generic;     // GenericName, or ""
    public String<Heap> keywords;    // Keywords, ';'-separated, or ""
    public String<Heap> bundle;      // the bundle's path for a macOS application, else ""
    public String<Heap> identifier;  // its CFBundleIdentifier, or ""
    public String<Heap> status;      // Quasar's status ("x86_64", "shadowed", a reason), or ""
    public u32 uses;                 // times started from the launcher
    public String<Heap> icon;        // the entry's icon (g_icon_to_string), or ""
    public String<Heap> wm_class;    // the entry's StartupWMClass, or ""
    public bool graphical;           // a macOS application that loads AppKit (DD-12)
}

public App app(str id, str name, str generic, str keywords, str bundle) {
    return App{.id = owned(id), .name = owned(name), .generic = owned(generic), .keywords = owned(keywords),
               .bundle = owned(bundle), .identifier = owned(""), .status = owned(""), .uses = 0,
               .icon = owned(""), .wm_class = owned(""), .graphical = false};
}

// Whether a is a macOS application.
public bool macos(const App& a) { return a->bundle.len() > 0; }

// Whether a can be started: a native application, or a bundle Quasar can
// load and no earlier bundle hides. A bundle whose entry exists but which
// Quasar no longer lists (status "") cannot.
public bool runnable(const App& a) { return !macos(a) || a->status.as_str() == "x86_64"; }

// Why a cannot be started, as the launcher shows it; "" when it can.
public String<Heap> reason(const App& a) {
    if (runnable(a)) return owned("");
    str s = a->status.as_str();
    if (s == "") return owned("Quasar does not list this application any more.");
    if (s == "shadowed") return owned("Another application with the same name or identifier is used instead.");
    String<Heap> r = owned("Quasar cannot run it: ");
    r.push_str(s);
    r.push('.');
    return r;
}

// ---- How the window shows an application --------------------------------------

// The icon the window shows: the entry's, else a generic program icon.
public str icon_name(const App& a) {
    return a->icon.len() > 0 ? a->icon.as_str() : "application-x-executable";
}

// The line under the name: why a cannot be started; else its generic name
// ("Terminal"), or "macOS application" for a bundle without one; else "".
public String<Heap> detail(const App& a) {
    if (!runnable(a)) return reason(a);
    if (a->generic.len() > 0) return owned(a->generic.as_str());
    return owned(macos(a) ? "macOS application" : "");
}

// The row selected after moving by delta (Up -1, Down +1, Page Up/Down
// more) from row current in a list of n rows; it stops at either end.
// n == 0 gives 0.
public usize move_selection(usize current, usize n, i32 delta) {
    if (n == 0) return 0;
    usize c = current < n ? current : n - 1;
    if (delta < 0) {
        usize d = usize(-delta);
        return d > c ? 0 : c - d;
    }
    usize d = usize(delta);
    return d >= n - c ? n - 1 : c + d;
}

// ---- Joining with Quasar's list ---------------------------------------------

// Parses `quasar list --tsv` into rows; returns the number of lines that
// were not rows (they are skipped).
public usize parse_rows(str text, Vec<entry.Row, Heap>& out) {
    usize bad = 0;
    usize start = 0;
    for (usize i = 0; i <= text.len; i++) {
        if (i == text.len || text[i] == '\n') {
            str line = text.sub(start, i);
            start = i + 1;
            if (line.len == 0) continue;
            entry.Row r = entry.empty_row();
            if (entry.parse_row(line, &mut r)) { out->push(r); } else { bad++; }
        }
    }
    return bad;
}

// Gives each macOS application among apps the identifier and status of its
// bundle, and appends an application for every bundle no entry stands
// for. Rows of bundles whose names hold control characters never come
// (Quasar skips them).
public void join(Vec<App, Heap>& apps, const Vec<entry.Row, Heap>& rows) {
    usize n = apps->len();
    for (usize r = 0; r < rows->len(); r++) {
        const entry.Row& row = rows->at(r);
        bool found = false;
        for (usize i = 0; i < n; i++) {
            App& a = apps->at_mut(i);
            if (a->bundle.len() > 0 && a->bundle.as_str() == row->bundle.as_str()) {
                a->identifier = owned(row->id.as_str());
                a->status = owned(row->status.as_str());
                a->graphical = row->graphical;
                found = true;
            }
        }
        if (found) continue;
        String<Heap> id = owned(bundle_prefix());
        id.push_str(row->bundle.as_str());
        App b = app(id.as_str(), row->name.as_str(), "", "", row->bundle.as_str());
        b.identifier = owned(row->id.as_str());
        b.status = owned(row->status.as_str());
        b.graphical = row->graphical;
        apps->push(b);
    }
}

// ---- Searching --------------------------------------------------------------

u8 fold(u8 c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

// The order of names: ignoring ASCII case, then bytewise (as Files sorts).
public i32 compare_names(str a, str b) {
    usize n = a.len < b.len ? a.len : b.len;
    for (usize i = 0; i < n; i++) {
        u8 x = fold(a[i]);
        u8 y = fold(b[i]);
        if (x != y) return x < y ? -1 : 1;
    }
    if (a.len != b.len) return a.len < b.len ? -1 : 1;
    for (usize i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return 0;
}

// Whether text holds word at i, ignoring ASCII case.
bool at(str text, usize i, str word) {
    if (i + word.len > text.len) return false;
    for (usize k = 0; k < word.len; k++) {
        if (fold(text[i + k]) != fold(word[k])) return false;
    }
    return true;
}

bool separator(u8 c) { return c == ' ' || c == '-' || c == '_' || c == '.' || c == ';' || c == '/' || c == '('; }

// How word occurs in text: 3 at the start, 2 at the start of a later word,
// 1 elsewhere, 0 not at all.
public u32 occurs(str text, str word) {
    if (word.len == 0) return 3;
    if (at(text, 0, word)) return 3;
    u32 best = 0;
    for (usize i = 1; i < text.len; i++) {
        if (at(text, i, word)) {
            if (separator(text[i - 1])) return 2;
            best = 1;
        }
    }
    return best;
}

// The score of one query word for a: the name counts most, then the
// generic name, the keywords and the bundle identifier. 0: no match.
u32 word_score(const App& a, str word) {
    u32 n = occurs(a->name.as_str(), word);
    if (n == 3) return 100;
    if (n == 2) return 80;
    if (n == 1) return 60;
    u32 g = occurs(a->generic.as_str(), word);
    if (g >= 2) return 40;
    // keywords: only from the start of a keyword
    if (occurs(a->keywords.as_str(), word) >= 2) return 30;
    if (g == 1) return 20;
    if (occurs(a->identifier.as_str(), word) > 0) return 10;
    return 0;
}

// The score of query (words separated by spaces) for a: the sum over its
// words, 0 when one word does not match. An empty query matches everything
// with score 1.
public u32 score(const App& a, str query) {
    u32 total = 0;
    usize start = 0;
    bool words = false;
    for (usize i = 0; i <= query.len; i++) {
        if (i == query.len || query[i] == ' ' || query[i] == '\t') {
            if (i > start) {
                u32 s = word_score(a, query.sub(start, i));
                if (s == 0) return 0;
                total = total + s;
                words = true;
            }
            start = i + 1;
        }
    }
    return words ? total : 1;
}

// Whether a comes before b among results with the given scores: higher
// score, then runnable before not, then more uses, then name, then ID.
bool ahead(const App& a, u32 sa, const App& b, u32 sb) {
    if (sa != sb) return sa > sb;
    bool ra = runnable(a);
    if (ra != runnable(b)) return ra;
    if (a->uses != b->uses) return a->uses > b->uses;
    i32 c = compare_names(a->name.as_str(), b->name.as_str());
    if (c != 0) return c < 0;
    return compare_names(a->id.as_str(), b->id.as_str()) < 0;
}

// The positions in apps of the applications matching query, best first.
public void rank(const Vec<App, Heap>& apps, str query, Vec<usize, Heap>& out) {
    out->clear();
    Vec<u32, Heap> scores = Vec::<u32, Heap>.with(Heap.new());
    for (usize i = 0; i < apps->len(); i++) {
        u32 s = score(apps->at(i), query);
        scores.push(s);
        if (s == 0) continue;
        // insertion: the lists are a few hundred long
        out->push(i);
        usize k = out->len() - 1;
        while (k > 0) {
            usize p = *out->at(k - 1);
            if (!ahead(apps->at(i), s, apps->at(p), *scores.at(p))) break;
            *out->at_mut(k) = p;
            k--;
        }
        *out->at_mut(k) = i;
    }
}

// ---- Usage counts -----------------------------------------------------------

// One line of the usage file: how often the application with ID id was
// started from the launcher.
public struct Use {
    public String<Heap> id;
    public u32 count;
}

constexpr u32 COUNT_MAX = 1000000;
constexpr u32 COUNT_NONE = 0xffffffff;

u32 uses_of(const Vec<Use, Heap>& uses, str id) {
    for (usize i = 0; i < uses->len(); i++) {
        if (uses->at(i)->id.as_str() == id) return uses->at(i)->count;
    }
    return COUNT_NONE;
}


// Parses the usage file: lines "COUNT<TAB>ID". Malformed lines, counts
// above a million and repeated IDs (the first one counts) are skipped.
public void parse_uses(str text, Vec<Use, Heap>& out) {
    usize start = 0;
    for (usize i = 0; i <= text.len; i++) {
        if (i < text.len && text[i] != '\n') continue;
        str line = text.sub(start, i);
        start = i + 1;
        usize tab = line.len;
        for (usize k = 0; k < line.len; k++) {
            if (line[k] == '\t') { tab = k; break; }
        }
        if (tab == 0 || tab + 1 >= line.len) continue;
        u32 n = 0;
        bool ok = true;
        for (usize k = 0; k < tab; k++) {
            u8 c = line[k];
            if (c < '0' || c > '9' || n > COUNT_MAX) { ok = false; break; }
            n = n * 10 + u32(c - u8('0'));
        }
        if (!ok || n > COUNT_MAX) continue;
        str id = line.sub(tab + 1, line.len);
        bool control = false;
        for (usize k = 0; k < id.len; k++) {
            if (id[k] < 0x20 || id[k] == 0x7f) { control = true; break; }
        }
        if (control || uses_of(out, id) != COUNT_NONE) continue;
        out->push(Use{.id = owned(id), .count = n});
    }
}

// The count for id, 0 when it has none.
public u32 count(const Vec<Use, Heap>& uses, str id) {
    u32 n = uses_of(uses, id);
    return n == COUNT_NONE ? 0 : n;
}

// Counts one more start of id (never above a million).
public void bump(Vec<Use, Heap>& uses, str id) {
    for (usize i = 0; i < uses->len(); i++) {
        Use& u = uses->at_mut(i);
        if (u->id.as_str() == id) {
            if (u->count < COUNT_MAX) u->count = u->count + 1;
            return;
        }
    }
    uses->push(Use{.id = owned(id), .count = 1});
}

void push_u32(String<Heap>& s, u32 v) {
    u8[12] d = {};
    usize n = 0;
    if (v == 0) { s->push('0'); return; }
    while (v > 0) { d[n] = u8('0') + u8(v % 10); v = v / 10; n++; }
    while (n > 0) { n--; s->push(d[n]); }
}

// The usage file's text, in the order of uses.
public String<Heap> format_uses(const Vec<Use, Heap>& uses) {
    String<Heap> s = owned("");
    for (usize i = 0; i < uses->len(); i++) {
        push_u32(&mut s, uses->at(i)->count);
        s.push('\t');
        s.push_str(uses->at(i)->id.as_str());
        s.push('\n');
    }
    return s;
}

// Gives each application its count.
public void apply_uses(Vec<App, Heap>& apps, const Vec<Use, Heap>& uses) {
    for (usize i = 0; i < apps->len(); i++) {
        App& a = apps->at_mut(i);
        a->uses = count(uses, a->id.as_str());
    }
}
