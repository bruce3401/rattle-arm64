# Rattle on Apple Silicon

This experiment turns a single `.rt` file into a native **arm64 Mach-O** executable or object on macOS.
It runs AnTT locally and uses Apple's assembler and linker. It needs neither Rosetta nor a
Linux VM. It does **not** build the self-hosted `rattle` compiler or verify the executable.
Use only trusted local examples.

## Try it

From the repository root on an Apple Silicon Mac, with Xcode Command Line Tools and
Rust installed via rustup, build the native AnTT evaluator. The commands below use
Rust 1.99.1 without changing the default toolchain or the upstream nightly pin.

```sh
rustup toolchain install 1.99.1 --profile minimal  # if not already installed
(
  cd antt && cargo +1.99.1 build --locked --release -p antt \
    --config profile.release.lto=false --config profile.release.codegen-units=16
)
file antt/target/release/antt
```

Compile [the example](example.rt), inspect its architecture, then run it:

```sh
tools=rattle/tools/macos-arm64
mkdir -p rattle/build
/usr/bin/python3 "$tools/compile.py" "$tools/example.rt" -o rattle/build/answer
file rattle/build/answer                 # Mach-O 64-bit executable arm64
rc=0
rattle/build/answer || rc=$?
echo "$rc"                             # 42
```

The example returns `(10 - 3) * (2 + 4)` as its **exit status**. It doesn't print to stdout.

## Call a leaf from C

Use `--leaf NAME` to compile one `pub fn` into a relocatable object. The name must be an
ASCII identifier matching the source. The function takes **one to eight `u64` arguments**
and returns `u64`. It can use immutable `let name: u64 = expression;` bindings and a final
expression. Names must be distinct. Use decimal integers with an optional `u64` suffix,
parentheses and `+`, `-`, `*`, `/`, `%`. Division rounds down. No casts, attributes,
contracts, calls, branches, loops, other items or implicit local types are accepted.

Each `--leaf` object exports two C entry points at the same address:

| Call | Success | Arithmetic error |
|---|---|---|
| `uint64_t rattle_NAME(...)` | Value | `0` (ambiguous) |
| `rattle_u64_result checked_rattle_NAME(...)` | `{value, 1}` | `{0, 0}` |

Prefer the checked call when zero is a valid result. [scalar.h](scalar.h) defines the return
type as two `uint64_t` fields, `value` then `ok`. Darwin arm64 uses `x0`–`x7` for inputs and
`x0`/`x1` for this pair. Overflow, underflow and division or remainder by zero fail the
entire call, even in an intermediate or unused initializer. This is a runtime ABI policy,
not a proof of a Rattle contract. The C prototype must match the source arity.

The emitter keeps arguments in their original registers and propagates copies without
emitting loads. The first five arithmetic results use `x8`–`x12`; later results get
eight-byte stack slots. It does not reuse slots yet. The 4,080-byte frame limit allows
at most 515 arithmetic operations per leaf. Larger MIR bodies fail rather than truncate.

[spread.rt](spread.rt) computes `ask - bid` on **runtime** inputs expressed in the same
integer tick units. Build once, then pass new prices without recompiling:

```sh
tools=rattle/tools/macos-arm64
mkdir -p rattle/build
/usr/bin/python3 "$tools/compile.py" --leaf spread "$tools/spread.rt" -o rattle/build/spread.o
/usr/bin/python3 "$tools/compile.py" --leaf midpoint "$tools/midpoint.rt" -o rattle/build/midpoint.o
/usr/bin/clang -arch arm64 "$tools/spread.c" rattle/build/spread.o -o rattle/build/spread
rattle/build/spread 10000 10007            # prints 7
rattle/build/spread 0 18446744073709551615 # prints 18446744073709551615
```

Include [spread.h](spread.h) and link `spread.o` to call `rattle_spread(bid, ask)`.
For this example a quote must have `bid < ask`. The [caller](spread.c) rejects a zero
spread (exit 1) and malformed or out-of-range numbers (exit 2). The **arithmetic** check
is separate: `checked_rattle_spread(5, 5)` succeeds with `{0, 1}`; reversing a positive
spread underflows and returns `{0, 0}`.

