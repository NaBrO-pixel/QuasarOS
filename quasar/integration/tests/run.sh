#!/bin/sh
# tests/run.sh QUASAR SDK WORKDIR: checks of the integration files
# (quasar/integration/README.md).
#
#   1. `make install` writes quasar-exec and both binfmt registrations, with
#      the prefix substituted, fixed modes, and the same rule in both.
#   2. The rule matches a real x86_64 Mach-O executable built with the SDK
#      and nothing else: a Mach-O object, dylib or bundle, other CPU types,
#      32-bit and fat Mach-O, ELF, scripts and short files. The kernel's
#      binfmt_misc test (offset 0: (byte & mask) == (magic & mask) for every
#      byte, and the file must be long enough) is reimplemented here.
#   3. quasar-exec runs the program with its arguments and exit status, and
#      passes Quasar's own status through for files Quasar refuses.
#   4. Where this process may register binfmt_misc entries, the rule is
#      registered under a test name and a Mach-O program is started directly;
#      elsewhere this step reports SKIP.
set -u
Q=$1 SDK=$2 W=$3
HERE=$(cd "$(dirname "$0")" && pwd)
I=$(cd "$HERE/.." && pwd)
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

[ -e "$W" ] && { chmod -R u+w "$W"; rm -r "$W"; }
mkdir -p "$W" || exit 1

# 1. Installed files.
P=$W/prefix
make --no-print-directory -C "$I" PREFIX="$P" install >"$W/install.log" 2>&1 || { cat "$W/install.log"; echo "FAIL: make install"; exit 1; }
X=$P/libexec/quasar/quasar-exec
CONF=$P/lib/binfmt.d/quasar-macho.conf
BF=$P/share/binfmts/quasar-macho
[ "$(stat -c %a "$X" 2>/dev/null)" = 755 ] && ok || bad "quasar-exec missing or not mode 755"
[ "$(stat -c %a "$CONF" 2>/dev/null)" = 644 ] && [ "$(stat -c %a "$BF" 2>/dev/null)" = 644 ] && ok || bad "binfmt files missing or not mode 644"
grep -q '@[A-Z]*@' "$X" "$CONF" "$BF" && bad "unsubstituted template variable" || ok
grep -qF "exec $P/bin/quasar run \"\$@\"" "$X" && ok || bad "quasar-exec does not run $P/bin/quasar"

# The systemd line: :name:type:offset:magic:mask:interpreter:flags
line=$(grep -v '^[#;]' "$CONF" | grep -v '^$')
[ "$(printf '%s\n' "$line" | wc -l)" -eq 1 ] && ok || bad "binfmt.d file has more than one rule"
IFS=: read -r empty name type offset magic mask interp flags rest <<EOF
$line
EOF
[ -z "$empty" ] && [ "$name" = quasar-macho ] && [ "$type" = M ] && [ -z "$offset" ] && [ -z "$flags" ] && [ -z "$rest" ] \
    && ok || bad "binfmt.d fields: '$line'"
[ "$interp" = "$X" ] && ok || bad "binfmt.d interpreter '$interp'"
[ "$(sed -n 's/^interpreter //p' "$BF")" = "$X" ] && [ "$(sed -n 's/^magic //p' "$BF")" = "$magic" ] \
    && [ "$(sed -n 's/^mask //p' "$BF")" = "$mask" ] && [ "$(sed -n 's/^package //p' "$BF")" = quasar-integration ] \
    && ok || bad "binfmts file disagrees with the binfmt.d rule"
hexes() { printf '%s' "$1" | sed 's/\\x/ /g; s/^ //'; }
M=$(hexes "$magic") K=$(hexes "$mask")
[ "$(echo $M | wc -w)" -eq 16 ] && [ "$(echo $K | wc -w)" -eq 16 ] && ok || bad "magic and mask are not 16 bytes"

