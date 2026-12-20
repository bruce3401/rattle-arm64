#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")"
/usr/bin/arch -arm64 ../../../antt/target/release/antt check --no-cache -j 2 src
for test in smoke.sh leaf-smoke.sh scalar-smoke.sh dot-smoke.sh; do
    echo "== $test =="
    /bin/bash "$test"
done
