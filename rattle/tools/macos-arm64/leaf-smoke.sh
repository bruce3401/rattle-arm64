#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
object="$work/spread.o"
driver=(/usr/bin/python3 compile.py)
cc=(/usr/bin/clang -arch arm64 -std=c11 -Wall -Wextra -Werror)

"${driver[@]}" --leaf spread spread.rt -o "$object"
file -b "$object" | grep -E 'Mach-O 64-bit object arm64'
"${driver[@]}" --leaf spread --emit-mir spread.rt -o "$work/spread.mir"
grep -Fq 'result = RattleLanguage.Syntax.int RattleLanguage.Syntax.u64' "$work/spread.mir"
grep -Fq 'RattleLanguage.Syntax.sub RattleLanguage.Syntax.strict' "$work/spread.mir"

# Changing operand order must change the code, not just the exported symbol.
echo 'pub fn reverse(a: u64, b: u64) -> u64 { a - b }' > "$work/reverse.rt"
"${driver[@]}" --leaf reverse -S "$work/reverse.rt" -o "$work/reverse.s"
/usr/bin/clang -arch arm64 -c "$work/reverse.s" -o "$work/reverse.o"
"${cc[@]}" tests/leaf.c "$object" "$work/reverse.o" -o "$work/test"
/usr/bin/arch -arm64 "$work/test"

"${cc[@]}" spread.c "$object" -o "$work/quote"
normal=$("$work/quote" 10000 10007)
widest=$("$work/quote" 0 18446744073709551615)
test "$normal" = 7
test "$widest" = 18446744073709551615
bad_quote() {
    local rc=0
    "$work/quote" "$2" "$3" > "$work/out" 2> "$work/err" || rc=$?
    test "$rc" = "$1" && test ! -s "$work/out" && test -s "$work/err" || {
        echo "unexpected result for quote $2 $3: status $rc" >&2
        exit 1
    }
}
bad_quote 1 101 101
bad_quote 1 102 101
bad_quote 2 -1 100
bad_quote 2 1 18446744073709551616
bad_quote 2 1 2.5

cp "$object" "$work/previous"
rc=0
"${driver[@]}" --leaf 'bad.name' spread.rt -o "$object" 2> "$work/log" || rc=$?
test "$rc" = 2
grep -q 'ASCII identifier' "$work/log"
cmp "$object" "$work/previous"

reject() {
    printf '%s\n' "$1" > "$work/input.rt"
    if "${driver[@]}" --leaf spread "$work/input.rt" -o "$object" > "$work/log" 2>&1; then
        echo "unexpectedly compiled: $1" >&2
        exit 1
    fi
    grep -q '^Rattle: error:' "$work/log" || { cat "$work/log" >&2; exit 1; }
    cmp "$object" "$work/previous"
}
reject 'pub fn other(x: u64, y: u64) -> u64 { y - x }'
reject 'pub fn spread(x: u8, y: u64) -> u64 { y - x }'
reject 'pub fn spread(x: u64, y: u64) -> u8 { y - x }'
reject 'pub fn spread(x: u64, y: u64) -> u64 { y << x }'
reject 'pub fn spread(x: u64, x: u64) -> u64 { x - x }'
reject 'pub fn spread(x: u64, y: u64) -> u64 { z - x }'
reject 'pub fn spread(x: u64, y: u64) -> u64 { 7u32 }'
reject 'pub fn spread(x: u64, y: u64) -> u64 { #[allow(unused)] let p: u64 = 1; p }'
reject 'pub fn spread(x: u64, y: u64) -> u64 ensures { result ≡ 0 } { y - x }'
reject 'pub fn spread(x: u64, y: u64) -> u64 { y - x } fn extra() {}'
reject 'fn main() -> u8 { 42 }'
echo 'macOS arm64 leaf tests passed'
