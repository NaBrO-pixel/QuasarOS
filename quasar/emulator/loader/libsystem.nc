// emulator.loader.libsystem: the libSystem symbols a guest may import
// (docs/LOADING.md, docs/RUNTIME.md, ARCHITECTURE.md §4, strategy B).
//
// A name is resolved, in order, to: Quasar's ___stack_chk_guard; the
// block runtime (objc.blocks); Grand Central Dispatch (objc.gcd,
// libdispatch on macOS, re-exported by libSystem); an assembly shim (loader.shims); a runtime shim (runtime.symbols), for the
// functions whose Darwin interface differs from glibc's (flags, structure
// layouts, errno values, signal numbers, pthread objects); or, from the
// table below, a glibc function whose x86_64 System V interface is the
// same for the documented uses. glibc addresses are found with dlsym in
// Quasar's own process, so guest code calls glibc directly. Anything else
// stays unresolved and the load fails with its name: Quasar never binds a
// symbol to a function with a different interface.
//
// Known differences that remain: the directly bound functions leave
// Linux errno values (they differ from Darwin's at 11 and above 34);
// `FILE` is glibc's, so guest code that reads a FILE's fields (Darwin
// macros such as getc's) would misbehave.
@mode(controlled) module emulator.loader.libsystem;
import core.ffi;
import emulator.core.text;
import emulator.loader.dlfcn;
import emulator.loader.dyld;
import emulator.loader.refused;
import emulator.loader.shims;
import emulator.libraries.cf.base;
import emulator.objc.blocks;
import emulator.objc.dispatch;
import emulator.objc.gcd;
import emulator.objc.unwind;
import emulator.runtime.symbols;

extern "C" {
    c_void* dlsym(c_void* handle, const c_char* name);
    u64 getauxval(u64 type);
}

public str<'static> install_name() { return "/usr/lib/libSystem.B.dylib"; }

constexpr u32 N = 107;

