// emulator.objc.fvarargs: Foundation's variadic methods
// (docs/OBJC_RUNTIME.md §7, milestone O5).
//
// A variadic method's implementation receives its arguments as a C
// variadic function does (self and _cmd first). As in
// libraries/variadic.nc, each entry point here is a few instructions of
// module assembly that saves the argument registers, builds a System V
// va_list for the arguments after the fixed ones and calls the NovaC
// function that takes it:
//
//     +[NSString stringWithFormat:]            -> quasar_NSString_stringWithFormatv
//     -[NSString initWithFormat:]              -> quasar_NSString_initWithFormatv
//     -[NSString stringByAppendingFormat:]     -> quasar_NSString_stringByAppendingFormatv
//     -[NSMutableString appendFormat:]         -> quasar_NSMutableString_appendFormatv
//     +[NSArray arrayWithObjects:]             -> quasar_NSArray_arrayWithObjectsv
//     -[NSArray initWithObjects:]              -> quasar_NSArray_initWithObjectsv
//     +[NSDictionary dictionaryWithObjectsAndKeys:] -> quasar_NSDictionary_dictionaryWithObjectsAndKeysv
//     +[NSException raise:format:]             -> quasar_NSException_raiseFormatv
//     +[NSPredicate predicateWithFormat:]      -> quasar_NSPredicate_predicateWithFormatv
@mode(kernel) module emulator.objc.fvarargs;

asm(".macro QUASAR_OBJC_VARIADIC name, target, gpoff, vareg\n.text\n.globl \\name\n.type \\name, @function\n\\name:\n  .cfi_startproc\n  push %rbp\n  .cfi_def_cfa_offset 16\n  .cfi_offset %rbp, -16\n  mov %rsp, %rbp\n  .cfi_def_cfa_register %rbp\n  sub $208, %rsp\n  mov %rdi, 0(%rsp)\n  mov %rsi, 8(%rsp)\n  mov %rdx, 16(%rsp)\n  mov %rcx, 24(%rsp)\n  mov %r8, 32(%rsp)\n  mov %r9, 40(%rsp)\n  test %al, %al\n  je 1f\n  movaps %xmm0, 48(%rsp)\n  movaps %xmm1, 64(%rsp)\n  movaps %xmm2, 80(%rsp)\n  movaps %xmm3, 96(%rsp)\n  movaps %xmm4, 112(%rsp)\n  movaps %xmm5, 128(%rsp)\n  movaps %xmm6, 144(%rsp)\n  movaps %xmm7, 160(%rsp)\n1:\n  movl $\\gpoff, 176(%rsp)\n  movl $48, 180(%rsp)\n  lea 16(%rbp), %rax\n  mov %rax, 184(%rsp)\n  mov %rsp, 192(%rsp)\n  lea 176(%rsp), \\vareg\n  call \\target\n  leave\n  .cfi_def_cfa %rsp, 8\n  ret\n  .cfi_endproc\n.size \\name, . - \\name\n.endm\nQUASAR_OBJC_VARIADIC quasar_v_stringWithFormat, quasar_NSString_stringWithFormatv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_initWithFormat, quasar_NSString_initWithFormatv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_stringByAppendingFormat, quasar_NSString_stringByAppendingFormatv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_appendFormat, quasar_NSMutableString_appendFormatv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_arrayWithObjects, quasar_NSArray_arrayWithObjectsv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_initWithObjects, quasar_NSArray_initWithObjectsv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_dictionaryWithObjectsAndKeys, quasar_NSDictionary_dictionaryWithObjectsAndKeysv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_raiseFormat, quasar_NSException_raiseFormatv, 32, %r8\nQUASAR_OBJC_VARIADIC quasar_v_setWithObjects, quasar_NSSet_setWithObjectsv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_setInitWithObjects, quasar_NSSet_initWithObjectsv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_predicateWithFormat, quasar_NSPredicate_predicateWithFormatv, 24, %rcx\nQUASAR_OBJC_VARIADIC quasar_v_assertMethod, quasar_NSAssertionHandler_methodv, 40, %r9\nQUASAR_OBJC_VARIADIC quasar_v_assertFunction, quasar_NSAssertionHandler_functionv, 32, %r8\n");

extern "C" {
    static u8 quasar_v_stringWithFormat;
    static u8 quasar_v_initWithFormat;
    static u8 quasar_v_stringByAppendingFormat;
    static u8 quasar_v_appendFormat;
    static u8 quasar_v_arrayWithObjects;
    static u8 quasar_v_initWithObjects;
    static u8 quasar_v_dictionaryWithObjectsAndKeys;
    static u8 quasar_v_raiseFormat;
    static u8 quasar_v_setWithObjects;
    static u8 quasar_v_setInitWithObjects;
    static u8 quasar_v_predicateWithFormat;
    static u8 quasar_v_assertMethod;
    static u8 quasar_v_assertFunction;
}

public constexpr u32 STRING_WITH_FORMAT = 0;
public constexpr u32 INIT_WITH_FORMAT = 1;
public constexpr u32 STRING_BY_APPENDING_FORMAT = 2;
public constexpr u32 APPEND_FORMAT = 3;
public constexpr u32 ARRAY_WITH_OBJECTS = 4;
public constexpr u32 INIT_WITH_OBJECTS = 5;
public constexpr u32 DICTIONARY_WITH_OBJECTS_AND_KEYS = 6;
public constexpr u32 RAISE_FORMAT = 7;
public constexpr u32 SET_WITH_OBJECTS = 8;
public constexpr u32 SET_INIT_WITH_OBJECTS = 9;
public constexpr u32 PREDICATE_WITH_FORMAT = 10;
// NSAssertionHandler's two methods (objc.fscript): the list starts at
// lineNumber, the last fixed argument passed in a register (%r9 for the
// method form, %r8 for the function form); the description and its
// arguments follow on the stack.
public constexpr u32 ASSERT_METHOD = 11;
public constexpr u32 ASSERT_FUNCTION = 12;

// The entry point's address.
public u64 entry(u32 i) {
    unsafe {
        switch (i) {
            case 0: return u64(addr(&quasar_v_stringWithFormat));
            case 1: return u64(addr(&quasar_v_initWithFormat));
            case 2: return u64(addr(&quasar_v_stringByAppendingFormat));
            case 3: return u64(addr(&quasar_v_appendFormat));
            case 4: return u64(addr(&quasar_v_arrayWithObjects));
            case 5: return u64(addr(&quasar_v_initWithObjects));
            case 6: return u64(addr(&quasar_v_dictionaryWithObjectsAndKeys));
            case 7: return u64(addr(&quasar_v_raiseFormat));
            case 8: return u64(addr(&quasar_v_setWithObjects));
            case 9: return u64(addr(&quasar_v_setInitWithObjects));
            case 10: return u64(addr(&quasar_v_predicateWithFormat));
            case 11: return u64(addr(&quasar_v_assertMethod));
            default: return u64(addr(&quasar_v_assertFunction));
        }
    }
}
