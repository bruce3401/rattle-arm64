// SPDX-License-Identifier: Apache-2.0
#include <inttypes.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

int32_t rattle_dot(const int8_t *weights, const uint8_t *values, uint64_t count);

enum { LIMIT = 65536 };

static int check(const int8_t *w, const uint8_t *x, size_t n) {
    int64_t want = 0;
    for (size_t i = 0; i < n; i++) want += (int64_t)w[i] * x[i];
    int32_t got = rattle_dot(w, x, n);
    if (got == want) return 1;
    fprintf(stderr, "n=%zu: expected %" PRId64 ", got %" PRId32 "\n", n, want, got);
    return 0;
}

int main(void) {
    if (rattle_dot(NULL, NULL, 0) != 0 ||
        rattle_dot(NULL, NULL, LIMIT + 1) != INT32_MIN ||
        rattle_dot(NULL, NULL, UINT64_MAX) != INT32_MIN) return 1;

    // Put the end of each buffer against an inaccessible page. Even a one-byte
    // overread on a short tail must fail, whether it affects the sum or not.
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) return 1;
    size_t span = ((LIMIT + page - 1) / page + 1) * page;
    uint8_t *p = mmap(NULL, 2 * span, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p == MAP_FAILED || mprotect(p + span - page, page, PROT_NONE) ||
        mprotect(p + 2 * span - page, page, PROT_NONE)) {
        perror("allocate guarded buffers");
        return 1;
    }
    int8_t *w = (int8_t *)(p + span - page - LIMIT);
    uint8_t *x = p + 2 * span - page - LIMIT;
    for (int i = 0; i < LIMIT; ++i) {
        w[i] = (i * 197 + 13) % 256 - 128;
        x[i] = (i * 37 + i / 256 + 31) % 256;
    }
    for (size_t n = 1; n <= 256; ++n)
        if (!check(w + LIMIT - n, x + LIMIT - n, n)) return 1;
    if (!check(w + 1, x + 1, LIMIT - 1) || !check(w, x, LIMIT)) return 1;
    for (int i = 0; i < LIMIT; ++i) { w[i] = -128; x[i] = 255; }
    if (!check(w, x, LIMIT)) return 1;
    for (int i = 0; i < LIMIT; ++i) w[i] = 127;
    if (!check(w, x, LIMIT)) return 1;
    if (munmap(p, 2 * span)) return 1;
    puts("dot: guarded tails, signedness, 65536-byte extremes and invalid lengths passed");
    return 0;
}
