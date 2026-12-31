#!/bin/sh
# Real application binaries (docs/REAL_APPLICATIONS.md):
#   sh run.sh QUASAR WORK [MATERIAL]
# MATERIAL is a directory filled by fetch.sh. Without it the tests are
# skipped (the binaries are not committed, RD-2).
#
# R1: `quasar deps --survey` on each target's executable or library; the
# report, with MATERIAL's path replaced by "MATERIAL", must equal
# expected/NAME.txt, and the exit status must be the recorded one.
set -u
Q=$1
W=$2
MATERIAL=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

if [ -z "$MATERIAL" ] || [ ! -d "$MATERIAL/platypus-5.3" ]; then
    echo "realapps tests: skipped (run tests/realapps/fetch.sh DIR and give DIR)"
    exit 0
fi
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
MATERIAL=$(cd "$MATERIAL" && pwd)
rm -rf "$W"
mkdir -p "$W"

# survey NAME STATUS PATH: the survey of MATERIAL/PATH.
survey() {
    "$Q" deps --survey "$MATERIAL/$3" 2>&1 | sed "s#$MATERIAL/#MATERIAL/#g" >"$W/$1.txt"
    got=$("$Q" deps --survey "$MATERIAL/$3" >/dev/null 2>&1; echo $?)
    if [ "$got" -ne "$2" ]; then bad "survey $1: status $got, want $2"; return; fi
    if cmp -s "$HERE/expected/$1.txt" "$W/$1.txt"; then ok; else
        bad "survey $1: the report differs from expected/$1.txt"
        diff "$HERE/expected/$1.txt" "$W/$1.txt" | head -20
    fi
}

survey platypus_clt 5 platypus-5.3/bin/platypus_clt
survey ScriptExec 5 platypus-5.3/bin/ScriptExec
survey Platypus 5 platypus-5.3/Platypus.app/Contents/MacOS/Platypus
survey Updater 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updater
survey Autoupdate 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Autoupdate
survey Sparkle 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Sparkle
survey Cyberduck 5 cyberduck-9.7.0/Cyberduck
survey VLC 5 vlc-3.0.24-bin/VLC.app/Contents/MacOS/VLC

echo "realapps tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