# matches FILE: the kernel's test for this rule.
matches() {
    b=$(od -An -tx1 -N16 "$1" | tr -s ' \n' ' ' | sed 's/^ //; s/ $//')
    [ "$(echo $b | wc -w)" -eq 16 ] || return 1
    set -- $b
    for m in $M; do
        k=${K%% *}; K2=${K#* }
        [ $(( 0x$1 & 0x$k )) -eq $(( 0x$m & 0x$k )) ] || { K=$(hexes "$mask"); return 1; }
        K=$K2; shift
    done
    K=$(hexes "$mask")
    return 0
}

# 2. What the rule matches.
have() { command -v "$1" >/dev/null 2>&1; }
if ! { { have clang-18 || have clang; } && { have ld64.lld-18 || have ld64.lld; }; } || [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: Mach-O checks need clang, ld64.lld and an x86_64 host"
    echo "integration tests: $pass passed, $fail failed"
    [ $fail -eq 0 ]; exit
fi
cd "$W" || exit 1
"$SDK/bin/quasar-cc" -O1 -o args "$HERE/args.c" >cc.log 2>&1 || { cat cc.log; bad "quasar-cc args.c"; }
"$SDK/bin/quasar-cc" -O1 -c -o args.o "$HERE/args.c" >>cc.log 2>&1 || bad "quasar-cc -c args.c"
"$SDK/bin/quasar-cc" -O1 -dynamiclib -o libargs.dylib "$HERE/args.c" >>cc.log 2>&1 || bad "quasar-cc -dynamiclib args.c"
"$SDK/bin/quasar-cc" -O1 -bundle -o args.bundle "$HERE/args.c" >>cc.log 2>&1 || bad "quasar-cc -bundle args.c"
matches args && ok || bad "rule does not match an x86_64 MH_EXECUTE"
# The same header with another CPU subtype (masked) still matches.
{ head -c 8 args; printf '\003\000\000\200'; tail -c +13 args; } >subtype && matches subtype && ok || bad "rule depends on the CPU subtype"
for f in args.o libargs.dylib args.bundle; do
    matches "$f" && bad "rule matches $f" || ok
done
# Headers that must not match: arm64, i386 (32-bit), fat, PowerPC 64 big-endian, ELF, script, short.
printf '\317\372\355\376\014\000\000\001\000\000\000\000\002\000\000\000' >arm64
printf '\316\372\355\376\007\000\000\000\003\000\000\000\002\000\000\000' >i386
printf '\312\376\272\276\000\000\000\002\001\000\000\007\000\000\000\003' >fat
printf '\376\355\372\317\001\000\000\022\000\000\000\000\000\000\000\002' >ppc64
printf '\317\372\355\376\007\000\000\001' >short
printf '#!/bin/sh\necho no\n' >script
for f in arm64 i386 fat ppc64 short script /bin/sh; do
    matches "$f" && bad "rule matches $f" || ok
done

# 3. quasar-exec, with $P/bin/quasar linked to the quasar under test.
mkdir -p "$P/bin" && ln -sf "$Q" "$P/bin/quasar"
"$Q" run ./args "a b" "" c >want.txt 2>&1; want=$?
"$X" ./args "a b" "" c >got.txt 2>&1; got=$?
[ $got -eq 44 ] && [ $want -eq 44 ] && ok || bad "exit status: quasar-exec $got, quasar run $want, want 44"
printf '[./args]\n[a b]\n[]\n[c]\n' >expect.txt
cmp -s expect.txt got.txt && cmp -s want.txt got.txt && ok || { bad "arguments"; cat got.txt; }
"$X" "$W/args" >abs.txt 2>&1; [ $? -eq 41 ] && grep -qxF "[$W/args]" abs.txt && ok || bad "absolute path"
for f in args.o script; do
    "$Q" run "./$f" >/dev/null 2>&1; want=$?
    "$X" "./$f" >/dev/null 2>&1; got=$?
    [ $want -ne 0 ] && [ $got -eq $want ] && ok || bad "refused $f: quasar-exec $got, quasar run $want"
done
"$X" ./missing >/dev/null 2>&1; st=$?
[ $st -ne 0 ] && [ $st -lt 128 ] && ok || bad "missing file: status $st"

# 4. A live registration.
R=/proc/sys/fs/binfmt_misc
NAME=quasar-test-$$
if [ -w "$R/register" ]; then
    if printf '%s\n' ":$NAME:M::$magic:$mask:$X:" >"$R/register" 2>/dev/null; then
        chmod +x args
        ./args x >live.txt 2>&1; st=$?
        [ $st -eq 42 ] && grep -qxF "[x]" live.txt && ok || bad "registered rule: status $st"
        # An object file, even executable, is not handed to Quasar: the
        # kernel refuses it (the shell reports 126, or 2 when it tries to
        # read it as a script).
        cp args.o obj && chmod +x obj
        ./obj >obj.txt 2>&1; st=$?
        [ $st -ne 0 ] && ! grep -q '^\[' obj.txt && ok || bad "an executable Mach-O object ran (status $st)"
        echo -1 >"$R/$NAME"
        [ -e "$R/$NAME" ] && bad "test entry not removed" || ok
    else
        bad "registering the rule failed"
    fi
else
    echo "SKIP: $R/register is not writable here; the rule was not registered"
fi

echo "integration tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
