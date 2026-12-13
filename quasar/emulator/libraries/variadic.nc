// emulator.libraries.variadic: the variadic CoreFoundation and Foundation
// entry points (docs/FRAMEWORKS.md §4).
//
// NovaC cannot define a C-variadic function (F-962). Each entry point here
// is a few instructions of assembly (module assembly needs a kernel-mode
// module) that builds a System V va_list from its own registers and stack
// and calls the fixed-argument NovaC function that takes a va_list:
//
//     NSLog(fmt, ...)                         -> quasar_NSLogv(fmt, va)
//     CFStringCreateWithFormat(a, o, fmt, ...) -> quasar_CFStringCreateWithFormatAndArguments(a, o, fmt, va)
//     CFStringAppendFormat(s, o, fmt, ...)     -> quasar_CFStringAppendFormatAndArguments(s, o, fmt, va)
//
// Frame (rsp 16-byte aligned): 0..48 the six integer argument registers,
// 48..176 xmm0-xmm7 (saved only when %al says vector registers were used,
// as the ABI allows), 176..200 the va_list {gp_offset = 8 x fixed
// arguments, fp_offset = 48, overflow_arg_area = the caller's stack
// arguments, reg_save_area = rsp}. macOS uses the same va_list on x86_64.
@mode(kernel) module emulator.libraries.variadic;
import emulator.core.text;

asm(".macro QUASAR_VARIADIC name, target, gpoff, vareg\n.text\n.globl \\name\n.type \\name, @function\n\\name:\n  push %rbp\n  mov %rsp, %rbp\n  sub $208, %rsp\n  mov %rdi, 0(%rsp)\n  mov %rsi, 8(%rsp)\n  mov %rdx, 16(%rsp)\n  mov %rcx, 24(%rsp)\n  mov %r8, 32(%rsp)\n  mov %r9, 40(%rsp)\n  test %al, %al\n  je 1f\n  movaps %xmm0, 48(%rsp)\n  movaps %xmm1, 64(%rsp)\n  movaps %xmm2, 80(%rsp)\n  movaps %xmm3, 96(%rsp)\n  movaps %xmm4, 112(%rsp)\n  movaps %xmm5, 128(%rsp)\n  movaps %xmm6, 144(%rsp)\n  movaps %xmm7, 160(%rsp)\n1:\n  movl $\\gpoff, 176(%rsp)\n  movl $48, 180(%rsp)\n  lea 16(%rbp), %rax\n  mov %rax, 184(%rsp)\n  mov %rsp, 192(%rsp)\n  lea 176(%rsp), \\vareg\n  call \\target\n  leave\n  ret\n.size \\name, . - \\name\n.endm\nQUASAR_VARIADIC quasar_NSLog, quasar_NSLogv, 8, %rsi\nQUASAR_VARIADIC quasar_CFStringCreateWithFormat, quasar_CFStringCreateWithFormatAndArguments, 24, %rcx\nQUASAR_VARIADIC quasar_CFStringAppendFormat, quasar_CFStringAppendFormatAndArguments, 24, %rcx\n");

extern "C" {
    static u8 quasar_NSLog;
    static u8 quasar_CFStringCreateWithFormat;
    static u8 quasar_CFStringAppendFormat;
}

public optional<u64> foundation(str name) {
    unsafe {
        if (text.equals(name, "_NSLog")) return some(u64(addr(&quasar_NSLog)));
    }
    return none;
}

public optional<u64> core_foundation(str name) {
    unsafe {
        if (text.equals(name, "_CFStringCreateWithFormat")) return some(u64(addr(&quasar_CFStringCreateWithFormat)));
        if (text.equals(name, "_CFStringAppendFormat")) return some(u64(addr(&quasar_CFStringAppendFormat)));
    }
    return none;
}
