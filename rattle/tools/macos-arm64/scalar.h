// SPDX-License-Identifier: Apache-2.0
#ifndef RATTLE_ARM64_SCALAR_H
#define RATTLE_ARM64_SCALAR_H

#include <stdint.h>

// Darwin arm64: two integer return registers, x0 and x1. On failure both
// fields are zero. On success ok is 1, including when value is zero.
typedef struct {
    uint64_t value;
    uint64_t ok;
} rattle_u64_result;

uint64_t rattle_midpoint(uint64_t bid, uint64_t ask);
rattle_u64_result checked_rattle_midpoint(uint64_t bid, uint64_t ask);

#endif
