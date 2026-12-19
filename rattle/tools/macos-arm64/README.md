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
To run the positive and negative cases, including preservation of an existing output on failure:

```sh
rattle/tools/macos-arm64/smoke.sh
```

## What runs

The input must be a single `fn main() -> u8 { expression }`. Try decimal integer literals such as
`7` or `7u8`, parentheses, `+`, `-` and `*`. Every intermediate result must fit in a byte.
The backend rejects unsupported syntax and contracts instead of silently ignoring them.

1. [The driver](compile.py) passes the file bytes as a list of numbers to a temporary AnTT
   project. It checks imports from source (`--no-cache`) because upstream's executable
   cache identity relies on Linux ELF build IDs.
2. [The backend](src/Lib.antt) uses upstream's [file and body grammar](../../compiler/syntax/specs/Grammar.antt)
   and [literal decoding](../../compiler/syntax/specs/Literals.antt). It lowers the supported
   syntax tree directly to ARM64 instructions, leaving the return value in `w0`.
3. Apple Clang assembles and links `_main` for `arm64`. The driver replaces the requested
   output only after the link succeeds. It never runs the result.

The upstream [reference front end](../../reference/README.md) can also be checked on its own:

```sh
antt/target/release/antt check --no-cache -j 2 rattle/reference/src
```

This checks AnTT definitions, **not** contracts on the input program. The experimental path
does not use MIR, the borrow checker, the standard library, or the x86-64 Linux proof.
The next step is to consume typed MIR rather than syntax. A general port also needs a Darwin
ABI and runtime, a native bootstrap, and a separate correctness argument for the new target.
The existing [Linux path](../../README.md) is unchanged.
