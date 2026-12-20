#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
driver=(/usr/bin/python3 compile.py --dot dot)
object="$work/dot.o"

"${driver[@]}" --emit-mir dot.rt -o "$work/dot.mir"
grep -Fq 'RattleLanguage.Syntax.mul RattleLanguage.Syntax.strict' "$work/dot.mir"
# The symbol is chosen by the caller, not a magic name. Reversing the
# multiplication must still put the unsigned input first in USDOT.
echo 'pub fn pair(w: i8, x: u8) -> i32 { (x as i32) * (w as i32) }' > "$work/pair.rt"
/usr/bin/python3 compile.py --dot pair -S "$work/pair.rt" -o "$work/pair.s"
grep -Fxq '_rattle_pair:' "$work/pair.s"
grep -Fq 'usdot v0.4s, v16.16b, v4.16b' "$work/pair.s"
"${driver[@]}" dot.rt -o "$object"
file -b "$object" | grep -F 'Mach-O 64-bit object arm64'
/usr/bin/clang -arch arm64 -std=c11 -Wall -Wextra -Werror tests/dot.c "$object" -o "$work/check"
if [ "$(/usr/sbin/sysctl -n hw.optional.arm.FEAT_I8MM 2>/dev/null || :)" = 1 ]; then
    /usr/bin/arch -arm64 "$work/check"
else
    echo 'SKIP: executing USDOT requires FEAT_I8MM'
fi

# Refuse other functions rather than silently substituting this kernel.
cp "$object" "$work/previous"
rc=0
"${driver[@]}" --leaf dot dot.rt -o "$object" 2> "$work/log" || rc=$?
test "$rc" = 2
cmp "$object" "$work/previous"
reject() {
    printf '%s\n' "$1" > "$work/bad.rt"
    if "${driver[@]}" "$work/bad.rt" -o "$object" > "$work/log" 2>&1; then
        echo "unexpectedly compiled: $1" >&2
        exit 1
    fi
    grep -q '^Rattle: error:' "$work/log" || { cat "$work/log" >&2; exit 1; }
    cmp "$object" "$work/previous"
}
reject 'pub fn other(w: i8, x: u8) -> i32 { (w as i32) * (x as i32) }'
reject 'pub fn dot(w: u8, x: i8) -> i32 { (w as i32) * (x as i32) }'
reject 'pub fn dot(w: i8, x: u8) -> i32 { (w as i32) + (x as i32) }'
reject 'pub fn dot(w: i8, x: u8) -> i32 { (w as i32) * (w as i32) }'
reject 'pub fn dot(w: i8, x: u8) -> i32 { (w as i32) * (x as i32) } fn extra() {}'
echo 'macOS arm64 dot compilation tests passed'
