// SPDX-License-Identifier: Apache-2.0
#include "../scalar.h"
#include <inttypes.h>
#include <stdio.h>

uint64_t rattle_guarded(uint64_t);
rattle_u64_result checked_rattle_guarded(uint64_t);
uint64_t rattle_chain(uint64_t);
rattle_u64_result checked_rattle_chain(uint64_t);
uint64_t rattle_scale(uint64_t, uint64_t, uint64_t);
rattle_u64_result checked_rattle_scale(uint64_t, uint64_t, uint64_t);
uint64_t rattle_tagged(uint64_t, uint64_t, uint64_t, uint64_t,
                       uint64_t, uint64_t, uint64_t, uint64_t);
rattle_u64_result checked_rattle_tagged(uint64_t, uint64_t, uint64_t, uint64_t,
                                        uint64_t, uint64_t, uint64_t, uint64_t);

// Only evaluate the reference expression when all its operations are valid.
#define CHECK(name, valid, expression, ...) do { \
    uint64_t ok = (valid); \
    uint64_t want = ok ? (expression) : 0; \
    uint64_t plain = rattle_##name(__VA_ARGS__); \
    rattle_u64_result got = checked_rattle_##name(__VA_ARGS__); \
    if (plain != want || got.value != want || got.ok != ok) { \
        const uint64_t args[] = {__VA_ARGS__}; \
        fprintf(stderr, "%s(", #name); \
        for (size_t n = 0; n < sizeof args / sizeof args[0]; ++n) \
            fprintf(stderr, "%s%" PRIu64, n ? ", " : "", args[n]); \
        fprintf(stderr, "): expected { %" PRIu64 ", %" PRIu64 " }, got %" PRIu64 \
                " and { %" PRIu64 ", %" PRIu64 " }\n", want, ok, plain, got.value, got.ok); \
        return 1; \
    } \
    ++cases; \
} while (0)

int main(void) {
    size_t cases = 0;
    CHECK(chain, 1, 0, 0);
    // Overflow at each addition in turn, then succeed exactly at UINT64_MAX.
    for (uint64_t gap = 0; gap <= 20; ++gap) {
        uint64_t x = UINT64_MAX - gap;
        CHECK(chain, gap == 20, (x + 20) % 20 + x % 7, x);
    }

    const uint64_t limit = UINT64_MAX - UINT64_C(0x0123456789abcdef);
    const uint64_t inputs[] = {
        0, 1, 2, 3, 10000, 10007, UINT32_MAX, UINT64_C(1) << 32,
        INT64_MAX, UINT64_C(1) << 63, limit, limit + 1,
        UINT64_MAX - 123456, UINT64_MAX - 123455, UINT64_MAX - 1, UINT64_MAX
    };
    const size_t count = sizeof inputs / sizeof inputs[0];
    for (size_t i = 0; i < count; ++i) {
        uint64_t x = inputs[i];
        CHECK(guarded, x <= limit, UINT64_MAX - x, x);
        for (size_t j = 0; j < count; ++j) {
            uint64_t y = inputs[j];
            CHECK(midpoint, x <= y, x + (y - x) / 2, x, y);
            CHECK(tagged, y && x % y <= UINT64_MAX - 123456, x % y + 123456,
                  x, 1, 2, 3, 4, 5, 6, y);
            for (size_t k = 0; k < count; ++k) {
                uint64_t z = inputs[k];
                // Even UINT64_MAX * 2 / 2 must fail at the product.
                CHECK(scale, z && (!y || x <= UINT64_MAX / y), x * y / z, x, y, z);
            }
        }
    }
    printf("%zu scalar cases passed for both plain and checked exports\n", cases);
    return 0;
}
