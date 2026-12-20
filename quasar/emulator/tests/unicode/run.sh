#!/bin/sh
# tests/unicode/run.sh UCDGEN UCD LICENSE WORKDIR: checks of the Unicode
# table generator (tools/ucdgen.nc, docs/LANGUAGE_DECISIONS.md LD-007).
# The tables themselves are checked by tests/unit/test_unicode.nc.
#
# - wrong usage (status 2);
# - a missing database, a damaged UnicodeData.txt line and a
#   SpecialCasing.txt without its entries are refused (status 1, the file
#   named), and no output file is written;
# - two runs on the same files give identical output (reproducible), and
#   the output carries the Unicode License v3 notice.
set -u
[ $# -eq 4 ] || { echo "usage: $0 UCDGEN UCD LICENSE WORKDIR" >&2; exit 2; }
G=$1 UCD=$2 LIC=$3 W=$4
rm -rf "$W"; mkdir -p "$W"
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
FILES="UnicodeData.txt SpecialCasing.txt CaseFolding.txt DerivedCoreProperties.txt DerivedNormalizationProps.txt DerivedAge.txt"
# refused NAME TEXT DIR: ucdgen on DIR exits 1, says TEXT and writes nothing.
refused() {
    rm -f "$W/out.nc"
    "$G" "$3" "$LIC" "$W/out.nc" >"$W/err.txt" 2>&1
    st=$?
    if [ $st -eq 1 ] && grep -qF -- "$2" "$W/err.txt" && [ ! -e "$W/out.nc" ]; then ok; else
        bad "$1: status $st, $(head -3 "$W/err.txt" | tr '\n' ' ')"
    fi
}
"$G" >"$W/err.txt" 2>&1
[ $? -eq 2 ] && grep -q "usage: ucdgen" "$W/err.txt" && ok || bad "usage"

refused "missing database" "DerivedAge.txt: cannot be read" "$W/none"

copy() { rm -rf "$W/$1"; mkdir -p "$W/$1"; for f in $FILES; do cp "$UCD/$f" "$W/$1/"; done; }
copy damaged
sed -i 's/^0041;LATIN CAPITAL LETTER A;Lu;/0041;LATIN CAPITAL LETTER A;Xx;/' "$W/damaged/UnicodeData.txt"
refused "unknown category" "UnicodeData.txt: 0041;LATIN CAPITAL LETTER A;Xx" "$W/damaged"
copy short
grep -v '^0' "$W/short/SpecialCasing.txt" > "$W/short/s" && mv "$W/short/s" "$W/short/SpecialCasing.txt"
refused "SpecialCasing.txt without entries" "SpecialCasing.txt" "$W/short"
copy order
# A decomposition line moved to the end breaks UnicodeData.txt's order.
grep '^00C0;' "$W/order/UnicodeData.txt" > "$W/order/line"
grep -v '^00C0;' "$W/order/UnicodeData.txt" > "$W/order/u" && cat "$W/order/u" "$W/order/line" > "$W/order/UnicodeData.txt"
refused "unsorted UnicodeData.txt" "DECOMP_CP: not in increasing order" "$W/order"

"$G" "$UCD" "$LIC" "$W/a.nc" && "$G" "$UCD" "$LIC" "$W/b.nc" && cmp -s "$W/a.nc" "$W/b.nc" && ok || bad "two runs differ or failed"
grep -q "^// UNICODE LICENSE V3$" "$W/a.nc" && grep -q "^// Modified: the data files were converted" "$W/a.nc" && ok || bad "license notice missing"
echo "unicode generator tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
