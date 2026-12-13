// emulator.runtime.convert: conversions between Linux and Darwin x86_64
// structure layouts (docs/RUNTIME.md §3). Each works on byte slices so the
// unit tests can check every field.
//
// Layouts (public headers; offsets in bytes):
// - Linux struct statx (256): mask u32 0, blksize u32 4, nlink u32 16,
//   uid u32 20, gid u32 24, mode u16 28, ino u64 32, size u64 40,
//   blocks u64 48, atime 64, btime 80, ctime 96, mtime 112 (each
//   {i64 sec, u32 nsec, i32 pad}), rdev major/minor u32 128/132, dev
//   major/minor u32 136/140.
// - Darwin struct stat with 64-bit inodes (`stat$INODE64`, 144): dev i32 0,
//   mode u16 4, nlink u16 6, ino u64 8, uid u32 16, gid u32 20, rdev i32 24,
//   atimespec 32, mtimespec 48, ctimespec 64, birthtimespec 80 (each
//   {i64 sec, i64 nsec}), size i64 96, blocks i64 104, blksize i32 112,
//   flags u32 116, gen u32 120, lspare i32 124, qspare i64[2] 128.
// - Darwin struct dirent with 64-bit inodes (1048): ino u64 0, seekoff u64 8,
//   reclen u16 16, namlen u16 18, type u8 20, name[1024] 21.
// - struct flock: Darwin {start i64 0, len i64 8, pid i32 16, type i16 20,
//   whence i16 22} (24); Linux {type i16 0, whence i16 2, start i64 8,
//   len i64 16, pid i32 24} (32).
// - Darwin struct utsname: five char[256] fields (1280).
@mode(controlled) module emulator.runtime.convert;
import emulator.runtime.darwin;

public constexpr usize STATX_SIZE = 256;
public constexpr usize STAT_SIZE = 144;
public constexpr usize DIRENT_SIZE = 1048;
public constexpr usize DIRENT_NAME_MAX = 1023;
public constexpr usize FLOCK_SIZE = 24;
public constexpr usize L_FLOCK_SIZE = 32;
public constexpr usize UTSNAME_FIELD = 256;
public constexpr usize UTSNAME_SIZE = 1280;
public constexpr u32 STATX_BTIME = 0x800;

// Little-endian integers of n bytes, n at most 8, at off in b.
public u64 get(slice<const u8> b, usize off, usize n) {
    u64 v = 0;
    for (usize i = 0; i < n; i++) v = v | (u64(b[off + i]) << u64(8 * i));
    return v;
}
public void set(slice<u8> b, usize off, usize n, u64 v) {
    for (usize i = 0; i < n; i++) b[off + i] = u8((v >> u64(8 * i)) & 0xff);
}

// Darwin's dev_t: major in the top 8 bits, minor in the low 24.
public u32 makedev(u32 major, u32 minor) { return (major << 24) | (minor & 0xffffff); }

// One statx timestamp (sec i64, nsec u32) at from -> a Darwin timespec at to.
void timespec(slice<const u8> sx, usize from, slice<u8> st, usize to) {
    set(st, to, 8, get(sx, from, 8));
    set(st, to + 8, 8, get(sx, from + 8, 4));
}

// A Darwin stat (INODE64) from a Linux statx. When statx gave no birth
// time (STATX_BTIME not in its mask), the change time stands in, the
// value Darwin reports for file systems without one.
public void stat_from_statx(slice<const u8> sx, slice<u8> st) {
    for (usize i = 0; i < STAT_SIZE; i++) st[i] = 0;
    u32 mask = u32(get(sx, 0, 4));
    set(st, 0, 4, u64(makedev(u32(get(sx, 136, 4)), u32(get(sx, 140, 4)))));
    set(st, 4, 2, get(sx, 28, 2));
    u64 nlink = get(sx, 16, 4);
    set(st, 6, 2, nlink > 0xffff ? 0xffff : nlink);
    set(st, 8, 8, get(sx, 32, 8));
    set(st, 16, 4, get(sx, 20, 4));
    set(st, 20, 4, get(sx, 24, 4));
    set(st, 24, 4, u64(makedev(u32(get(sx, 128, 4)), u32(get(sx, 132, 4)))));
    timespec(sx, 64, st, 32);     // atime
    timespec(sx, 112, st, 48);    // mtime
    timespec(sx, 96, st, 64);     // ctime
    timespec(sx, (mask & STATX_BTIME) != 0 ? 80 : 96, st, 80);
    set(st, 96, 8, get(sx, 40, 8));
    set(st, 104, 8, get(sx, 48, 8));
    set(st, 112, 4, get(sx, 4, 4));
}

// A Darwin dirent; the name is cut at DIRENT_NAME_MAX bytes.
public void dirent(slice<u8> d, u64 ino, u64 seekoff, u8 dtype, str name) {
    usize n = name.len > DIRENT_NAME_MAX ? DIRENT_NAME_MAX : name.len;
    set(d, 0, 8, ino);
    set(d, 8, 8, seekoff);
    // reclen: the header and the name with its NUL, rounded up to 4 bytes,
    // as Darwin reports it.
    usize rec = (21 + n + 1 + 3) & ~usize(3);
    set(d, 16, 2, u64(rec));
    set(d, 18, 2, u64(n));
    d[20] = dtype;
    for (usize i = 0; i < n; i++) d[21 + i] = name[i];
    d[21 + n] = 0;
}

// Darwin flock -> Linux flock; none for an unknown lock type or whence.
public bool flock_to_linux(slice<const u8> d, slice<u8> l) {
    for (usize i = 0; i < L_FLOCK_SIZE; i++) l[i] = 0;
    i16 t = i16(u16(get(d, 20, 2)));
    i16 w = i16(u16(get(d, 22, 2)));
    if (w < 0 || w > 2) return false;
    if (darwin.lock_type_to_linux(t) is some(lt)) {
        set(l, 0, 2, u64(u16(lt)));
    } else {
        return false;
    }
    set(l, 2, 2, u64(u16(w)));
    set(l, 8, 8, get(d, 0, 8));
    set(l, 16, 8, get(d, 8, 8));
    set(l, 24, 4, get(d, 16, 4));
    return true;
}

// Linux flock (an F_GETLK result) -> Darwin.
public void flock_from_linux(slice<const u8> l, slice<u8> d) {
    set(d, 0, 8, get(l, 8, 8));
    set(d, 8, 8, get(l, 16, 8));
    set(d, 16, 4, get(l, 24, 4));
    set(d, 20, 2, u64(u16(darwin.lock_type_from_linux(i16(u16(get(l, 0, 2)))))));
    set(d, 22, 2, get(l, 2, 2));
}

// Field i (0 sysname .. 4 machine) of a Darwin utsname, NUL-terminated.
public void utsname_field(slice<u8> u, usize i, str v) {
    usize at = i * UTSNAME_FIELD;
    usize n = v.len > UTSNAME_FIELD - 1 ? UTSNAME_FIELD - 1 : v.len;
    for (usize k = 0; k < UTSNAME_FIELD; k++) u[at + k] = 0;
    for (usize k = 0; k < n; k++) u[at + k] = v[k];
}
