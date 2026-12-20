#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compile a small Rattle program for macOS arm64 or inspect its reference MIR."""

import argparse
import json
import platform
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ANTT = ROOT / "antt/target/release/antt"


def evaluate(module, definitions):
    module.write_text("from std.List use [], ◌∷◌\n" + definitions, encoding="utf-8")
    # AnTT's ELF build ID is not available on Darwin. Check imports from source.
    result = subprocess.run(
        ["/usr/bin/arch", "-arm64", ANTT, "nf", "--no-cache", "--whole", module, "value"],
        cwd=module.parent.parent, stdout=subprocess.PIPE, encoding="utf-8",
    )
    if result.returncode:
        sys.stderr.write(result.stdout)
        raise SystemExit("AnTT could not evaluate the requested output")
    return result.stdout


def byte_list(data):
    return "[ " + ", ".join(map(str, data)) + " ]"


def lower(source, work, emit_mir, mode, name):
    # Like reference/stage0, pass source bytes as data, never as AnTT syntax.
    project = {
        "name": "DarwinInput",
        "mounts": {"RattleDarwin": str(HERE), "std": str(ROOT / "antt/lib")},
        "native-extensions": ["nat", "char", "string"],
    }
    if emit_mir:
        # AnTT needs direct mounts to print qualified names in the normal form.
        project["mounts"].update({
            "RattleLanguage": str(ROOT / "rattle/logic/semantics/language"),
            "RattleReference": str(ROOT / "rattle/reference"),
        })
    (work / "antt-project.json").write_text(json.dumps(project), encoding="utf-8")
    module = work / "src/Lib.antt"
    module.parent.mkdir()
    arguments = byte_list(source)
    entry = "inspect" if emit_mir else "compile"
    if name is not None:
        entry += f"_{mode}"
        arguments = f"{byte_list(name.encode('ascii'))} {arguments}"
    if emit_mir:
        # The diagnostic prints the same typed input that compile passes to
        # the emitter. AnTT can normalize a refusal with exit status zero.
        report = evaluate(
            module,
            f"from RattleDarwin use {entry}\n"
            "from RattleDarwin.Reference use Report\n"
            "abbrev pub value : Report\n"
            f"value = {entry} {arguments}\n",
        )
        if report.startswith("RattleReference.Prelude.Actions.refused "):
            raise SystemExit(f"Rattle: error: reference MIR unavailable: {report[:300]}")
        if not report.startswith("RattleReference.Prelude.Actions.accepted "):
            raise SystemExit(f"Unexpected AnTT output: {report[:300]}")
        return report

    result = evaluate(
        module,
        "from Prim.Native.String use String\n"
        f"from RattleDarwin use {entry}\n"
        "abbrev pub value : String\n"
        f"value = {entry} {arguments}\n",
    )
    try:
        value = json.loads(result)
    except ValueError:
        raise SystemExit(f"Unexpected AnTT output: {result[:300]}") from None
    if not isinstance(value, str) or not value.startswith("ok:"):
        raise SystemExit(f"Rattle: {value}")

    body = value[3:].replace("|", "\n")
    symbol = "_main" if name is None else f"_rattle_{name}"
    # Darwin returns a pair of u64s in x0/x1. A legacy scalar caller only
    # observes x0, so the two entry points can share the same instructions.
    labels = [symbol]
    if mode == "leaf" and name is not None:
        labels.append(f"_checked_rattle_{name}")
    exports = "\n".join(f".globl {label}" for label in labels)
    entry_points = "\n".join(f"{label}:" for label in labels)
    return f".text\n{exports}\n.p2align 2\n{entry_points}\n{body}\nret\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    target = parser.add_mutually_exclusive_group()
    target.add_argument("--leaf", metavar="NAME",
                        help="build a u64 object exporting rattle_NAME and checked_rattle_NAME")
    target.add_argument("--dot", metavar="NAME",
                        help="reduce a typed i8 × u8 product to an I8MM dot kernel exporting rattle_NAME")
    output = parser.add_mutually_exclusive_group()
    output.add_argument("-S", "--assembly", action="store_true",
                        help="write assembly instead of an executable or object")
    output.add_argument("--emit-mir", action="store_true",
                        help="dump typed reference MIR instead of emitting ARM64 code")
    parser.add_argument("-o", "--output", required=True, type=Path)
    args = parser.parse_args()
    # This name becomes a Mach-O symbol. AnTT also checks it against the source.
    mode = "dot" if args.dot is not None else "leaf"
    name = args.dot if args.dot is not None else args.leaf
    if name is not None and not (name.isascii() and name.isidentifier()):
        parser.error(f"--{mode} expects an ASCII identifier")
    if (platform.system(), platform.machine()) != ("Darwin", "arm64"):
        parser.error("use a native arm64 Python on macOS")
    if not ANTT.is_file():
        parser.error(f"build AnTT first (see {HERE / 'README.md'})")
    # APFS can resolve differently cased paths to the same file.
    if args.output.exists() and args.output.samefile(args.source):
        parser.error("source and output must be different files")

    # Only replace the old output after all requested stages succeed.
    with TemporaryDirectory(prefix=".rattle-", dir=args.output.absolute().parent) as tmp:
        work = Path(tmp)
        text = lower(args.source.read_bytes(), work, args.emit_mir, mode, name)
        artifact = work / ("main.mir" if args.emit_mir else "main.s")
        artifact.write_text(text, encoding="utf-8")
        if not (args.assembly or args.emit_mir):
            binary = work / ("function.o" if name is not None else "program")
            flags = ["-c"] if name is not None else []
            subprocess.run(["/usr/bin/clang", "-arch", "arm64", *flags, artifact, "-o", binary], check=True)
            artifact = binary
        artifact.replace(args.output)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from None