[midpoint.rt](midpoint.rt) uses `bid + (ask - bid) / 2` instead of `(bid + ask) / 2` so
that it can average two values near `UINT64_MAX`. With `midpoint.o` linked:

```c
#include "scalar.h"

int main(void) {
    rattle_u64_result price = checked_rattle_midpoint(10000, 10007);
    return !(price.ok && price.value == 10003);
}
```

Combine `--leaf spread` with `-S` for assembly or `--emit-mir` for the typed function.
The same flags work for other leaf names. Neither pricing formula is built into the compiler.

## INT8 dot product

`--dot NAME` takes a **scalar** product like [dot.rt](dot.rt) and exports its **sum over two buffers**.
The reduction is requested by the flag: this does not compile arbitrary Rattle loops or slices.
The [recognizer](src/Dot.antt) checks the named function and its typed MIR, including widening
`i8` and `u8` to `i32`, multiplying them and returning the product. The [NEON emitter](src/Neon.antt)
uses four independent accumulators per 64 bytes, then 16-byte vectors and a scalar tail.
`USDOT` takes the **unsigned** vector first, the reverse of the buffer order at the call site.

```sh
tools=rattle/tools/macos-arm64
mkdir -p rattle/build
/usr/bin/python3 "$tools/compile.py" --dot dot "$tools/dot.rt" -o rattle/build/dot.o
/usr/bin/python3 "$tools/compile.py" --dot dot -S "$tools/dot.rt" -o rattle/build/dot.s
"$tools/dot-smoke.sh"
```

The generated C ABI is `int32_t rattle_dot(const int8_t *weights, const uint8_t *values, uint64_t count)`.
**Check `FEAT_I8MM` before calling** (`sysctl -n hw.optional.arm.FEAT_I8MM` must return `1`).
NEON alone is not sufficient. For `1..65536` elements inclusive, both pointers must be readable
for `count` bytes; no alignment or padding is needed. Zero length returns 0, and larger-than-limit
counts return `INT32_MIN`, both without loading either buffer. The sum of absolute products is at
most `65536 × 128 × 255 < 2³¹`, so the error value cannot be a valid sum. These are tested ABI
conditions, not verified contracts. `--emit-mir` shows the scalar function, not the reduction loop.

[dot-smoke.sh](dot-smoke.sh) checks compilation and rejection cases, and on I8MM hardware compares
the object to a 64-bit C sum with guard pages immediately after the input buffers.

## Trace a color from source to machine code

[rgb332.rt](rgb332.rt) packs three pre-quantized color channels into one byte. Red and green
get three bits each and blue gets two: `101 010 11` is `0xAB` (171). Change the channel
values in the source to try another color; keep red and green in `0..=7` and blue in `0..=3`.

```sh
tools=rattle/tools/macos-arm64
mkdir -p rattle/build
/usr/bin/python3 "$tools/compile.py" -S "$tools/rgb332.rt" -o rattle/build/rgb332.s
cat rattle/build/rgb332.s
/usr/bin/clang -arch arm64 rattle/build/rgb332.s -o rattle/build/rgb332
rc=0
rattle/build/rgb332 || rc=$?
printf 'RGB332: 0x%02X\n' "$rc"   # RGB332: 0xAB
```

To inspect the typed MIR that the ARM64 emitter consumes, stop after the reference front end:

```sh
/usr/bin/python3 "$tools/compile.py" --emit-mir "$tools/rgb332.rt" -o rattle/build/rgb332.mir
```

`--emit-mir` writes the AnTT normal form of the accepted function. This dump is for
inspection, not a stable interchange format. Native compilation uses the typed `Function`
value directly in AnTT; it never reparses the dump. A successful dump does not guarantee
the ARM64 backend can lower every operation in it.

## Test and measure

Run all macOS checks from the repository root:

