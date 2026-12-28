// emulator.objc.ftransform: NSValueTransformer (docs/APPKIT.md A11a), from
// Foundation's documentation of the class and of its named transformers.
//
// A value transformer turns a value into another (transformedValue:) and,
// when its class allows it (+allowsReverseTransformation, YES by
// default), back (reverseTransformedValue:, which by default sends
// transformedValue:; a class that does not allow it raises
// NSInvalidArgumentException). The base class's transformedValue:
// answers the value itself and +transformedValueClass answers NSObject.
//
// Transformers are registered by name (+setValueTransformer:forName:, nil
// removes; +valueTransformerNames lists them). +valueTransformerForName:
// answers the registered one; for a name that is not registered it looks
// for a class of that name that is a subclass of NSValueTransformer and,
// as Apple documents, makes one (alloc/init) and registers it under the
// name. The registry is meant for the main thread (bindings use it there).
//
// The named transformers Foundation registers:
//   NSNegateBoolean: the opposite boolean (an NSNumber); reversible.
//   NSIsNil, NSIsNotNil: whether the value is nil; not reversible.
//   NSKeyedUnarchiveFromData: NSData from NSKeyedArchiver to the object
//     (+[NSKeyedUnarchiver unarchiveObjectWithData:]); reversed with
//     +[NSKeyedArchiver archivedDataWithRootObject:].
// A boolean is the value's boolValue when it answers that, else whether
// it is not nil (nil is NO).
//
// Planned: NSUnarchiveFromData (it needs NSUnarchiver, the old non-keyed
// archive format, which Quasar does not have) and
// NSSecureUnarchiveFromData with its allowedTopLevelClasses.
@mode(controlled) module emulator.objc.ftransform;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }

// ---- the names ------------------------------------------------------------------------------

constexpr u32 NNAMES = 4;
static u64[4] NAMES = {};
str<'static> plain_name(u32 i) {
    switch (i) {
        case 0: return "NSNegateBoolean";
        case 1: return "NSIsNil";
        case 2: return "NSIsNotNil";
        default: return "NSKeyedUnarchiveFromData";
    }
}
str<'static> name_symbol(u32 i) {
    switch (i) {
        case 0: return "_NSNegateBooleanTransformerName";
        case 1: return "_NSIsNilTransformerName";
        case 2: return "_NSIsNotNilTransformerName";
        default: return "_NSKeyedUnarchiveFromDataTransformerName";
    }
}
u64 name_at(u32 i) { unsafe { return NAMES[usize(i)]; } }

// ---- classes --------------------------------------------------------------------------------

static u64 BASE = 0;
static u64[4] NAMED = {};
public u64 transformer_class() { unsafe { return BASE; } }
u64 named_class(u32 i) { unsafe { return NAMED[usize(i)]; } }

// name -> transformer (retained), made on first use.
static u64 REGISTRY = 0;
u64 registry() {
    unsafe {
        if (REGISTRY == 0) {
            REGISTRY = dispatch.send0(dispatch.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("alloc")), sel("init"));
            for (u32 i = 0; i < NNAMES; i++) {
                u64 t = dispatch.send0(dispatch.send0(named_class(i), sel("alloc")), sel("init"));
                u64 x = dispatch.send2(REGISTRY, sel("setObject:forKey:"), t, name_at(i));
                fbase.release(t);
            }
        }
        return REGISTRY;
    }
}

bool subclass_of(u64 c, u64 of) {
    u64 k = c;
    for (u32 g = 0; k != 0 && g < 64; g++) {
        if (k == of) return true;
        k = classes.superclass(k);
    }
    return false;
}

// The transformer registered as name, else one made of the class of that
// name (and registered), else 0.
public u64 for_name(u64 name) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) return 0;
    u64 r = registry();
    u64 t = dispatch.send1(r, sel("objectForKey:"), name);
    if (t != 0) return t;
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    if (c == 0 || !subclass_of(c, transformer_class())) return 0;
    t = dispatch.send0(dispatch.send0(c, sel("alloc")), sel("init"));
    if (t == 0) return 0;
    u64 x = dispatch.send2(r, sel("setObject:forKey:"), t, name);
    fbase.release(t);
    return t;
}

// The value's boolean.
public bool truth(u64 v) {
    if (v == 0) return false;
    if ((dispatch.send1(v, sel("respondsToSelector:"), sel("boolValue")) & 0xff) != 0) return (dispatch.send0(v, sel("boolValue")) & 0xff) != 0;
    return true;
}
u64 boolean(bool b) { return b ? number.true_obj() : number.false_obj(); }

// ---- NSValueTransformer ---------------------------------------------------------------------

