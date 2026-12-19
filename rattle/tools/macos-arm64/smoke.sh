#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
source_file="$work/test input.rt"
program="$work/native program"

run_case() {
    /usr/bin/python3 compile.py "$1" -o "$program"
    file -b "$program" | grep -E '^Mach-O 64-bit executable arm64$'
    local status=0
    /usr/bin/arch -arm64 "$program" || status=$?
    if [[ $status != "$2" ]]; then
        echo "expected exit $2, got $status for $(cat "$1")" >&2
        exit 1
    fi
    echo "native exit: $status"
}

reject() {
    printf '%s\n' "$1" > "$source_file"
    if /usr/bin/python3 compile.py "$source_file" -o "$program" > "$work/log" 2>&1; then
        echo "unexpectedly compiled: $1" >&2
        exit 1
    fi
    # An unrelated compiler failure is not a successful rejection.
    grep '^Rattle: error:' "$work/log" || { cat "$work/log" >&2; exit 1; }
    cmp "$program" "$work/previous"
}

run_case example.rt 42
printf '%s\n' 'fn main() -> u8 { 255u8 - 5 * 7 }' > "$source_file"
run_case "$source_file" 220
printf '%s\n' 'fn main() -> u8 { 17 - (9 + 8) }' > "$source_file"
run_case "$source_file" 0
ln "$source_file" "$work/alias.rt"
if /usr/bin/python3 compile.py "$source_file" -o "$work/alias.rt" 2> "$work/log"; then
    echo 'overwrote a source alias' >&2
    exit 1
fi
grep 'source and output must be different files' "$work/log"
cp "$program" "$work/previous"
reject 'fn main() -> u8 { 256 }'
reject 'fn main() -> u8 { 255 + 1 - 1 }'
reject 'fn main() -> u8 { 2 - 3 }'
reject 'fn main() -> u8 { 16 * 16 }'
reject 'fn main() -> u8 { 2 + }'
reject 'fn main() -> u8 { 8 / 2 }'
reject 'fn main() -> u8 { 7u16 }'
reject 'fn main() -> u8 { 7; }'
reject 'fn other() -> u8 { 7 }'
reject 'fn main() -> u8 ensures { result ≡ 0 } { 1 }'
reject 'fn main() -> u8 { 1 } fn extra() -> u8 { 2 }'
reject 'fn main() -> u16 { 7 }'
echo 'macOS arm64 smoke tests passed'
