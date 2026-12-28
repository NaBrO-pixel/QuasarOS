// emulator.tests.support.nibframe: the frame of a nib written for tests
// (NIBArchive, tests/support/nibwrite.nc): the root and its
// NSIBObjectData with File's Owner, the objects and their parents, the
// connections and the visible windows as objects #0-#6 (docs/NIBS.md §4).
@mode(controlled) module emulator.tests.support.nibframe;
import emulator.tests.support.nibwrite as nw;
import emulator.tests.support.nibwrite.{W, w_new, key, class, v_int, v_bool, v_data, v_ref};

// The nib's frame: #0 NSObject { IB.objectdata #1, IB.systemFontUpdateVersion },
// #1 NSIBObjectData { NSRoot #2, NSObjectsKeys #3, NSObjectsValues #4,
// NSConnections #5, NSVisibleWindows #6, NSOidsKeys #3, NSOidsValues #4 },
// #2 the owner (NSCustomObject QOwner), #3 [#7], #4 [#2], #5 the
// connections, #6 an empty set, #7 the object under test; the rest
// follows. damage: 0 none; 1 NSIBObjectData without NSRoot; 2 a root
// without IB.objectdata; 3 an extra NSIBObjectData key.
public struct Frame {
    public W w;
    public u32 c_obj;
    public u32 c_data;
    public u32 c_custom;
    public u32 c_arr;
    public u32 c_marr;
    public u32 c_mset;
    public u32 k_objdata;
    public u32 k_font;
    public u32 k_root;
    public u32 k_keys;
    public u32 k_vals;
    public u32 k_conns;
    public u32 k_vis;
    public u32 k_oidk;
    public u32 k_oidv;
    public u32 k_name;
    public u32 k_elem;
    public u32 k_inl;
}
public Frame frame_new() {
    W w = w_new();
    Frame f = Frame{w, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    f.c_obj = class(&mut f.w, "NSObject");
    f.c_data = class(&mut f.w, "NSIBObjectData");
    f.c_custom = class(&mut f.w, "NSCustomObject");
    f.c_arr = class(&mut f.w, "NSArray");
    f.c_marr = class(&mut f.w, "NSMutableArray");
    f.c_mset = class(&mut f.w, "NSMutableSet");
    f.k_objdata = key(&mut f.w, "IB.objectdata");
    f.k_font = key(&mut f.w, "IB.systemFontUpdateVersion");
    f.k_root = key(&mut f.w, "NSRoot");
    f.k_keys = key(&mut f.w, "NSObjectsKeys");
    f.k_vals = key(&mut f.w, "NSObjectsValues");
    f.k_conns = key(&mut f.w, "NSConnections");
    f.k_vis = key(&mut f.w, "NSVisibleWindows");
    f.k_oidk = key(&mut f.w, "NSOidsKeys");
    f.k_oidv = key(&mut f.w, "NSOidsValues");
    f.k_name = key(&mut f.w, "NSClassName");
    f.k_elem = key(&mut f.w, "UINibEncoderEmptyKey");
    f.k_inl = key(&mut f.w, "NSInlinedValue");
    return f;
}
public u32 string_class(Frame& f) { return class(&mut f->w, "NSString"); }
// An NSString object (#next) with text s, in the next object slot.
public void nsstring(Frame& f, u32 cs, u32 kb, str s) {
    nw.object(&mut f->w, cs, 1);
    v_data(&mut f->w, kb, s);
}
// The frame's objects #0–#6; conns: the elements of #5 (object numbers).
public void head(Frame& f, u32 damage) {
    nw.object(&mut f->w, f->c_obj, damage == 2 ? 1 : 2);
    if (damage != 2) v_ref(&mut f->w, f->k_objdata, 1);
    v_int(&mut f->w, f->k_font, 1);
    nw.object(&mut f->w, f->c_data, damage == 1 ? 6 : (damage == 3 ? 8 : 7));
    if (damage != 1) v_ref(&mut f->w, f->k_root, 2);
    v_ref(&mut f->w, f->k_keys, 3);
    v_ref(&mut f->w, f->k_vals, 4);
    v_ref(&mut f->w, f->k_conns, 5);
    v_ref(&mut f->w, f->k_vis, 6);
    v_ref(&mut f->w, f->k_oidk, 3);
    v_ref(&mut f->w, f->k_oidv, 4);
    if (damage == 3) {
        u32 stray = key(&mut f->w, "NSStrayKey");
        v_int(&mut f->w, stray, 1);
    }
}
