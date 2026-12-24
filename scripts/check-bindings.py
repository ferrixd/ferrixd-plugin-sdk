#!/usr/bin/env python3
"""Check that every SDK matches spec/abi.json.

Each SDK declares the raw `ferrix` imports in its own syntax; this finds the
declared import names per language and reports missing or unknown ones, so a
new host function cannot be added to the spec without reaching every SDK.
It also compares the hooks that ferrix-mockhost knows, and the ABI level that
the mock host and the SDKs name.
Run from anywhere: python3 scripts/check-bindings.py
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = json.loads((ROOT / "spec/abi.json").read_text())
WANTED = set(SPEC["imports"])

# language: (file, regex capturing the import name)
SDKS = {
    "rust": ("rust/src/lib.rs", r"pub fn (\w+)\("),  # inside `mod raw` (checked below)
    "c": ("c/ferrix.h", r"^FERRIX_IMPORT\((\w+)\)"),
    "zig": ("zig/ferrix.zig", r'extern "ferrix" fn (\w+)\('),
    "go": ("go/ferrix/raw.go", r"//go:wasmimport ferrix (\w+)"),
    "assemblyscript": ("assemblyscript/assembly/raw.ts", r'@external\("ferrix", "(\w+)"\)'),
    "nim": ("nim/ferrix.nim", r'import_name\(\\"(\w+)\\"\)'),
    "d": ("d/source/ferrix/raw.d", r'"wasm-import-name", "(\w+)"'),
    "odin": ("odin/ferrix/ferrix.odin", r'@\(link_name="(\w+)"\) raw_'),
    "c3": ("c3/ferrix.c3", r'@wasm\("ferrix", "(\w+)"\)'),
    "mockhost": ("tools/mockhost/src/lib.rs", r'^\s*\("(\w+)", (?:None|Some)'),
}


# file: regex capturing the ABI level: the constant that plugins read
CONSTANTS = {
    "tools/mockhost/src/lib.rs": r"ABI_VERSION: u32 = (\d+);",
    "rust/src/lib.rs": r"^pub const ABI: u32 = (\d+);",
    "c/ferrix.h": r"^#define FERRIX_ABI (\d+)",
    "zig/ferrix.zig": r"^pub const abi = (\d+);",
    "go/ferrix/ferrix.go": r"^const ABI = (\d+)",
    "assemblyscript/assembly/index.ts": r"^export const ABI: i32 = (\d+);",
    "nim/ferrix.nim": r"^const abi\* = (\d+)",
    "d/source/ferrix/package.d": r"^enum int ABI = (\d+);",
    "odin/ferrix/ferrix.odin": r"^ABI :: (\d+)",
    "c3/ferrix.c3": r"^const int ABI = (\d+);",
}
# ... and what the descriptions say
DESCRIPTIONS = {
    **{
        path: r"ferrixd WASM plugins \(ABI (\d+)\)"
        for path in (
            "rust/Cargo.toml",
            "c/ferrix.h",
            "zig/ferrix.zig",
            "go/ferrix/ferrix.go",
            "assemblyscript/package.json",
            "nim/ferrix.nim",
            "d/source/ferrix/package.d",
            "odin/ferrix/ferrix.odin",
            "c3/ferrix.c3",
        )
    },
}


def declared(lang, text, pattern):
    if lang == "rust":
        # only the wasm32 `extern` block of `mod raw`
        block = text.split('#[link(wasm_import_module = "ferrix")]', 1)[1].split("\n}\n", 1)[0]
        return set(re.findall(pattern, block))
    return set(re.findall(pattern, text, re.MULTILINE))


def main():
    ok = True
    for lang, (path, pattern) in SDKS.items():
        names = declared(lang, (ROOT / path).read_text(), pattern)
        missing, extra = sorted(WANTED - names), sorted(names - WANTED)
        status = "ok" if not missing and not extra else "MISMATCH"
        print(f"{lang:15} {len(names):2}/{len(WANTED)} {status}")
        if missing:
            print(f"  missing: {', '.join(missing)}")
        if extra:
            print(f"  not in spec: {', '.join(extra)}")
        ok &= not missing and not extra

    text = (ROOT / "tools/mockhost/src/lib.rs").read_text()
    known = {(name, observe == "true") for name, observe in re.findall(r'^    \("(ferrix_on_\w+)", (true|false)\),', text, re.MULTILINE)}
    wanted = {(name, kind == "observe") for kind in ("veto", "observe") for name in SPEC["hooks"][kind]}
    print(f"{'hooks':15} {len(known):2}/{len(wanted)} {'ok' if known == wanted else 'MISMATCH'}")
    for name, _ in sorted(known ^ wanted):
        print(f"  differs: {name}")
    ok &= known == wanted

    for path, pattern in (*CONSTANTS.items(), *DESCRIPTIONS.items()):
        found = re.search(pattern, (ROOT / path).read_text(), re.MULTILINE)
        if not found or int(found[1]) != SPEC["abi"]:
            print(f"{path}: names ABI {found[1] if found else '?'}, not {SPEC['abi']}")
            ok = False
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
