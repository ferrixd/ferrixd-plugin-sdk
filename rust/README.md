# ferrixd-plugin

Rust SDK for [ferrixd](https://github.com/ferrixd/ferrixd) WebAssembly
plugins (plugin ABI 6): typed wrappers for all 29 `ferrix` host imports, a
small allocation-light JSON reader, and the `hook!` macro that exports a hook.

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

`hook!` makes a tree (`Json`) of the event. For long texts, such as the answer
to an HTTP request, `hook_raw!` with `json::Reader` takes far less of the five
million instructions that a call may have: it goes through the text once and
copies only the fields you ask for.

Build with `crate-type = ["cdylib"]` for `wasm32-unknown-unknown`:

```sh
cargo build --release --target wasm32-unknown-unknown
```

Test the result with `ferrix-mockhost` (`cargo install ferrix-mockhost`).
SDKs for nine other languages, the ABI summary and the full demo plugin are
in the [ferrixd-plugin-sdk](https://github.com/ferrixd/ferrixd-plugin-sdk)
repository.

Licensed under either of [Apache License, Version 2.0](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-APACHE) or
[MIT license](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-MIT) at your option.
