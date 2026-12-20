// SPDX-License-Identifier: Apache-2.0
#include "../spread.h"
#include <inttypes.h>
#include <stdio.h>

// Compiled separately from a function with the operands reversed.
uint64_t rattle_reverse(uint64_t a, uint64_t b);

static int check(uint64_t bid, uint64_t ask) {
    uint64_t want = ask > bid ? ask - bid : 0;
    uint64_t got = rattle_spread(bid, ask);
    rattle_u64_result pair = checked_rattle_spread(bid, ask);
    uint64_t swapped = rattle_reverse(ask, bid);
    if (got == want && swapped == want && pair.value == want && pair.ok == (ask >= bid))
        return 1;
    fprintf(stderr, "bid=%" PRIu64 " ask=%" PRIu64 ": expected %" PRIu64
            ", got %" PRIu64 " and %" PRIu64 ", checked=(%" PRIu64 ", %" PRIu64 ")\n",
            bid, ask, want, got, swapped, pair.value, pair.ok);
    return 0;
}

int main(void) {
    const uint64_t prices[] = {
        0, 1, 2, 10000, 10007, UINT32_MAX, UINT64_C(1) << 32,
        INT64_MAX, UINT64_C(1) << 63, UINT64_MAX - 1, UINT64_MAX
    };
    const size_t count = sizeof prices / sizeof prices[0];
    for (size_t i = 0; i < count; ++i)
        for (size_t j = 0; j < count; ++j)
            if (!check(prices[i], prices[j])) return 1;
    printf("%zu quote pairs passed in both operand orders\n", count * count);
    return 0;
}