```sh
rattle/tools/macos-arm64/check.sh
```

The runner checks the AnTT sources, then runs `smoke.sh` (direct MIR tests, byte programs
and assembly round trip), `leaf-smoke.sh` (legacy spread ABI and bad inputs),
`scalar-smoke.sh` (checked arithmetic against C) and `dot-smoke.sh` (specialized reduction).
Only execution of the dot kernel is skipped on machines without I8MM.

For an optional local baseline, build `spread.o` and `midpoint.o` as above, then run:

```sh
/usr/bin/clang -arch arm64 -O3 rattle/tools/macos-arm64/tests/bench.c \
    rattle/build/spread.o rattle/build/midpoint.o -o rattle/build/bench
rattle/build/bench
```

The baseline reports process CPU time per call over fixed inputs, including the C loop and
loads but excluding compilation. It checks result sums. Compare repeated runs on the same
machine; this is not an end-to-end trading benchmark.

## The `main` subset

The input must be a single `fn main() -> u8` with zero to eight immutable local declarations
and a final expression without a semicolon. Use `let name: u8 = expression;` with a distinct
name for each binding. Initializers can reference earlier locals. Shadowing is not supported.

Expressions support decimal integers (`7` or `7u8`), local names, parentheses, `+`, `-` and `*`.
Every intermediate result must fit in a byte, even in an unused initializer. The source check
rejects overflow, underflow, unsupported syntax and contracts before code generation.

## From source to ARM64

1. [The driver](compile.py) passes the file bytes as a list of numbers to a temporary AnTT
   project. It checks imports from source (`--no-cache`) because upstream's executable
   cache identity relies on Linux ELF build IDs.
2. [The source check](src/Lib.antt) uses upstream's [grammar](../../compiler/syntax/specs/Grammar.antt)
   to restrict input to the selected subset. For `main` it checks each intermediate value;
   for [leaves](src/Scalar.antt) and [dot products](src/Dot.antt) it checks the name,
   signature and expression shape. No path generates instructions from source expressions alone.
3. [The reference front end](src/Reference.antt) compiles the original bytes with an empty
   `core` crate and no system calls. Both object modes use `compile_crate` and require exactly
   one function definition instead of looking up `main`. The reference
   [still selects x86-64](../../reference/src/Program/Linking.antt). The supported subsets
   use scalar integers, not Linux syscalls or target-specific object layouts.
4. [The ARM64 emitter](src/Machine.antt) walks MIR statements and operands. In `main` it handles
   byte constants, copies, strict arithmetic, scoped loads and stores, blocks, exits and
   returns. It reserves one byte per MIR local in a 16-byte-aligned stack frame (at most
   4,080 bytes). A storage pointer can only refer directly to its scoped byte; its slot
   holds that byte, not a machine pointer. The return value goes in `w0`. For leaves the
   emitter follows typed MIR operands and emits checked unsigned arithmetic.
   If lowering fails, the build stops; there is no syntax-based fallback.
   [Direct MIR tests](tests/src/Lib.antt) exercise both control flow and unsupported operations
   that cannot be expressed through the restricted source language.
5. Apple Clang links `_main` by default or assembles a `--leaf` or `--dot` object without linking.
   `-S` stops at assembly.
   The driver replaces the requested output only on success. It never runs the result.

The upstream [reference front end](../../reference/README.md) can also be checked on its own:

```sh
antt/target/release/antt check --no-cache -j 2 rattle/reference/src
```

This checks AnTT definitions, **not** contracts on the input program. The native code path
does not use the borrow checker, the standard library, or the x86-64 Linux proof.
Calls, conditionals and loops in Rattle source are not supported yet. A general port also needs a
Darwin ABI and runtime, a native bootstrap, and a correctness argument for the new target.
The existing [Linux path](../../README.md) is unchanged.

Near-term work: extend the scalar subset to comparisons and branches, then measure register
allocation and spilling against the same native workloads. General SIMD lowering and a
Darwin target model are separate from the current specialized dot kernel.
