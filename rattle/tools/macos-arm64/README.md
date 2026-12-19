# Rattle on Apple Silicon

This experiment turns a single `.rt` file into a native **arm64 Mach-O** executable on macOS.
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

For comparison, ask the **upstream reference front end** to produce typed MIR for the same file:

```sh
/usr/bin/python3 "$tools/compile.py" --emit-mir "$tools/rgb332.rt" -o rattle/build/rgb332.mir
```

`--emit-mir` first checks the supported subset, then independently runs the
[reference compiler](src/Reference.antt) with an empty `core` crate and no system calls.
It writes the AnTT normal form of the accepted `main` function. This is a diagnostic dump,
not a stable interchange format. The reference still uses upstream's x86-64 target model.
**The ARM64 emitter does not read this dump.**

Run the native tests, assembly round trip, reference check and rejection cases with:

```sh
rattle/tools/macos-arm64/smoke.sh
```

## What runs

The input must be a single `fn main() -> u8` with zero to eight immutable local declarations
and a final expression without a semicolon. Use `let name: u8 = expression;` with a distinct
name for each binding. Initializers can reference earlier locals. The emitter keeps these
values in registers `w8` through `w15`; it does not implement spills or shadowing.

Expressions support decimal integers (`7` or `7u8`), local names, parentheses, `+`, `-` and `*`.
Every intermediate result must fit in a byte, even in an unused initializer. The emitter checks
this at compile time. Unsupported syntax and contracts are rejected, not silently ignored.

1. [The driver](compile.py) passes the file bytes as a list of numbers to a temporary AnTT
   project. It checks imports from source (`--no-cache`) because upstream's executable
   cache identity relies on Linux ELF build IDs.
2. [The backend](src/Lib.antt) uses upstream's [file and body grammar](../../compiler/syntax/specs/Grammar.antt)
   and [literal decoding](../../compiler/syntax/specs/Literals.antt). It lowers the supported
   syntax tree directly to ARM64 instructions, leaving the return value in `w0`.
3. By default, Apple Clang assembles and links `_main` for `arm64`. `-S` stops at assembly.
   The driver replaces the requested output only on success. It never runs the result.

The upstream [reference front end](../../reference/README.md) can also be checked on its own:

```sh
antt/target/release/antt check --no-cache -j 2 rattle/reference/src
```

This checks AnTT definitions, **not** contracts on the input program. The native code path
does not use the borrow checker, the standard library, or the x86-64 Linux proof.
The next step is to lower typed MIR rather than syntax. A general port also needs a Darwin
ABI and runtime, a native bootstrap, and a separate correctness argument for the new target.
The existing [Linux path](../../README.md) is unchanged.
