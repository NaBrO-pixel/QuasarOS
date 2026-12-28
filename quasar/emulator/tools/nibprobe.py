"""A study tool for APPKIT.md A9a, not part of Quasar: it is not built,
installed or used by any test. It parses NIBArchive nibs under the
reading written down in docs/NIBS.md §3 and reports every structural
check that fails, so that the notes can be checked against the files of
tests/appkit/nibs/SOURCES.md. Quasar's own reader is written in NovaC
(A9b); this script is the documented exception of a study aid.

usage: python3 -I tools/nibprobe.py FILE... [--dump]"""
import struct, sys, collections

def varint(b, i):
    # 7 bits per byte, low group first; the byte with the high bit set ends it.
    v = 0; shift = 0
    while True:
        if i >= len(b): raise ValueError("varint past end")
        c = b[i]; i += 1
        v |= (c & 0x7f) << shift; shift += 7
        if c & 0x80: return v, i
        if shift > 35: raise ValueError("varint too long")

def parse(b):
    if b[:10] != b"NIBArchive": raise ValueError("magic")
    h = struct.unpack("<10I", b[10:50])
    v1, v2, no, oo, nk, ok, nv, ov, nc, oc = h
    errs = []
    if (v1, v2) != (1, 10): errs.append("header numbers %d, %d" % (v1, v2))
    if oo != 50: errs.append("objects not at 50")
    objs = []; i = oo
    for _ in range(no):
        c, i = varint(b, i); s, i = varint(b, i); n, i = varint(b, i); objs.append((c, s, n))
    if i != ok: errs.append("objects end %d != keys %d" % (i, ok))
    keys = []
    for _ in range(nk):
        n, i = varint(b, i); keys.append(b[i:i+n].decode()); i += n
    if i != ov: errs.append("keys end %d != values %d" % (i, ov))
    vals = []; types = collections.Counter()
    for _ in range(nv):
        k, i = varint(b, i); t = b[i]; i += 1; types[t] += 1
        if t == 0: d = struct.unpack("<B", b[i:i+1])[0]; i += 1
        elif t == 1: d = struct.unpack("<H", b[i:i+2])[0]; i += 2
        elif t == 2: d = struct.unpack("<I", b[i:i+4])[0]; i += 4
        elif t == 3: d = struct.unpack("<Q", b[i:i+8])[0]; i += 8
        elif t in (4, 5): d = bool(t == 5)
        elif t == 6: d = struct.unpack("<f", b[i:i+4])[0]; i += 4
        elif t == 7: d = struct.unpack("<d", b[i:i+8])[0]; i += 8
        elif t == 8: n, i = varint(b, i); d = b[i:i+n]; i += n
        elif t == 9: d = None
        elif t == 10: d = ("obj", struct.unpack("<I", b[i:i+4])[0]); i += 4
        else: raise ValueError("value type %d at %d" % (t, i - 1))
        vals.append((k, t, d))
    if i != oc: errs.append("values end %d != classes %d" % (i, oc))
    classes = []
    for _ in range(nc):
        n, i = varint(b, i); extra, i = varint(b, i)
        ints = struct.unpack("<%dI" % extra, b[i:i+4*extra]); i += 4 * extra
        name = b[i:i+n]; i += n
        if not name.endswith(b"\0"): errs.append("class name not NUL-ended")
        if extra: errs.append("class entry with extra numbers")
        classes.append((name.rstrip(b"\0").decode(), ints))
    if i != len(b): errs.append("classes end %d != size %d" % (i, len(b)))
    # Each object's values are a run of the table; the runs need not be in
    # object order (Sparkle 2.9.4), but together use every value once.
    used = [0] * nv
    for c, s, n in objs:
        if s + n > nv: errs.append("object values past the table"); break
        for j in range(s, s + n): used[j] += 1
    if any(u != 1 for u in used): errs.append("values not used exactly once")
    for k, t, d in vals:
        if k >= nk: errs.append("key index"); break
        if t == 10 and d[1] >= no: errs.append("object reference out of range"); break
    for c, s, n in objs:
        if c >= nc: errs.append("class index"); break
    return dict(header=h, objs=objs, keys=keys, vals=vals, classes=classes, types=types, errs=errs)

def show(a, o, depth=0, seen=None, out=None):
    seen = seen if seen is not None else set()
    c, s, n = a["objs"][o]
    print("  " * depth + "#%d %s" % (o, a["classes"][c][0]))
    if o in seen: return
    seen.add(o)
    for k, t, d in a["vals"][s:s+n]:
        key = a["keys"][k]
        if t == 10:
            print("  " * depth + "  %s ->" % key); show(a, d[1], depth + 2, seen)
        else:
            print("  " * depth + "  %s = %r" % (key, d if not isinstance(d, bytes) or len(d) < 60 else d[:60]))

if __name__ == "__main__":
    dump = "--dump" in sys.argv
    for f in [x for x in sys.argv[1:] if x != "--dump"]:
        a = parse(open(f, "rb").read())
        h = a["header"]
        print("%s: v%d.%d objects %d keys %d values %d classes %d types %s %s" % (
            f.split("/")[-1], h[0], h[1], h[2], h[4], h[6], h[8], dict(sorted(a["types"].items())),
            "OK" if not a["errs"] else a["errs"]))
        if dump: show(a, 0)