// Darwin name (with its leading underscore) -> glibc name. An if-chain
// because NovaC statics cannot hold str values yet and switch takes no str.
optional<str<'static>> host_name(str n) {
    // stdio (FILE* values are glibc's and only passed back to glibc)
    if (text.equals(n, "_printf")) return some("printf");
    if (text.equals(n, "_fprintf")) return some("fprintf");
    if (text.equals(n, "_sprintf")) return some("sprintf");
    if (text.equals(n, "_snprintf")) return some("snprintf");
    if (text.equals(n, "_vprintf")) return some("vprintf");
    if (text.equals(n, "_vfprintf")) return some("vfprintf");
    if (text.equals(n, "_vsnprintf")) return some("vsnprintf");
    if (text.equals(n, "_dprintf")) return some("dprintf");
    if (text.equals(n, "_puts")) return some("puts");
    if (text.equals(n, "_putchar")) return some("putchar");
    if (text.equals(n, "_getchar")) return some("getchar");
    if (text.equals(n, "___stdoutp")) return some("stdout");
    if (text.equals(n, "___stderrp")) return some("stderr");
    if (text.equals(n, "___stdinp")) return some("stdin");
    // fileno: FILE* values are glibc's (above), so glibc's fileno reads them
    if (text.equals(n, "_fileno")) return some("fileno");
    // the fortified snprintf clang emits for _FORTIFY_SOURCE: (s, maxlen,
    // flag, slen, format, ...) in both C libraries; it stops the program
    // when maxlen exceeds slen, the object size the compiler knew
    if (text.equals(n, "___snprintf_chk")) return some("__snprintf_chk");
    // strings and memory
    if (text.equals(n, "_strlen")) return some("strlen");
    if (text.equals(n, "_strnlen")) return some("strnlen");
    if (text.equals(n, "_strcmp")) return some("strcmp");
    if (text.equals(n, "_strncmp")) return some("strncmp");
    if (text.equals(n, "_strcpy")) return some("strcpy");
    if (text.equals(n, "_strncpy")) return some("strncpy");
    if (text.equals(n, "_strcat")) return some("strcat");
    if (text.equals(n, "_strchr")) return some("strchr");
    if (text.equals(n, "_strrchr")) return some("strrchr");
    if (text.equals(n, "_strstr")) return some("strstr");
    if (text.equals(n, "_strdup")) return some("strdup");
    if (text.equals(n, "_memcpy")) return some("memcpy");
    if (text.equals(n, "_memmove")) return some("memmove");
    if (text.equals(n, "_memset")) return some("memset");
    if (text.equals(n, "_memcmp")) return some("memcmp");
    if (text.equals(n, "_memchr")) return some("memchr");
    if (text.equals(n, "_bzero")) return some("bzero");
    // clang lowers memset(p, 0, n) to __bzero for Darwin targets.
    if (text.equals(n, "___bzero")) return some("bzero");
    // conversions
    if (text.equals(n, "_atoi")) return some("atoi");
    if (text.equals(n, "_atol")) return some("atol");
    if (text.equals(n, "_strtol")) return some("strtol");
    if (text.equals(n, "_strtoul")) return some("strtoul");
    if (text.equals(n, "_strtoll")) return some("strtoll");
    if (text.equals(n, "_strtoull")) return some("strtoull");
    if (text.equals(n, "_abs")) return some("abs");
    if (text.equals(n, "_labs")) return some("labs");
    // memory allocation (both return 16-byte aligned blocks on x86_64)
    if (text.equals(n, "_malloc")) return some("malloc");
    if (text.equals(n, "_calloc")) return some("calloc");
    if (text.equals(n, "_realloc")) return some("realloc");
    if (text.equals(n, "_free")) return some("free");
    // process
    if (text.equals(n, "_exit")) return some("exit");
    if (text.equals(n, "__exit")) return some("_exit");
    if (text.equals(n, "_abort")) return some("abort");
    if (text.equals(n, "_getenv")) return some("getenv");
    if (text.equals(n, "_qsort")) return some("qsort");
    if (text.equals(n, "_getpid")) return some("getpid");
    if (text.equals(n, "_getppid")) return some("getppid");
    // time (struct timespec, timeval and tm are laid out alike)
    if (text.equals(n, "_time")) return some("time");
    if (text.equals(n, "_gettimeofday")) return some("gettimeofday");
    if (text.equals(n, "_localtime")) return some("localtime");
    if (text.equals(n, "_localtime_r")) return some("localtime_r");
    if (text.equals(n, "_gmtime")) return some("gmtime");
    if (text.equals(n, "_gmtime_r")) return some("gmtime_r");
    if (text.equals(n, "_mktime")) return some("mktime");
    if (text.equals(n, "_strftime")) return some("strftime");
    if (text.equals(n, "_sleep")) return some("sleep");
    if (text.equals(n, "_usleep")) return some("usleep");
    if (text.equals(n, "_nanosleep")) return some("nanosleep");
    // processes and identity
    if (text.equals(n, "_fork")) return some("fork");
    if (text.equals(n, "_getuid")) return some("getuid");
    if (text.equals(n, "_geteuid")) return some("geteuid");
    if (text.equals(n, "_getgid")) return some("getgid");
    if (text.equals(n, "_getegid")) return some("getegid");
    if (text.equals(n, "_setenv")) return some("setenv");
    if (text.equals(n, "_unsetenv")) return some("unsetenv");
    if (text.equals(n, "_alarm")) return some("alarm");
    if (text.equals(n, "_pause")) return some("pause");
    if (text.equals(n, "_sched_yield")) return some("sched_yield");
    // pthreads whose arguments and results are the same (pthread_t and keys
    // are integers; a Darwin pthread_attr_t has room for glibc's)
    if (text.equals(n, "_pthread_self")) return some("pthread_self");
    if (text.equals(n, "_pthread_equal")) return some("pthread_equal");
    if (text.equals(n, "_pthread_attr_init")) return some("pthread_attr_init");
    if (text.equals(n, "_pthread_attr_destroy")) return some("pthread_attr_destroy");
    if (text.equals(n, "_pthread_attr_setstacksize")) return some("pthread_attr_setstacksize");
    if (text.equals(n, "_pthread_attr_getstacksize")) return some("pthread_attr_getstacksize");
    if (text.equals(n, "_pthread_getspecific")) return some("pthread_getspecific");
    if (text.equals(n, "_pthread_setspecific")) return some("pthread_setspecific");
    // more strings and numbers
    if (text.equals(n, "_strncat")) return some("strncat");
    if (text.equals(n, "_strtod")) return some("strtod");
    if (text.equals(n, "_atof")) return some("atof");
    if (text.equals(n, "_rand")) return some("rand");
    if (text.equals(n, "_srand")) return some("srand");
    if (text.equals(n, "_sscanf")) return some("sscanf");
    if (text.equals(n, "_asprintf")) return some("asprintf");
    if (text.equals(n, "_vasprintf")) return some("vasprintf");
    // temporary files (the template's trailing Xs are replaced alike)
    if (text.equals(n, "_mkstemp")) return some("mkstemp");
    if (text.equals(n, "_mkdtemp")) return some("mkdtemp");
    // getopt_long and its globals. Apple's getopt_long(3) lists how it
    // differs from glibc's: optopt for long options with a flag, `-W` in
    // the option string, and when the argument vector is permuted (the
    // order after -1 and optind are the same). Those cases are known
    // differences (docs/LOADING.md). getopt itself is not bound: Darwin's
    // does not permute, glibc's does.
    if (text.equals(n, "_getopt_long")) return some("getopt_long");
    if (text.equals(n, "_optarg")) return some("optarg");
    if (text.equals(n, "_optind")) return some("optind");
    if (text.equals(n, "_opterr")) return some("opterr");
    if (text.equals(n, "_optopt")) return some("optopt");
    // errno: Darwin's __error() and glibc's __errno_location() both return int*
    if (text.equals(n, "___error")) return some("__errno_location");
    // stack protector: the guard is Quasar's (below); the failure handler aborts
    if (text.equals(n, "___stack_chk_fail")) return some("__stack_chk_fail");
    // lazy-binding helper: Quasar binds everything at load, so this is never
    // called; if it were, abort is the safe outcome
    if (text.equals(n, "dyld_stub_binder")) return some("abort");
    // math (no errno-dependent behaviour used by the fixtures)
    if (text.equals(n, "_sqrt")) return some("sqrt");
    if (text.equals(n, "_floor")) return some("floor");
    if (text.equals(n, "_ceil")) return some("ceil");
    if (text.equals(n, "_fabs")) return some("fabs");
    if (text.equals(n, "_pow")) return some("pow");
    if (text.equals(n, "_sin")) return some("sin");
    if (text.equals(n, "_cos")) return some("cos");
    return none;
}

