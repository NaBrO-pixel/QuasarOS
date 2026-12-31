// emulator.libraries.security: Authorization Services as real binaries
// import them (docs/FRAMEWORKS.md, docs/REAL_APPLICATIONS.md RD-9, R4b).
//
// Quasar has no Security Server, so it can create authorization
// references but never grant a right. Apple's reference documents
// (developer.apple.com, Authorization Services):
// - AuthorizationCreate(rights, environment, flags, authorization): makes
//   a reference; with rights it also authorizes them. Quasar makes the
//   reference, and fails when rights are asked for (a set with items).
//   With a NULL authorization nothing is returned, only the result.
// - AuthorizationCopyRights(authorization, rights, environment, flags,
//   authorizedRights): authorizes rights for a reference. Quasar grants
//   none: a set with items fails with a warning naming the first right
//   (Platypus's STPrivilegedTask asks for system.privilege.admin before
//   running a script as root); an empty set succeeds, and
//   *authorizedRights (when asked for) is NULL.
// - AuthorizationFree(authorization, flags): frees a reference.
// The result codes are OSStatus values; Apple names them
// (errAuthorizationSuccess, errAuthorizationDenied,
// errAuthorizationInvalidRef, ...) without giving their values. Success
// is 0 (noErr); every failure is -1, Quasar's choice (RD-9, as RD-8 for
// CoreServices). Flags and environments are accepted and not used: Apple
// documents the flags' meanings, not their values, and nothing here
// interacts with the user.
//
// Layouts (Apple's AuthorizationItem and AuthorizationItemSet): an item is
// {const char *name; size_t valueLength; void *value; UInt32 flags} (32
// bytes on x86_64); a set is {UInt32 count; AuthorizationItem *items}.
@mode(controlled) module emulator.libraries.security;
import std.io;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.runtime.libc;

extern "C" {
    c_void* calloc(usize n, usize size);
    void free(c_void* p);
    usize strnlen(const u8* s, usize max);
}

public str<'static> install_name() { return "/System/Library/Frameworks/Security.framework/Versions/A/Security"; }

public constexpr i32 SUCCESS = 0;
public constexpr i32 FAILURE = -1;

// A reference is 16 bytes of Quasar's memory starting with this tag, so a
// pointer that is not one (or one already freed) is recognised.
constexpr u64 TAG = 0x5141535241555448;   // "QASRAUTH"
constexpr u64 FREED = 0x5141535246524545; // "QASRFREE"

u64 status(i32 v) { return v >= 0 ? u64(v) : u64(i64(v) + 0x100000000); }

bool valid(u64 r) { return r != 0 && base.load64(r) == TAG; }

// The number of items of the rights set at r (0 for NULL).
u32 count_of(u64 r) { return r == 0 ? 0 : base.load32(r); }

// The first item's name, for the warning.
str<'static> first_name(u64 set) {
    u64 items = base.load64(set + 8);
    if (items == 0) return "(no item array)";
    u64 n = base.load64(items);
    if (n == 0) return "(unnamed right)";
    unsafe {
        const u8* p = ptr_from_addr::<u8>(usize(n));
        return slice_from_raw(p, strnlen(p, 256));
    }
}

void cannot_grant(str fname, u64 set) {
    io.eprintln("quasar: warning: {}: Quasar cannot grant the right {} (it has no Security Server; docs/REAL_APPLICATIONS.md RD-9)", fname, first_name(set));
}

public extern "C" u64 quasar_AuthorizationCreate(u64 rights, u64 env, u64 flags, u64 out) {
    if (out != 0) base.store64(out, 0);
    if (count_of(rights) > 0) {
        cannot_grant("AuthorizationCreate", rights);
        return status(FAILURE);
    }
    if (out == 0) return status(SUCCESS);
    u64 r = 0;
    unsafe { r = u64(addr(calloc(1, 16))); }
    if (r == 0) return status(FAILURE);
    base.store64(r, TAG);
    base.store64(out, r);
    return status(SUCCESS);
}

public extern "C" u64 quasar_AuthorizationCopyRights(u64 auth, u64 rights, u64 env, u64 flags, u64 authorized) {
    if (authorized != 0) base.store64(authorized, 0);
    if (!valid(auth)) {
        io.eprintln("quasar: warning: AuthorizationCopyRights: not an authorization reference");
        return status(FAILURE);
    }
    if (rights == 0) return status(FAILURE);
    if (count_of(rights) > 0) {
        cannot_grant("AuthorizationCopyRights", rights);
        return status(FAILURE);
    }
    return status(SUCCESS);
}

public extern "C" u64 quasar_AuthorizationFree(u64 auth, u64 flags) {
    if (!valid(auth)) {
        io.eprintln("quasar: warning: AuthorizationFree: not an authorization reference");
        return status(FAILURE);
    }
    base.store64(auth, FREED);
    // The 16 bytes are kept (never reused), so a second free is recognised.
    return status(SUCCESS);
}

public constexpr u32 COUNT = 3;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_AuthorizationCreate";
        case 1: return "_AuthorizationCopyRights";
        case 2: return "_AuthorizationFree";
        default: return "";
    }
}
public optional<u64> lookup(str n) {
    if (text.equals(n, "_AuthorizationCreate")) return some(libc.fn_addr(quasar_AuthorizationCreate));
    if (text.equals(n, "_AuthorizationCopyRights")) return some(libc.fn_addr(quasar_AuthorizationCopyRights));
    if (text.equals(n, "_AuthorizationFree")) return some(libc.fn_addr(quasar_AuthorizationFree));
    return none;
}
