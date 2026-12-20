// emulator.libraries.cf.plist: CoreFoundation objects from a property
// list read by emulator.support.plist (docs/FOUNDATION.md FD-7). F3c uses
// it for Info.plist; CFPropertyList's functions on top of it are F4's.
@mode(controlled) module emulator.libraries.cf.plist;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.date;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.support.plist as pl;

u64 bytes_addr(slice<const u8> b) { return b.len == 0 ? 0 : u64(usize(addr(b.as_ptr()))); }

// Node n of d as a new immutable CF object (+1), or 0 when a string is
// not UTF-8.
public u64 object_of(const pl.Doc& d, u64 n) {
    u64 k = pl.kind(d, n);
    if (k == pl.T_STRING) {
        slice<const u8> b = pl.bytes(d, n);
        if (b.len == 0) return string.from_str("");
        return string.from_bytes(bytes_addr(b), b.len, string.ENC_UTF8);
    }
    if (k == pl.T_INTEGER) {
        // Values above i64's range keep their magnitude as a double (CF
        // keeps them as unsigned 128-bit numbers).
        if (pl.unsigned_big(d, n)) return number.make_double(f64(pl.word(d, n, 1)));
        return number.make_int(pl.integer(d, n));
    }
    if (k == pl.T_REAL) return number.make_double(pl.real(d, n));
    if (k == pl.T_TRUE) {
        object.retain(number.true_obj());
        return number.true_obj();
    }
    if (k == pl.T_FALSE) {
        object.retain(number.false_obj());
        return number.false_obj();
    }
    if (k == pl.T_DATE) return date.make(f64(pl.date(d, n)));
    if (k == pl.T_DATA) {
        slice<const u8> b = pl.bytes(d, n);
        return cfdata.quasar_CFDataCreate(0, bytes_addr(b), i64(b.len));
    }
    if (k == pl.T_ARRAY) {
        u64 a = array.make(object.array_callbacks(), false);
        for (u64 i = 0; i < pl.count(d, n); i++) {
            u64 v = object_of(d, pl.element(d, n, i));
            if (v == 0) {
                object.release(a);
                return 0;
            }
            array.append(a, v);
            object.release(v);
        }
        return a;
    }
    // A dictionary; a repeated key keeps its last value, as CF does.
    u64 m = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), false);
    for (u64 i = 0; i < pl.count(d, n); i++) {
        u64 key = object_of(d, pl.key_at(d, n, i));
        u64 v = key == 0 ? 0 : object_of(d, pl.value_at(d, n, i));
        if (v == 0) {
            if (key != 0) object.release(key);
            object.release(m);
            return 0;
        }
        i64 at = dictionary.find(m, key);
        if (at >= 0) {
            dictionary.replace_value(m, at, v);
        } else {
            dictionary.add(m, key, v);
        }
        object.release(key);
        object.release(v);
    }
    return m;
}

// An XML property list's bytes as a CF object (+1), or 0 when they are
// not one (why gets the reader's message, at its byte offset).
public u64 from_xml(slice<const u8> t, str<'static>& why, usize& at) {
    pl.Doc d = pl.read_xml(t);
    if (!d.ok) {
        *why = d.error;
        *at = d.error_at;
        return 0;
    }
    u64 r = object_of(&d, d.root);
    if (r == 0) {
        *why = "a string that is not UTF-8";
        *at = 0;
    }
    return r;
}