extern "C" void quasar_NSValueTransformer_setForName(u64 c, u64 cmd, u64 t, u64 name) {
    if (name == 0) return;
    u64 r = registry();
    if (t == 0) {
        u64 x = dispatch.send1(r, sel("removeObjectForKey:"), name);
    } else {
        u64 x = dispatch.send2(r, sel("setObject:forKey:"), t, name);
    }
}
extern "C" u64 quasar_NSValueTransformer_forName(u64 c, u64 cmd, u64 name) { return for_name(name); }
extern "C" u64 quasar_NSValueTransformer_names(u64 c, u64 cmd) { return dispatch.send0(registry(), sel("allKeys")); }
extern "C" u64 quasar_NSValueTransformer_transformedValueClass(u64 c, u64 cmd) { return nsobject.class_object(); }
extern "C" u64 quasar_NSValueTransformer_numberClass(u64 c, u64 cmd) { return fbase.cls(fbase.NSNUMBER); }
extern "C" u8 quasar_NSValueTransformer_yes(u64 c, u64 cmd) { return 1; }
extern "C" u8 quasar_NSValueTransformer_no(u64 c, u64 cmd) { return 0; }
extern "C" u64 quasar_NSValueTransformer_transformedValue(u64 t, u64 cmd, u64 v) { return v; }
extern "C" u64 quasar_NSValueTransformer_reverseTransformedValue(u64 t, u64 cmd, u64 v) {
    if ((dispatch.send0(dispatch.send0(t, sel("class")), sel("allowsReverseTransformation")) & 0xff) == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSValueTransformer reverseTransformedValue:]: this transformer does not allow reverse transformation");
    }
    return dispatch.send1(t, sel("transformedValue:"), v);
}
extern "C" u64 quasar_NSNegateBoolean_transformedValue(u64 t, u64 cmd, u64 v) { return boolean(!truth(v)); }
extern "C" u64 quasar_NSIsNil_transformedValue(u64 t, u64 cmd, u64 v) { return boolean(v == 0); }
extern "C" u64 quasar_NSIsNotNil_transformedValue(u64 t, u64 cmd, u64 v) { return boolean(v != 0); }
u64 class_by_name(str n) {
    buf.Buf b = buf.make();
    buf.text(&mut b, n);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}
extern "C" u64 quasar_NSKeyedUnarchiveFromData_transformedValue(u64 t, u64 cmd, u64 v) {
    if (v == 0) return 0;
    return dispatch.send1(class_by_name("NSKeyedUnarchiver"), sel("unarchiveObjectWithData:"), v);
}
extern "C" u64 quasar_NSKeyedUnarchiveFromData_reverseTransformedValue(u64 t, u64 cmd, u64 v) {
    if (v == 0) return 0;
    return dispatch.send1(class_by_name("NSKeyedArchiver"), sel("archivedDataWithRootObject:"), v);
}

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 2 + NNAMES;
public str<'static> symbol_name(u32 i) {
    if (i == 0) return "_OBJC_CLASS_$_NSValueTransformer";
    if (i == 1) return "_OBJC_METACLASS_$_NSValueTransformer";
    return name_symbol(i - 2);
}
public u64 address(u32 i) {
    if (i == 0) return transformer_class();
    if (i == 1) return transformer_class() == 0 ? 0 : classes.isa(transformer_class());
    unsafe { return u64(addr(&NAMES[usize(i - 2)])); }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (n == symbol_name(i)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}

// (Runs with classes.LOCK held: no runtime API here.)
public void install() {
    unsafe {
        for (u32 i = 0; i < NNAMES; i++) {
            u64 s = string.from_str(plain_name(i));
            base.store32(s + 12, 0xffffffff);
            NAMES[usize(i)] = s;
        }
    }
    u64 root = nsobject.class_object();
    u64 t = fbase.define("NSValueTransformer", root, 0, 8);
    unsafe { BASE = t; }
    fbase.cm(t, "setValueTransformer:forName:", "v32@0:8@16@24", base.fn_addr(quasar_NSValueTransformer_setForName));
    fbase.cm(t, "valueTransformerForName:", "@24@0:8@16", base.fn_addr(quasar_NSValueTransformer_forName));
    fbase.cm(t, "valueTransformerNames", "@16@0:8", base.fn_addr(quasar_NSValueTransformer_names));
    fbase.cm(t, "transformedValueClass", "#16@0:8", base.fn_addr(quasar_NSValueTransformer_transformedValueClass));
    fbase.cm(t, "allowsReverseTransformation", "c16@0:8", base.fn_addr(quasar_NSValueTransformer_yes));
    fbase.im(t, "transformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSValueTransformer_transformedValue));
    fbase.im(t, "reverseTransformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSValueTransformer_reverseTransformedValue));
    u64 neg = fbase.define("_NSNegateBooleanTransformer", t, 0, 8);
    u64 isnil = fbase.define("_NSIsNilTransformer", t, 0, 8);
    u64 notnil = fbase.define("_NSIsNotNilTransformer", t, 0, 8);
    u64 keyed = fbase.define("_NSKeyedUnarchiveFromDataTransformer", t, 0, 8);
    unsafe {
        NAMED[0] = neg;
        NAMED[1] = isnil;
        NAMED[2] = notnil;
        NAMED[3] = keyed;
    }
    fbase.im(neg, "transformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSNegateBoolean_transformedValue));
    fbase.cm(neg, "transformedValueClass", "#16@0:8", base.fn_addr(quasar_NSValueTransformer_numberClass));
    fbase.im(isnil, "transformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSIsNil_transformedValue));
    fbase.cm(isnil, "transformedValueClass", "#16@0:8", base.fn_addr(quasar_NSValueTransformer_numberClass));
    fbase.cm(isnil, "allowsReverseTransformation", "c16@0:8", base.fn_addr(quasar_NSValueTransformer_no));
    fbase.im(notnil, "transformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSIsNotNil_transformedValue));
    fbase.cm(notnil, "transformedValueClass", "#16@0:8", base.fn_addr(quasar_NSValueTransformer_numberClass));
    fbase.cm(notnil, "allowsReverseTransformation", "c16@0:8", base.fn_addr(quasar_NSValueTransformer_no));
    fbase.im(keyed, "transformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSKeyedUnarchiveFromData_transformedValue));
    fbase.im(keyed, "reverseTransformedValue:", "@24@0:8@16", base.fn_addr(quasar_NSKeyedUnarchiveFromData_reverseTransformedValue));
    fbase.cm(keyed, "transformedValueClass", "#16@0:8", base.fn_addr(quasar_NSValueTransformer_transformedValueClass));
}
