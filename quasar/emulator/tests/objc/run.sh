#!/bin/sh
# Objective-C metadata fixture tests: run.sh QUASAR WORKDIR
# (docs/OBJC_RUNTIME.md §7, milestone O1).
#
# Builds Objective-C programs with clang and LLVM's ld64.lld against small
# stand-in libraries (no Apple SDK, header or binary: the stand-ins are C,
# installed under /usr/lib/libSystem.B.dylib and /usr/lib/libobjc.A.dylib),
# for macOS 10.13, 11 and 14, linked with dyld-info fixups and with
# chained fixups. `quasar inspect --objc` must report what the source
# declares, agree with llvm-objdump --objc-meta-data, and report the same
# metadata for both fixup encodings. A class with a relative method list
# (which clang 18 does not emit for x86_64) is written in assembly. Damaged
# copies must be reported as malformed (status 7).
#
# Needs clang, ld64.lld and llvm-objdump (LLVM 18 names are tried first);
# without them the script prints SKIP and exits 0 (tests/unit/test_objc.nc
# still runs).
set -u
Q=$1
W=$2
pass=0
fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
CLANG=$(tool clang) && LD=$(tool ld64.lld) && OBJDUMP=$(tool llvm-objdump) || {
    echo "SKIP: Objective-C fixture tests need clang, ld64.lld and llvm-objdump"
    exit 0
}

rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}

# The Objective-C section of `quasar inspect --objc FILE`, in objc-FILE.txt;
# its status in $st.
report() {
    "$Q" inspect --objc "$1" >"full-$1.txt" 2>"err-$1.txt"
    st=$?
    sed -n '/^  Objective-C$/,/^  Quasar support$/p' "full-$1.txt" >"objc-$1.txt"
}
# has FILE LINE: the report of FILE has this exact line.
has() {
    if grep -qxF -- "$2" "objc-$1.txt"; then ok; else bad "$1: no line '$2'"; sed 's/^/  got: /' "objc-$1.txt" | head -60; fi
}

# ---- stand-in libraries -------------------------------------------------------

cat > sys.c <<'EOF'
/* Stand-in for the libSystem symbols the fixtures import. */
int puts(const char *s) { (void)s; return 0; }
void stub_binder(void) __asm__("dyld_stub_binder");
void stub_binder(void) {}
void block_stack(void) __asm__("__NSConcreteStackBlock");
void block_stack(void) {}
void block_global(void) __asm__("__NSConcreteGlobalBlock");
void block_global(void) {}
void unwind_resume(void) __asm__("__Unwind_Resume");
void unwind_resume(void) {}
EOF
# Stand-in libobjc: each name below becomes a function, except the classes
# and the empty cache, which are data.
cat > objc-names.txt <<'EOF'
_objc_msgSend
_objc_msgSendSuper2
_objc_alloc
_objc_alloc_init
_objc_opt_new
_objc_opt_class
_objc_retain
_objc_release
_objc_autorelease
_objc_autoreleaseReturnValue
_objc_retainAutoreleasedReturnValue
_objc_storeStrong
_objc_initWeak
_objc_storeWeak
_objc_loadWeakRetained
_objc_destroyWeak
_objc_getProperty
_objc_setProperty_atomic
_objc_setProperty_nonatomic
_objc_setProperty_nonatomic_copy
_objc_autoreleasePoolPush
_objc_autoreleasePoolPop
_objc_retainBlock
_objc_sync_enter
_objc_sync_exit
___objc_personality_v0
EOF
{
    echo "/* Stand-in for the libobjc symbols the fixtures import. */"
    i=0
    while read -r n; do
        echo "void f$i(void) __asm__(\"$n\");"
        echo "void f$i(void) {}"
        i=$((i + 1))
    done <objc-names.txt
    echo 'char empty_cache[16] __asm__("__objc_empty_cache");'
    echo 'char nsobject[40] __asm__("_OBJC_CLASS_$_NSObject");'
    echo 'char nsobject_meta[40] __asm__("_OBJC_METACLASS_$_NSObject");'
} >objcstub.c
link_flags="-arch x86_64 -platform_version macos 11.0 11.0"
build "$CLANG" -target x86_64-apple-macos11 -c sys.c -o sys.o
build "$CLANG" -target x86_64-apple-macos11 -c objcstub.c -o objcstub.o
build "$LD" $link_flags -dylib -install_name /usr/lib/libSystem.B.dylib sys.o -o libSystem.dylib
build "$LD" $link_flags -dylib -install_name /usr/lib/libobjc.A.dylib objcstub.o -o libobjc.dylib

