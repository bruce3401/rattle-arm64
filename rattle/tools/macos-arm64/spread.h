// SPDX-License-Identifier: Apache-2.0
#ifndef RATTLE_ARM64_SPREAD_H
#define RATTLE_ARM64_SPREAD_H

#include "scalar.h"

// Integer ticks in the same units. Zero means bid >= ask, not a valid spread.
uint64_t rattle_spread(uint64_t bid, uint64_t ask);
// Equality is valid subtraction (0, 1), not a positive quote. Check value too.
rattle_u64_result checked_rattle_spread(uint64_t bid, uint64_t ask);

#endif
