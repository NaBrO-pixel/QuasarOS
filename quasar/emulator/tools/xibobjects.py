"""A study tool for APPKIT.md A9c5, not part of Quasar: it is not built
or installed. It prints a .xib source's objects in the canonical form
that tests/validate/nibobjects prints for the nib Quasar decodes
(docs/NIBS.md section 14), so that Interface Builder's source and
Quasar's decoding can be compared line for line. It wrote the committed
expected/*.objects.txt of tests/appkit/nibs from the committed .xib
files; tests/appkit/nibs/compare.sh runs it on the fetched material
against a checkout of the sources. Like tools/nibprobe.py, it is the
documented exception of a study aid outside NovaC.

usage: python3 -I tools/xibobjects.py FILE.xib"""
import base64
import sys
import xml.etree.ElementTree as ET

# Elements whose class is not "NS" + the element's name.
CLASSES = {
    "customView": "NSView",
    "customObject": "NSObject",
    "menuItem": "NSMenuItem",
}


def num(s):
    v = round(float(s) * 10000) / 10000
    if v == int(v):
        return str(int(v))
    t = ("%.4f" % v).rstrip("0")
    return t


def quote(s):
    out = []
    for ch in (s or ""):
        if ch in "\\\"":
            out.append("\\" + ch)
        elif ch == "\n":
            out.append("\\n")
        elif ord(ch) < 0x20:
            out.append("\\x%02x" % ord(ch))
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def text(e, key):
    """Attribute key of e, or its <string key="key"> child (base64 when so
    marked), or None."""
    if e is None:
        return None
    if e.get(key) is not None:
        return e.get(key)
    for c in e:
        if c.tag == "string" and c.get("key") == key:
            t = c.text or ""
            if c.get("base64-UTF8") == "YES":
                b = "".join(t.split())
                # Interface Builder leaves out the padding.
                return base64.b64decode(b + "=" * (-len(b) % 4)).decode("utf-8")
            return t
    return None


def cls(e):
    if e.get("customClass"):
        return e.get("customClass")
    return CLASSES.get(e.tag, "NS" + e.tag[0].upper() + e.tag[1:])


def rect(e, key="frame"):
    for r in e.findall("rect"):
        if r.get("key") == key:
            return "{%s %s %s %s}" % (num(r.get("x")), num(r.get("y")), num(r.get("width")), num(r.get("height")))
    return "{0 0 0 0}"


def child(e, tag, key=None):
    for c in e:
        if c.tag == tag and (key is None or c.get("key") == key):
            return c
    return None


def cell(e):
    for c in e:
        if c.get("key") == "cell":
            return c
    return None


def subviews(e):
    s = child(e, "subviews")
    return list(s) if s is not None else []


def menu(out, m, d):
    out.append("  " * d + "menu " + quote(text(m, "title")))
    items = child(m, "items")
    for it in (list(items) if items is not None else []):
        if it.get("isSeparatorItem") == "YES":
            out.append("  " * (d + 1) + "separator")
            continue
        line = "  " * (d + 1) + "item " + quote(text(it, "title"))
        if text(it, "keyEquivalent"):
            line += " key " + quote(text(it, "keyEquivalent"))
        out.append(line)
        sub = child(it, "menu")
        if sub is not None:
            menu(out, sub, d + 2)


def views(out, vs, d, document=False):
    """Sibling views, each with its subviews, sorted: the nib compiler does
    not keep the .xib's order of siblings."""
    blocks = []
    for v in vs:
        b = []
        view(b, v, d, document)
        blocks.append("\n".join(b))
    for b in sorted(blocks, key=lambda t: t.encode("utf-8")):
        out.append(b)


def view(out, v, d, document=False):
    # A scroll view's document view: sized by its scroll view and content
    # (a table's rows, a text view's text), in AppKit when it tiles, in
    # Quasar already when it is decoded. A view laid out by Auto Layout:
    # the nib stores its frame as Interface Builder computed it for
    # macOS's control sizes, not the .xib's.
    if document:
        frame = "{document}"
    elif v.get("translatesAutoresizingMaskIntoConstraints") == "NO":
        frame = "{layout}"
    else:
        frame = rect(v)
    line = "  " * d + cls(v) + " " + frame
    if v.get("hidden") == "YES":
        line += " hidden"
    c = cell(v)
    if v.tag in ("textField", "secureTextField", "searchField", "comboBox"):
        line += " " + quote(text(c, "title"))
    elif v.tag == "popUpButton":
        sel = selected_item(c)
        if sel is not None:
            line += " " + quote(text(sel, "title"))
    elif v.tag == "button":
        line += " " + quote(text(c, "title"))
    elif v.tag == "box":
        line += " " + quote(text(v, "title") if text(v, "title") is not None else "Box")
    out.append(line)
    if v.tag == "scrollView":
        clip = child(v, "clipView", "contentView")
        if clip is not None:
            views(out, subviews(clip), d + 1, document=True)
    elif v.tag == "tabView":
        items = child(v, "tabViewItems")
        for it in (list(items) if items is not None else []):
            out.append("  " * (d + 1) + "tab " + quote(text(it, "label")))
            iv = child(it, "view", "view")
            if iv is not None:
                views(out, subviews(iv), d + 2)
    elif v.tag == "stackView":
        # Older .xib files list the views in <views>, newer in <subviews>.
        vs = child(v, "views")
        views(out, list(vs) if vs is not None else subviews(v), d + 1)
    elif v.tag == "box":
        cv = child(v, "view", "contentView")
        if cv is not None:
            views(out, subviews(cv), d + 1)
    elif v.tag in ("tableView", "outlineView"):
        cols = child(v, "tableColumns")
        for col in (list(cols) if cols is not None else []):
            h = child(col, "tableHeaderCell", "headerCell")
            out.append("  " * (d + 1) + "column " + quote(col.get("identifier")) + " " + quote(text(h, "title")))
    elif v.tag != "textView":
        views(out, subviews(v), d + 1)


def selected_item(c):
    """The pop-up cell's selected item: the one its selectedItem names."""
    if c is None:
        return None
    sel = c.get("selectedItem")
    m = child(c, "menu", "menu")
    if sel is None or m is None:
        return None
    items = child(m, "items")
    for it in (list(items) if items is not None else []):
        if it.get("id") == sel:
            return it
    return None


def top(o):
    out = []
    if o.tag in ("window", "panel"):
        # The content size: the nib compiler places the window for the
        # building machine's screen (NSScreenRect), not where the .xib has it.
        r = rect(o, "contentRect").strip("{}").split()
        out.append("window %s %s {%s %s}" % (cls(o), quote(text(o, "title")), r[2], r[3]))
        cv = child(o, "view", "contentView")
        if cv is not None:
            views(out, subviews(cv), 1)
    elif o.tag == "menu":
        menu(out, o, 0)
    elif o.tag == "customObject" and (o.get("id") in ("-1", "-2", "-3") or o.get("customClass") == "NSApplication"):
        # The placeholders (File's Owner, First Responder, the Application).
        return None
    elif o.tag == "customObject" or o.tag.endswith("Controller") or o.tag in ("userDefaultsController",):
        out.append("object " + cls(o))
    elif o.find("rect") is not None:
        view(out, o, 0)
    else:
        out.append("object " + cls(o))
    return "\n".join(out) + "\n"


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    root = ET.parse(sys.argv[1]).getroot()
    objs = root.find("objects")
    blocks = [b for b in (top(o) for o in objs) if b is not None]
    for b in sorted(blocks, key=lambda t: t.encode("utf-8")):
        sys.stdout.write(b)
    return 0


if __name__ == "__main__":
    sys.exit(main())
