# ferrixd-plugin

AssemblyScript SDK for [ferrixd](https://github.com/ferrixd/ferrixd)
WebAssembly plugins (plugin ABI 5): typed wrappers for all 27 `ferrix` host
imports and a small JSON reader.

```sh
npm install ferrixd-plugin
npx asc assembly/index.ts --runtime incremental --use abort= -O3 -o plugin.wasm
```

Your entry file must re-export `alloc`. The
[demo plugin](https://github.com/ferrixd/ferrixd-plugin-sdk/tree/main/examples/assemblyscript)
shows a complete one, and `ferrix-mockhost` from the
[ferrixd-plugin-sdk](https://github.com/ferrixd/ferrixd-plugin-sdk)
repository tests it without a server.

Licensed under either of [Apache License, Version 2.0](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-APACHE) or
[MIT license](https://github.com/ferrixd/ferrixd-plugin-sdk/blob/main/LICENSE-MIT) at your option.
