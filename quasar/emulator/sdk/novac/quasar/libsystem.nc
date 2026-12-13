// quasar.libsystem: NovaC bindings for part of Quasar's libSystem subset
// (docs/LOADING.md, docs/RUNTIME.md): output, memory and process exit.
// NovaC's own std is not available in programs built for `quasar run`
// (docs/SDK.md §4), so programs print and allocate through these. A
// failed check (an index out of bounds, an overflow, an unwrap of none)
// runs NovaC's default panic handler, which prints the message and
// location on standard error with dprintf and aborts (status 134).
@mode(controlled) module quasar.libsystem;

public struct FILE;

extern "C" {
    public static FILE* __stdoutp;
    public static FILE* __stderrp;
    public static FILE* __stdinp;

    public i32 printf(const c_char* format, ...);
    public i32 fprintf(FILE* stream, const c_char* format, ...);
    public i32 dprintf(i32 fd, const c_char* format, ...);
    public i32 snprintf(c_char* s, usize n, const c_char* format, ...);
    public i32 puts(const c_char* s);
    public i32 putchar(i32 c);
    public i32 fputs(const c_char* s, FILE* stream);
    public i32 fflush(FILE* stream);
    public c_void* malloc(usize size);
    public c_void* calloc(usize n, usize size);
    public c_void* realloc(c_void* p, usize size);
    public void free(c_void* p);
    public usize strlen(const c_char* s);
    public c_void* memcpy(c_void* dst, const c_void* src, usize n);
    public c_void* memset(c_void* p, i32 c, usize n);
    public c_char* getenv(const c_char* name);
    public void exit(i32 status);
    public void abort();
    public i32* __error();
}
