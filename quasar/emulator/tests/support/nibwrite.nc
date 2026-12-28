// emulator.tests.support.nibwrite: NIBArchive files written byte by byte
// for the unit tests (docs/NIBS.md §3): keys, classes, objects whose
// values are the next ones written, and every value type.
@mode(controlled) module emulator.tests.support.nibwrite;
import std.heap.{Heap};
import alloc.vec.{Vec};

public slice<const u8> bytes_of(str s) { unsafe { return slice_from_raw(s.as_ptr(), s.len); } }

public struct W {
    public Vec<u8, Heap> objs;
    public Vec<u8, Heap> keys;
    public Vec<u8, Heap> vals;
    public Vec<u8, Heap> classes;
    public u32 no;
    public u32 nk;
    public u32 nv;
    public u32 nc;
    public u32 next_value;   // the next value's index, for object runs
}
public W w_new() {
    return W{Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()),
             Vec::<u8, Heap>.with(Heap.new()), 0, 0, 0, 0, 0};
}
public void varint(Vec<u8, Heap>& out, u64 v) {
    u64 x = v;
    while (x >= 0x80) {
        out->push(u8(x & 0x7f));
        x = x >> 7;
    }
    out->push(u8(x | 0x80));
}
public void le(Vec<u8, Heap>& out, u64 v, usize n) {
    for (usize k = 0; k < n; k++) out->push(u8((v >> u64(8 * k)) & 0xff));
}
public u32 key(W& w, str k) {
    varint(&mut w->keys, u64(k.len));
    for (usize i = 0; i < k.len; i++) w->keys.push(k[i]);
    w->nk++;
    return w->nk - 1;
}
public u32 class(W& w, str c) {
    varint(&mut w->classes, u64(c.len + 1));
    varint(&mut w->classes, 0);
    for (usize i = 0; i < c.len; i++) w->classes.push(c[i]);
    w->classes.push(0);
    w->nc++;
    return w->nc - 1;
}
// An object of class c whose n values are the next ones written.
public void object(W& w, u32 c, u32 n) {
    varint(&mut w->objs, u64(c));
    varint(&mut w->objs, u64(w->next_value));
    varint(&mut w->objs, u64(n));
    w->next_value = w->next_value + n;
    w->no++;
}
public void val_head(W& w, u32 k, u8 ty) {
    varint(&mut w->vals, u64(k));
    w->vals.push(ty);
    w->nv++;
}
public void v_int(W& w, u32 k, i64 v) {
    // The smallest signed width.
    u8 ty = 3;
    usize n = 8;
    if (v >= -128 && v <= 127) { ty = 0; n = 1; } else if (v >= -32768 && v <= 32767) { ty = 1; n = 2; }
    else if (v >= -2147483648 && v <= 2147483647) { ty = 2; n = 4; }
    val_head(w, k, ty);
    u64 bits = v >= 0 ? u64(v) : ~u64(-(v + 1));
    le(&mut w->vals, bits, n);
}
public void v_bool(W& w, u32 k, bool v) { val_head(w, k, v ? 5 : 4); }
public void v_double(W& w, u32 k, f64 v) {
    val_head(w, k, 7);
    le(&mut w->vals, bitcast::<u64>(v), 8);
}
public void v_float(W& w, u32 k, f32 v) {
    val_head(w, k, 6);
    le(&mut w->vals, u64(bitcast::<u32>(v)), 4);
}
public void v_data(W& w, u32 k, str d) {
    val_head(w, k, 8);
    varint(&mut w->vals, u64(d.len));
    for (usize i = 0; i < d.len; i++) w->vals.push(d[i]);
}
public void v_nil(W& w, u32 k) { val_head(w, k, 9); }
public void v_ref(W& w, u32 k, u32 o) {
    val_head(w, k, 10);
    le(&mut w->vals, u64(o), 4);
}
public Vec<u8, Heap> finish(const W& w) {
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    slice<const u8> m = bytes_of("NIBArchive");
    for (usize i = 0; i < 10; i++) out.push(m[i]);
    le(&mut out, 1, 4);
    le(&mut out, 10, 4);
    u64 oo = 50;
    u64 ok = oo + u64(w->objs.len());
    u64 ov = ok + u64(w->keys.len());
    u64 oc = ov + u64(w->vals.len());
    le(&mut out, u64(w->no), 4);
    le(&mut out, oo, 4);
    le(&mut out, u64(w->nk), 4);
    le(&mut out, ok, 4);
    le(&mut out, u64(w->nv), 4);
    le(&mut out, ov, 4);
    le(&mut out, u64(w->nc), 4);
    le(&mut out, oc, 4);
    for (usize i = 0; i < w->objs.len(); i++) out.push(*w->objs.at(i));
    for (usize i = 0; i < w->keys.len(); i++) out.push(*w->keys.at(i));
    for (usize i = 0; i < w->vals.len(); i++) out.push(*w->vals.at(i));
    for (usize i = 0; i < w->classes.len(); i++) out.push(*w->classes.at(i));
    return out;
}

