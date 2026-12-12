// emulator.core.text: small byte-string helpers over `str` (NovaC slices
// have only `len`, indexing, `sub` and `as_ptr`). All of them are total:
// they never index outside the slice.
@mode(controlled) module emulator.core.text;

public bool is_space(u8 c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

// s without leading and trailing spaces, tabs and line ends.
public str trim(str s) {
    usize a = 0;
    usize b = s.len;
    while (a < b && is_space(s[a])) a++;
    while (b > a && is_space(s[b - 1])) b--;
    return s.sub(a, b);
}

public bool equals(str a, str b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

public bool starts_with(str s, str prefix) {
    return prefix.len <= s.len && equals(s.sub(0, prefix.len), prefix);
}

// The index of the first byte b in s.
public optional<usize> find(str s, u8 b) {
    for (usize i = 0; i < s.len; i++) {
        if (s[i] == b) return some(i);
    }
    return none;
}

// A fixed-capacity string, copyable, for values that must live in
// optionals, results and plain structs (a String<Heap> has a destructor).
public constexpr usize FIXED_MAX = 4096;
public struct Fixed {
    u8[4096] bytes;
    usize len;
}
impl Fixed {
    public Self empty() { return Self{.len = 0}; }
    public str as_str(const Self& self) {
        str all = &self->bytes;
        return all.sub(0, self->len);
    }
    public bool is_empty(const Self& self) { return self->len == 0; }
    public void clear(Self& self) { self->len = 0; }
    // Appends s; false (and nothing appended) when it does not fit.
    public bool push(Self& self, str s) {
        if (s.len > FIXED_MAX - self->len) return false;
        for (usize i = 0; i < s.len; i++) { self->bytes[self->len + i] = s[i]; }
        self->len = self->len + s.len;
        return true;
    }
    public bool set(Self& self, str s) {
        self->len = 0;
        return self->push(s);
    }
}