# ---- programs -----------------------------------------------------------------

# Classes, a category, a protocol, super calls, +load, properties, ivars.
cat > classes.m <<'EOF'
__attribute__((objc_root_class))
@interface NSObject { void *isa; }
+ (id)new;
@end
@protocol Speaker
- (void)speak;
@optional
+ (int)volume;
@property (readonly) int loudness;
@end
@interface Thing : NSObject { int n; double d; }
@property int count;
@property (copy, nonatomic) id name;
- (int)answer;
+ (int)classAnswer;
@end
@interface Thing (Extra) <Speaker>
- (int)extra;
@end
@interface Sub : Thing
@end
@implementation Thing
- (int)answer { return 42 + n; }
+ (int)classAnswer { return 7; }
+ (void)load {}
@end
@implementation Thing (Extra)
- (int)extra { return [super answer]; }
- (void)speak {}
- (int)loudness { return 3; }
@end
@implementation Sub
- (int)answer { return [super answer] + 1; }
@end
int main(void) { return [Sub classAnswer] + [[Sub new] answer]; }
EOF
# ARC: strong and weak properties, a weak variable, a block, a pool,
# @synchronized.
cat > arc.m <<'EOF'
__attribute__((objc_root_class))
@interface NSObject { Class isa; }
+ (instancetype)alloc; - (instancetype)init; + (instancetype)new; + (Class)class;
@end
@interface Box : NSObject
@property (strong) id value;
@property (weak) id owner;
@end
@implementation Box
@end
typedef int (^Fn)(int);
static Fn make(int k) { return ^(int x) { return x + k; }; }
int main(void) {
    @autoreleasepool {
        Box *b = [Box new];
        Box *c = [[Box alloc] init];
        b.value = c;
        c.owner = b;
        __weak Box *w = c;
        Fn f = make(3);
        @synchronized (b) { if (w) return f(39); }
    }
    return 0;
}
EOF
# A root class with one class method (tests/frameworks/programs/objc-class.m).
cat > root.m <<'EOF'
__attribute__((objc_root_class))
@interface Thing
+ (int)answer;
@end
@implementation Thing
+ (int)answer { return 42; }
@end
int main(void) { return [Thing answer]; }
EOF

for t in 10.13 11 14; do
    for p in classes arc; do
        flags=""
        [ "$p" = arc ] && flags="-fobjc-arc -fblocks"
        build "$CLANG" -w $flags -target "x86_64-apple-macos$t" -c "$p.m" -o "$p-$t.o"
        build "$LD" $link_flags -no_fixup_chains "$p-$t.o" libSystem.dylib libobjc.dylib -o "$p-$t-info"
        build "$LD" $link_flags -fixup_chains "$p-$t.o" libSystem.dylib libobjc.dylib -o "$p-$t-chained"
    done
done
build "$CLANG" -target x86_64-apple-macos11 -c root.m -o root.o
build "$LD" $link_flags root.o libSystem.dylib libobjc.dylib -o root
# The classes as a dylib.
build "$LD" $link_flags -dylib -install_name /usr/local/lib/libclasses.dylib -fixup_chains \
    classes-11.o libSystem.dylib libobjc.dylib -o libclasses.dylib

# A class whose method list is relative (12-byte entries: offsets to a
# selector reference, to the types and to the code). Written by hand,
# because clang 18 emits absolute lists for x86_64.
cat > relative.s <<'EOF'
    .section __TEXT,__text,regular,pure_instructions
    .globl _main
_main:
    xorl %eax, %eax
    retq
rel_one:
    retq
rel_two:
    retq

    .section __TEXT,__objc_methname,cstring_literals
n_one:  .asciz "one"
n_two:  .asciz "two:"
n_cls:  .asciz "Rel"
    .section __TEXT,__objc_methtype,cstring_literals
t_one:  .asciz "v16@0:8"
t_two:  .asciz "v24@0:8@16"

    .section __DATA,__objc_selrefs,literal_pointers,no_dead_strip
    .p2align 3
s_one:  .quad n_one
s_two:  .quad n_two

    .section __DATA,__objc_const
    .p2align 3
methods:
    .long 0x8000000c
    .long 2
m0: .long s_one - m0
m1: .long t_one - m1
m2: .long rel_one - m2
m3: .long s_two - m3
m4: .long t_two - m4
m5: .long rel_two - m5
ro:
    .long 2
    .long 8
    .long 8
    .long 0
    .quad 0
    .quad n_cls
    .quad methods
    .quad 0
    .quad 0
    .quad 0
    .quad 0
