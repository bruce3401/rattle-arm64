// SPDX-License-Identifier: Apache-2.0
// Native-only baseline: no compiler startup or data generation in the timing.
#include "../spread.h"
#include <inttypes.h>
#include <stdio.h>
#include <time.h>

enum { quotes = 4096, passes = 512 };
static uint64_t bids[quotes], asks[quotes];
typedef uint64_t (*operation)(uint64_t, uint64_t);

static int measure(const char *name, operation fn, uint64_t expected) {
    uint64_t sum = 0;
    clock_t start = clock();
    for (unsigned pass = 0; pass < passes; ++pass)
        for (unsigned i = 0; i < quotes; ++i)
            sum += fn(bids[i], asks[i]);
    clock_t end = clock();
    if (sum != expected * passes || start == (clock_t)-1 || end <= start) {
        fprintf(stderr, "%s: checksum or timer failure\n", name);
        return 1;
    }
    const double ns = (double)(end - start) * 1e9 / CLOCKS_PER_SEC;
    printf("%s: %d calls, %.2f CPU ns/call, checksum=%" PRIu64 "\n",
           name, quotes * passes, ns / (quotes * passes), sum);
    return 0;
}

int main(void) {
    uint64_t spreads = 0, midpoints = 0;
    for (unsigned i = 0; i < quotes; ++i) {
        bids[i] = (UINT64_C(1) << 32) + i * 17;
        asks[i] = bids[i] + 1 + i % 97;
        spreads += asks[i] - bids[i];
        midpoints += (asks[i] + bids[i]) / 2;
    }
    return measure("spread", rattle_spread, spreads) ||
           measure("midpoint", rattle_midpoint, midpoints);
}
