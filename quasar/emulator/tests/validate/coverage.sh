#!/bin/sh
# Function coverage (docs/VALIDATION.md §6): coverage.sh PROFILE_DIR
#
# PROFILE_DIR holds the .profraw files written by a build with
# -fprofile-generate while `make test` ran (make validate does this). They
# are merged, and each instrumented function counts as executed when any of
# its counters is non-zero: IR instrumentation puts a counter on at least
# one edge of every path from entry to exit, so a function that ran has one.
# Functions are grouped by emulator directory (emulator.<dir>), C-named
# entry points (quasar_*) separately; test modules and NovaC's library
# instances are not counted. The functions that never ran are listed in
# PROFILE_DIR/unexecuted.txt.
set -u
D=$1
PD=$(command -v llvm-profdata-18 || command -v llvm-profdata) || { echo "coverage: SKIP (llvm-profdata not found)"; exit 0; }
ls "$D"/*.profraw >/dev/null 2>&1 || { echo "coverage: SKIP (no profiles in $D)"; exit 0; }
"$PD" merge -o "$D/merged.profdata" "$D"/*.profraw || exit 1
"$PD" show --all-functions --counts "$D/merged.profdata" | awk -v unexec="$D/unexecuted.txt" '
    /^  [^ ].*:$/ {
        name = substr($0, 3, length($0) - 3)
        sub(/^.*;/, "", name)   # internal functions: "file;name"
        next
    }
    /Block counts:/ {
        line = $0
        sub(/.*\[/, "", line); sub(/\].*/, "", line)
        n = split(line, c, ", ")
        hit = 0
        for (i = 1; i <= n; i++) if (c[i] + 0 > 0) hit = 1
        g = ""
        if (name ~ /^_NC8emulator5tests/) next
        if (name ~ /^_NC8emulator/) {
            rest = substr(name, 13)
            match(rest, /^[0-9]+/)
            len = substr(rest, 1, RLENGTH) + 0
            g = substr(rest, RLENGTH + 1, len) "/"
        } else if (name ~ /^quasar_/) {
            g = "C entry points (quasar_*)"
        } else next
        if (seen[name]++) next
        total[g]++; all++
        if (hit) { done[g]++; alldone++ } else print g " " name > unexec
    }
    END {
        for (g in total) printf "  %-28s %4d of %4d functions executed (%.0f%%)\n", g, done[g], total[g], 100 * done[g] / total[g] | "sort"
        close("sort")
        printf "coverage: %d of %d emulator functions executed (%.0f%%)\n", alldone, all, 100 * alldone / all
        close(unexec)
    }'