meta_ro:
    .long 3
    .long 40
    .long 40
    .long 0
    .quad 0
    .quad n_cls
    .quad 0
    .quad 0
    .quad 0
    .quad 0
    .quad 0

    .section __DATA,__objc_data
    .p2align 3
    .globl _OBJC_CLASS_$_Rel
_OBJC_CLASS_$_Rel:
    .quad _OBJC_METACLASS_$_Rel
    .quad 0
    .quad __objc_empty_cache
    .quad 0
    .quad ro
    .globl _OBJC_METACLASS_$_Rel
_OBJC_METACLASS_$_Rel:
    .quad _OBJC_METACLASS_$_Rel
    .quad _OBJC_CLASS_$_Rel
    .quad __objc_empty_cache
    .quad 0
    .quad meta_ro

    .section __DATA,__objc_classlist,regular,no_dead_strip
    .p2align 3
    .quad _OBJC_CLASS_$_Rel
    .section __DATA,__objc_imageinfo,regular,no_dead_strip
    .long 0
    .long 64
EOF
build "$CLANG" -target x86_64-apple-macos11 -c relative.s -o relative.o
build "$LD" $link_flags -no_fixup_chains relative.o libSystem.dylib libobjc.dylib -o relative-info
build "$LD" $link_flags -fixup_chains relative.o libSystem.dylib libobjc.dylib -o relative-chained

# ---- what the reports say -----------------------------------------------------

for t in 10.13 11 14; do
    for e in info chained; do
        f=classes-$t-$e
        report "$f"
        [ "$st" -eq 0 ] && ok || bad "$f: status $st"
        has "$f" "    classes: 2, categories: 1, protocols: 1"
        has "$f" "    class Thing"
        has "$f" "      superclass: NSObject (imported from /usr/lib/libobjc.A.dylib)"
        has "$f" "      instance size 40 (ivars start at 8)"
        has "$f" "      ivar n  i  offset 8, size 4, alignment 2^2"
        has "$f" "      ivar d  d  offset 16, size 8, alignment 2^3"
        has "$f" "      ivar _name  @  offset 32, size 8, alignment 2^3"
        has "$f" "      property name  T@,C,N,V_name"
        has "$f" "      - setCount:  v20@0:8i16"
        has "$f" "      + classAnswer  i16@0:8"
        has "$f" "      + load  v16@0:8"
        has "$f" "      metaclass superclass: NSObject (imported from /usr/lib/libobjc.A.dylib)"
        has "$f" "    class Sub"
        has "$f" "      superclass: Thing"
        has "$f" "      instance size 40 (ivars start at 40)"
        has "$f" "    category Extra on Thing"
        has "$f" "      conforms to Speaker"
        has "$f" "      - extra  i16@0:8"
        has "$f" "    protocol Speaker"
        has "$f" "      - speak  v16@0:8"
        has "$f" "      + volume  i16@0:8  (optional)"
        has "$f" "    class references: Sub"
        has "$f" "    superclass references: Thing Sub"
        has "$f" "    classes with +load: Thing"
        grep -q "problem" "objc-$f.txt" && bad "$f: problems reported" || ok
    done
    # Both fixup encodings give the same report.
    if cmp -s "objc-classes-$t-info.txt" "objc-classes-$t-chained.txt"; then ok; else
        bad "classes-$t: the reports of the two fixup encodings differ"; diff "objc-classes-$t-info.txt" "objc-classes-$t-chained.txt" | head
    fi

    for e in info chained; do
        f=arc-$t-$e
        report "$f"
        [ "$st" -eq 0 ] && ok || bad "$f: status $st"
        has "$f" "    class Box"
        has "$f" "      flags: arc c++-structors c++-destructor-only"
        has "$f" "      - .cxx_destruct  v16@0:8"
        has "$f" "      property value  T@,&,V_value"
        has "$f" "      property owner  T@,W,V_owner"
        has "$f" "      - setOwner:  v24@0:8@16"
        has "$f" "      ivar _owner  @  offset 16, size 8, alignment 2^3"
    done
    if cmp -s "objc-arc-$t-info.txt" "objc-arc-$t-chained.txt"; then ok; else
        bad "arc-$t: the reports of the two fixup encodings differ"; diff "objc-arc-$t-info.txt" "objc-arc-$t-chained.txt" | head
    fi
done

report root
[ "$st" -eq 0 ] && ok || bad "root: status $st"
has root "    class Thing"
has root "      superclass: none"
has root "      flags: root"
has root "      + answer  i16@0:8"

report libclasses.dylib
[ "$st" -eq 0 ] && ok || bad "libclasses.dylib: status $st"
has libclasses.dylib "    classes: 2, categories: 1, protocols: 1"
has libclasses.dylib "      superclass: NSObject (imported from /usr/lib/libobjc.A.dylib)"