// ___stack_chk_guard: Darwin keeps the stack protector's canary in this
// global (glibc keeps it in TLS). Set from the kernel's AT_RANDOM bytes.
static u64 STACK_GUARD = 0;

public bool is_libsystem(str name) { return text.equals(name, install_name()); }

// The table, the runtime shims, ___stack_chk_guard, _atexit,
// __Unwind_Resume, the block runtime, dispatch, dyld's image notification
// and the symbols refused by name.
public u32 count() { return N + symbols.COUNT + 3 + blocks.COUNT + gcd.COUNT + dyld.COUNT + dlfcn.COUNT + refused.COUNT; }

// The address of the Darwin symbol name in Quasar's libSystem subset.
public optional<u64> resolve(str name) {
    if (text.equals(name, "___stack_chk_guard")) {
        unsafe {
            if (STACK_GUARD == 0) {
                u64 rnd = getauxval(25);   // AT_RANDOM: 16 random bytes
                STACK_GUARD = rnd != 0 ? *ptr_from_addr::<u64>(usize(rnd)) : 0x2f8a5c3e91d47b60;
                STACK_GUARD = STACK_GUARD & ~u64(0xff);   // a NUL byte stops string overflows
            }
            return some(u64(addr(&mut STACK_GUARD)));
        }
    }
    // Reached only while an exception unwinds, which Quasar cannot do yet
    // (docs/OBJC_RUNTIME.md OD-7): it stops the program with a message.
    if (text.equals(name, "__Unwind_Resume")) return some(unwind.resume_entry());
    if (blocks.resolve(name) is some(a)) return some(a);
    if (gcd.lookup(name) is some(a)) return some(a);
    if (shims.address(name) is some(a)) return some(a);
    if (symbols.lookup(name) is some(a)) return some(a);
    if (dyld.lookup(name) is some(a)) return some(a);
    if (dlfcn.lookup(name) is some(a)) return some(a);
    if (refused.lookup(name) is some(a)) return some(a);
    if (host_name(name) is some(host)) {
        u8[64] buf = {};
        if (ffi.to_cstr(host, &mut buf) is some(c)) {
            unsafe {
                c_void* p = dlsym(null, c);
                if (p == null) return none;
                return some(u64(addr(p)));
            }
        }
    }
    return none;
}

// Who provides the Darwin symbol name in the libSystem subset: "Quasar"
// (its own definitions), "Quasar runtime" (a shim that translates to glibc),
// "glibc" (bound directly), or none.
public optional<str<'static>> provider(str name) {
    if (text.equals(name, "___stack_chk_guard") || shims.address(name).is_some()) return some("Quasar");
    if (text.equals(name, "__Unwind_Resume")) return some("Quasar: Objective-C exceptions (docs/OBJC_RUNTIME.md, O6)");
    if (text.equals(name, "dyld_stub_binder")) return some("Quasar: never called, binding is done at load");
    if (blocks.resolve(name).is_some()) return some("Quasar: block runtime");
    if (gcd.lookup(name).is_some()) return some("Quasar: dispatch (objc/gcd.nc)");
    if (symbols.lookup(name).is_some()) return some("Quasar runtime");
    if (dyld.lookup(name).is_some()) return some("Quasar: dyld's image notification");
    if (dlfcn.lookup(name).is_some()) return some("Quasar: dlsym over the symbols Quasar serves (docs/LOADING.md)");
    if (refused.lookup(name).is_some()) return some("Quasar: refused when used (docs/REAL_APPLICATIONS.md RD-7)");
    if (host_name(name).is_some() && resolve(name).is_some()) return some("glibc");
    return none;
}
