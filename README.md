# ferrixd plugin SDK

SDKs for writing [ferrixd](https://github.com/ferrixd/ferrixd) server plugins
in every language that can produce a plain WebAssembly module, plus a mock
host to run and test plugins without a server.

ferrixd runs plugins in the `wasmi` interpreter: `wasm32`, **no WASI**, only
the 29 host functions of the `ferrix` import module (plugin ABI 6). Every SDK
here binds exactly those imports (`spec/abi.json`), and every SDK's demo
plugin passes the same 86-check conformance scenario.

| Language | SDK | Toolchain (tested) | Demo max fuel¹ | Notes |
|----------|-----|--------------------|---------------:|-------|
| Rust | `rust/` (crate `ferrixd-plugin`) | rustc ≥ 1.85, `wasm32-unknown-unknown` | 0.33 M | `hook!` macro, `Json` view, `Reader` for long texts, typed wrappers |
| C | `c/ferrix.h` (single header) | clang ≥ 15 + wasm-ld | 0.67 M | no libc; zero-copy JSON reader |
| C++ | `c/ferrix.hpp` | clang++ (C++17, no exceptions/RTTI) | 0.68 M | header-only wrapper over `ferrix.h` |
| Zig | `zig/ferrix.zig` | Zig 0.17 | 0.75 M | per-call arena allocator |
| Go | `go/` | TinyGo 0.40 (`-target=wasm-unknown -gc=precise`) | 1.67 M | needs `wire-start`, see below |
| AssemblyScript | `assemblyscript/` | AssemblyScript 0.28 | 1.24 M | `runtime: incremental` |
| Nim | `nim/` | Nim 2.2 + `zig cc` | 0.99 M | ARC, own malloc (`ferrix_rt.c`) |
| D | `d/` | LDC 1.41 (`-betterC`) | 0.62 M | |
| Odin | `odin/` | Odin dev-2025-12 | 1.39 M | `freestanding_wasm32` |
| C3 | `c3/` | c3c 0.7.8 | 0.64 M | `--use-stdlib=no` |

¹ Highest fuel any conformance call needed (an 8 KiB message among them).
ferrixd's default budget is 5,000,000 per call.

The demo plugin and what it does is described in
[`examples/README.md`](examples/README.md).

## Installing

Release `.tar.gz`/`.zip` files on the
[releases page](https://github.com/ferrixd/ferrixd-plugin-sdk/releases)
carry each SDK, `ferrix-mockhost` binaries and the prebuilt demo plugins.
Package managers (crates.io and npm from 1.1.0 on):

| Language | Install |
|----------|---------|
| Rust | `cargo add ferrixd-plugin` |
| Go | `go get github.com/ferrixd/ferrixd-plugin-sdk/go@latest` (1.0.0 itself was published as `github.com/JosunLP/ferrixd-plugin-sdk/go`) |
| AssemblyScript | `npm install ferrixd-plugin`, or clone this repository and `npm install path/to/ferrixd-plugin-sdk/assemblyscript` |
| C, C++, Zig, Nim, D, Odin, C3 | copy the SDK directory from a release archive or vendor this repository |
| mock host | `cargo install ferrix-mockhost`, or a binary from the release |

## Quick start

```sh
eval "$(scripts/install-toolchains.sh)"   # Zig, TinyGo, Nim, LDC, Odin, C3, AssemblyScript into .toolchains/
scripts/test-all.sh                       # build every demo plugin, run the conformance scenario
```

`scripts/test-all.sh` skips languages whose compiler is not on `PATH`
(`STRICT=1` turns that into a failure) and also runs
`scripts/check-bindings.py`, which compares every SDK's imports with
`spec/abi.json`. Rust, clang, Go and Node come from the system.

Drop a built `.wasm` into ferrixd's `[plugins].dir`, grant its capabilities
in `[plugins.grants]` and, optionally, describe it with a sidecar manifest
(`demo.wasm` → `demo.plugin.toml`, see ferrixd's `docs/reference/plugin-abi.md`).

## A plugin in each language

Rust:

```rust
use ferrixd_plugin::{self as fx, Verdict};

fx::hook!(ferrix_on_message_v2, |ev| {
    if ev.str("text").contains("darn") {
        fx::set_reason("watch your language");
        return Verdict::Block;
    }
    Verdict::Allow
});
```

C:

```c
#define FERRIX_IMPLEMENTATION
#include "ferrix.h"

FERRIX_HOOK(ferrix_on_message_v2) {
    char text[1024];
    ferrix_json_get_string(ferrix_payload(ptr, len), "text", text, sizeof text);
    if (ferrix_str_find(ferrix_cstr(text), ferrix_cstr("darn")) >= 0) { ferrix_set_reason("watch your language"); return FERRIX_BLOCK; }
    return FERRIX_ALLOW;
}
```

Every other language follows the same shape; the full demo for each lives in
`examples/<language>/`, with its exact build command in `scripts/test-all.sh`.

## Build commands

| Language | Command |
|----------|---------|
| Rust | `cargo build --release --target wasm32-unknown-unknown` (crate-type `cdylib`) |
| C | `clang --target=wasm32 -O2 -nostdlib -mbulk-memory -Wl,--no-entry -Wl,--export-dynamic -Ic -o p.wasm p.c` |
| C++ | `clang++ --target=wasm32 -std=c++17 -O2 -nostdlib -fno-exceptions -fno-rtti -mbulk-memory -Wl,--no-entry -Wl,--export-dynamic -Ic -o p.wasm p.cpp` |
| Zig | `zig build-exe -target wasm32-freestanding -fno-entry -rdynamic -O ReleaseSmall --dep ferrix -Mroot=p.zig -Mferrix=zig/ferrix.zig` |
| Go | `tinygo build -target=wasm-unknown -gc=precise -no-debug -o p.wasm . && ferrix-mockhost wire-start p.wasm` |
| AssemblyScript | `asc assembly/index.ts --runtime incremental --use abort= -O3 -o p.wasm` (re-export `alloc` from `ferrixd-plugin`) |
| Nim | `nim c -o:p.wasm p.nim` with a `config.nims` that includes `nim/ferrix_wasm.nims` |
| D | `ldc2 -mtriple=wasm32-unknown-unknown-wasm -betterC -O -release -L--no-entry -L--export-dynamic -Id/source p.d d/source/ferrix/*.d` |
| Odin | `odin build . -target:freestanding_wasm32 -no-entry-point -o:speed -collection:ferrix=odin` |
| C3 | `c3c compile --target wasm32 --no-entry --use-stdlib=no --link-libc=no -O3 -o p p.c3 c3/ferrix.c3` |

## The mock host

`tools/mockhost` (`ferrix-mockhost`) embeds the same wasmi engine and
configuration as ferrixd (fuel, 16 MiB memory cap, start-section execution)
and implements all 29 host functions with ferrixd's contracts: length
protocol, sanitising, capability gating, four actions per call, traps
discarding a call's effects.

```sh
cargo run --release -p ferrix-mockhost -- inspect build/demo_rust.wasm
cargo run --release -p ferrix-mockhost -- call build/demo_rust.wasm ferrix_on_message_v2 \
  '{"source":"alice","target":"#lobby","text":"!dice"}' --config badword=heck
cargo run --release -p ferrix-mockhost -- conformance build/*.wasm
```

`call` prints the outcome — verdict, replacement text, block reason, queued
actions, refused calls, logs, fuel — as JSON. `--world FILE` loads users,
channels, members and key-value state from JSON; `--grant CAP` limits the
grants (all are granted by default).

## Things every SDK handles for you

- **`alloc` is never freed by the host.** Each SDK reuses one payload buffer
  (grown on demand, capped at 64 KiB–2 MiB depending on the SDK). A payload
  that does not fit gets an out-of-bounds pointer: the host's write fails, the
  event is skipped and the plugin keeps working.
- **Length protocol.** Query imports return the needed length and only write
  when it fits; the SDKs retry with a larger buffer and map `-1` to "absent".
- **Fuel.** wasmi charges fuel per instruction and per structured block, so
  the JSON readers keep their hot loops branch-light and move escape decoding
  out of line. Keep your own per-byte loops simple.
- **Strings.** Payloads and host strings are UTF-8 JSON; every SDK has a
  small JSON reader and a JSON string quoter (`config_get` values, the
  `channel_members` list and `user_info` objects are JSON).

## Language caveats

- **Go (TinyGo)** exports `_initialize` instead of a start function, and
  ferrixd never calls it. `ferrix-mockhost wire-start` adds a start section
  pointing to it (the mock host refuses modules that still need this). Use
  `-gc=precise`: the conservative collector's cycles cost several million fuel.
  Big Go GC cycles are the main fuel risk; keep allocations per call small.
- **Nim** compiles through `zig cc` (`nim/zigcc`) and links the small
  runtime in `nim/ferrix_rt.c` (malloc, memcpy, stdio stubs) instead of WASI
  libc. `writeLine(stderr, …)` goes to `log_at(error, …)`; `quit` traps.
- **AssemblyScript** strings are UTF-16; the SDK converts at the boundary.
- **D** uses `-betterC` (no GC, no druntime); the SDK provides arenas.

## Languages not covered

| Language | Why |
|----------|-----|
| Kotlin/Wasm, Dart, Java (TeaVM-GC), OCaml (wasm_of_ocaml) | emit WasmGC, which wasmi does not run |
| C#/.NET, Java (GraalWasm), Grain, Python, Ruby, JavaScript (Javy) | need WASI or a bundled runtime that imports WASI |
| Swift | possible with Embedded Swift and `wasm32-unknown-none-wasm`; no toolchain was available to test it |
| MoonBit | likely possible (`--target wasm`); no toolchain was available to test it |

## Repository layout

```
spec/abi.json            machine-readable ABI 6 summary
tools/mockhost/          ferrix-mockhost: run, inspect and test plugins
rust/ c/ zig/ go/ assemblyscript/ nim/ d/ odin/ c3/   the SDKs
examples/<language>/     the demo plugin in each language
scripts/                 install-toolchains.sh, test-all.sh, package-sdks.sh, check-bindings.py
```

## Versioning

The SDKs follow semantic versioning and target ferrixd plugin ABI 6
(ferrixd 1.17.0). Which server a plugin needs depends on what it uses:

| The plugin | loads on |
|------------|----------|
| calls `bot_commands` or `bot_workflow` | ferrixd 1.17.0 and later (ABI 6) |
| does not call them | ferrixd 1.4.0 and later (ABI 4); earlier if it only uses what the server has |

A module imports only the host functions it calls, and a server refuses a
module with an import it does not know. Hooks do not matter for this: an older
server never calls `ferrix_on_tagmsg` and `ferrix_on_bot_status` (ABI 5) or
`ferrix_on_bot_command` and `ferrix_on_bot_action` (ABI 6). Declare `abi` in
the manifest as the lowest level the plugin is useful with. See [CHANGELOG.md](CHANGELOG.md) and
[RELEASING.md](RELEASING.md).

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT license ([LICENSE-MIT](LICENSE-MIT))

at your option, like ferrixd. Version 1.0.0 was released under
GPL-3.0-or-later.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in the work by you, as defined in the Apache-2.0
license, shall be dual licensed as above, without any additional terms or
conditions.
