# ferrix-mockhost

A test host for [ferrixd](https://github.com/ferrixd/ferrixd) WebAssembly
plugins. It loads a module with the same wasmi engine and limits as ferrixd
(fuel, 16 MiB memory cap, start-section execution), implements all 27
`ferrix` host functions with ferrixd's contracts, and records what a plugin
did instead of doing it.

```sh
ferrix-mockhost inspect plugin.wasm
ferrix-mockhost call plugin.wasm ferrix_on_message_v2 '{"source":"alice","target":"#lobby","text":"hi"}'
ferrix-mockhost conformance demo.wasm
ferrix-mockhost wire-start tinygo-plugin.wasm
```

See the [ferrixd-plugin-sdk](https://github.com/ferrixd/ferrixd-plugin-sdk)
repository for the SDKs and the documentation of every command.

Licensed under either of [Apache License, Version 2.0](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-APACHE) or
[MIT license](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-MIT) at your option.
