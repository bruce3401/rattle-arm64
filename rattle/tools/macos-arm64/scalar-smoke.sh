#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
driver=(/usr/bin/python3 compile.py --leaf)

"${driver[@]}" midpoint midpoint.rt -o "$work/midpoint.o"
cat > "$work/guarded.rt" <<'EOF'
pub fn guarded(x: u64) -> u64 {
    let unused: u64 = x + 81985529216486895u64;
    18446744073709551615u64 - x
}
EOF
cat > "$work/scale.rt" <<'EOF'
pub fn scale(x: u64, y: u64, z: u64) -> u64 {
    let product: u64 = x * y;
    product / z
}
EOF
cat > "$work/tagged.rt" <<'EOF'
pub fn tagged(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64) -> u64 {
    let prefix: u64 = (b * 10 + c) * 10 + d;
    let tag: u64 = ((prefix * 10 + e) * 10 + f) * 10 + g;
    a % h + tag
}
EOF
cat > "$work/chain.rt" <<'EOF'
pub fn chain(x: u64) -> u64 {
    let total: u64 = x + 1 + 1 + 1 + 1 + 1
                       + 1 + 1 + 1 + 1 + 1
                       + 1 + 1 + 1 + 1 + 1
                       + 1 + 1 + 1 + 1 + 1;
    total % 20 + x % 7
}
EOF
for name in guarded scale tagged chain; do
    "${driver[@]}" "$name" "$work/$name.rt" -o "$work/$name.o"
done
/usr/bin/clang -arch arm64 -std=c11 -Wall -Wextra -Werror tests/scalar.c "$work"/*.o -o "$work/test"
/usr/bin/arch -arm64 "$work/test"

cp "$work/midpoint.o" "$work/previous"
reject() {
    printf '%s\n' "$1" > "$work/midpoint.rt"
    if "${driver[@]}" midpoint "$work/midpoint.rt" -o "$work/midpoint.o" > "$work/log" 2>&1; then
        echo "unexpectedly compiled: $1" >&2
        exit 1
    fi
    grep -q '^Rattle: error:' "$work/log" || { cat "$work/log" >&2; exit 1; }
    cmp "$work/midpoint.o" "$work/previous"
}
reject 'pub fn midpoint() -> u64 { 0 }'
reject 'pub fn midpoint(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64) -> u64 { i }'
reject 'pub fn midpoint(x: u64, x: u64) -> u64 { x }'
reject 'pub fn midpoint(x: u64) -> u64 { let mut y: u64 = x; y }'
reject 'pub fn midpoint(x: u64) -> u64 { let x: u64 = x + 1; x }'
reject 'pub fn midpoint(x: u64) -> u64 { let y: u8 = 1; x }'
reject 'pub fn midpoint(x: u64) -> u64 { if x == 0 { 1 } else { x } }'
reject 'pub fn midpoint(x: u64) -> u64 { x + 18446744073709551616u64 }'
echo 'macOS arm64 scalar leaf tests passed'