for e in info chained; do
    f=relative-$e
    report "$f"
    [ "$st" -eq 0 ] && ok || bad "$f: status $st"
    has "$f" "    class Rel"
    has "$f" "      (relative method list, 2 methods)"
    has "$f" "      - one  v16@0:8"
    has "$f" "      - two:  v24@0:8@16"
    has "$f" "    selector references: 2"
done

# Without --objc, inspect only says the metadata is there.
"$Q" inspect classes-11-info >plain.txt 2>&1
if grep -qxF "  Objective-C: metadata present (--objc shows it)" plain.txt && ! grep -q "class Thing" plain.txt; then ok; else bad "inspect without --objc"; fi
"$Q" inspect --objc libSystem.dylib >plain.txt 2>&1
if ! grep -q "Objective-C" plain.txt; then ok; else bad "an image without metadata shows an Objective-C section"; fi

# ---- agreement with llvm-objdump ----------------------------------------------

# Every method (name and types) of the classes and categories llvm-objdump
# lists, and no other, for the dyld-info images (llvm-objdump 18 does not
# follow chained fixups, and does not decode protocols).
for f in classes-10.13-info classes-11-info classes-14-info arc-11-info root; do
    "$OBJDUMP" --macho --objc-meta-data "$f" |
        awk '$1 == "name" && NF == 3 { n = $3; next } $1 == "types" && n != "" { print n, $3 } { n = "" }' | sort -u >want.txt
    awk '/^    (class|category) / { p = 1 } /^    protocol / { p = 0 } p && ($1 == "-" || $1 == "+") { print $2, $3 }' "objc-$f.txt" | sort -u >got.txt
    if [ -s want.txt ] && cmp -s want.txt got.txt; then ok; else bad "$f: methods differ from llvm-objdump"; diff want.txt got.txt | head; fi
    # Classes: the same count in the class list.
    want=$("$OBJDUMP" --macho --objc-meta-data "$f" | sed -n '/__objc_classlist/,/^Contents of/p' | grep -c '^[0-9a-f]\{16\} ')
    if grep -qE "^    classes: $want," "objc-$f.txt"; then ok; else bad "$f: class count differs from llvm-objdump ($want)"; fi
done

# ---- damaged copies -----------------------------------------------------------

# The file offset of section NAME of FILE.
section_offset() {
    "$OBJDUMP" --macho --private-headers "$1" |
        awk -v s="$2" '$1 == "sectname" && $2 == s { f = 1 } f && $1 == "offset" { print $2; exit }'
}
# poke FILE OFFSET HEXBYTES: writes the bytes at OFFSET.
poke() {
    printf "$(echo "$3" | sed 's/../& /g' | awk '{ h = "0123456789abcdef"; for (i = 1; i <= NF; i++) printf "\\%03o", (index(h, substr($i, 1, 1)) - 1) * 16 + index(h, substr($i, 2, 1)) - 1 }')" |
        dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
}
# expect_bad NAME FILE PATTERN: inspect --objc reports a problem with
# PATTERN and exits with status 7.
expect_bad() {
    report "$2"
    if [ "$st" -eq 7 ] && grep -qF -- "$3" "objc-$2.txt"; then ok; else
        bad "$1: status $st, want 7 and '$3'"; sed 's/^/  got: /' "objc-$2.txt" | grep problem | head -5
    fi
}

# A class list entry pointing outside the image.
cp classes-11-info bad-classlist
off=$(section_offset bad-classlist __objc_classlist)
poke bad-classlist "$off" efbeadde00000000
expect_bad "class list entry outside the image" bad-classlist "lies outside the file's segments"

# A class list of a size that is not a multiple of 8 (the section header's size field).
cp classes-11-info bad-listsize
hdr=$(grep -boa "__objc_classlist" bad-listsize | head -1 | cut -d: -f1)
poke bad-listsize $((hdr + 40)) 0c00000000000000
expect_bad "class list size" bad-listsize "not a multiple of 8"

# A selector reference that holds no selector name.
cp relative-info bad-selref
off=$(section_offset bad-selref __objc_selrefs)
poke bad-selref "$off" 0000000000000000
expect_bad "empty selector reference" bad-selref "selector references do not hold a selector name"

# A relative method whose name offset leaves the image.
cp relative-info bad-relative
off=$(section_offset bad-relative __objc_const)
poke bad-relative $((off + 8)) ffffff7f
expect_bad "relative name offset" bad-relative "lies outside the file's segments"

echo "objc tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
