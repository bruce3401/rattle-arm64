// SPDX-License-Identifier: Apache-2.0
// Example host: read quotes at run time and call the linked Rattle function.
#include "spread.h"
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>

static int ticks(const char *s, uint64_t *out) {
    if (*s < '0' || *s > '9') return 0;
    char *end;
    errno = 0;
    uintmax_t n = strtoumax(s, &end, 10);
    if (errno || *end || n > UINT64_MAX) return 0;
    *out = (uint64_t)n;
    return 1;
}

int main(int argc, char **argv) {
    uint64_t bid, ask;
    if (argc != 3 || !ticks(argv[1], &bid) || !ticks(argv[2], &ask)) {
        fprintf(stderr, "usage: %s BID_TICKS ASK_TICKS (unsigned decimal integers)\n", argv[0]);
        return 2;
    }
    uint64_t spread = rattle_spread(bid, ask);
    if (!spread) {
        fprintf(stderr, "invalid quote: expected bid < ask\n");
        return 1;
    }
    printf("%" PRIu64 "\n", spread);
    return 0;
}
