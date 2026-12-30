# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.0] — 2026-12-30

The Rust SDK takes fewer of the instructions (*fuel*) that ferrixd gives a hook
call, so plugins can work with longer texts. Plugins only have to be built
again. The plugin ABI is still 6, and the SDKs for the other languages did not
change.

### Added

- Rust: **`json::Reader`** goes through a JSON text once and copies only what
  you ask for, instead of making a tree of everything. Meant for long texts,
  such as answers to HTTP requests, together with `hook_raw!`.
  `max_escapes` limits what a text from outside can cost.

### Changed

- Rust: writing JSON (`json::quote`, `json::push_string`, `Json::to_json`), and
  with it `bot_say`, `bot_reply`, `bot_send` and `http_request`, takes about a
  fourteenth of the fuel for ordinary text: 30 instead of 440 for each
  character that the bot says.
- Rust: `payload_text` and `hook_raw!` take about 8 instead of 196 for each
  character, and so do `config`, `kv_get_string` and the queries.
- Rust: `Json::parse` takes about a tenth less.

### Fixed

- Rust: `Json::parse` refuses an escape with a sign, such as `\u+123`.

## [1.3.0] — 2026-12-29

Support for plugin ABI 6, which ferrixd 1.17.0 introduces: bots with commands,
and with work that people can follow and stop. Plugins built with an earlier
1.x keep working and need no change.

### Added

- **The two host functions and two hooks of ABI 6**, in the specification, the
  SDK, the mock host and the demo plugin of every language.
  - `bot_commands` describes the commands of the plugin's bot, and
    `ferrix_on_bot_command` runs when somebody uses one.
  - `bot_workflow` reports the progress of the bot's work, and
    `ferrix_on_bot_action` runs when somebody cancels it or decides about it.
- **More fields for `bot_say`**: `channel_context`, `workflow` and `failed`.
  They are optional everywhere, so existing calls compile as before. In Rust
  they are on the new `BotReply` with `bot_reply()`, in C on
  `ferrix_bot_message` with `ferrix_bot_reply()`, in C++ on `bot_reply()`.
- C++ `Text::json_string()` and Zig `quote()` write a value as a JSON string.
- The conformance scenario has 15 more checks (86 in all).

### Changed

- `ferrix-mockhost` reports ABI 6 to `ferrix_on_load` and in `--version`, and
  the ABI constant of every SDK is 6.
- The demo plugins call the new functions, so they need ferrixd 1.17.0. The
  demo plugins of 1.2.0 run on older servers.
- Go: `ferrix.BotMessage` has more fields. A literal without field names
  (`BotMessage{"#x", "hi", …}`) has to name them now.

### Fixed

- `ferrix-mockhost` reads no more than the first 8000 bytes of a `bot_say`
  request, as ferrixd does, so JSON that is cut there is refused. It read up to
  16000.

### Compatibility

- A plugin that calls `bot_commands` or `bot_workflow` needs ferrixd 1.17.0.
  Any other plugin built with this version still loads on ferrixd 1.4.0 and
  later, and servers before 1.17.0 never call the two new hooks.

## [1.2.0] — 2026-12-24

Support for plugin ABI 5, which ferrixd 1.16.0 introduces. Plugins built with
1.0 or 1.1 keep working and need no change.

### Added

- **The two hooks of ABI 5**, in the specification, the mock host and the demo
  plugin of every language. ABI 5 has no new host functions.
  - `ferrix_on_tagmsg` sees messages that consist of tags only, such as
    reactions, and can block them. Its `tags` object holds them by name, with
    `null` for a tag without a value.
  - `ferrix_on_bot_status` tells a plugin that its bot came up or was
    disconnected, and why.
- The conformance scenario has 18 more checks for them (71 in all).
- `scripts/check-bindings.py` also compares the hooks and the ABI level (the
  constants and the descriptions) of the mock host and the SDKs with `spec/abi.json`, which now lists the
  ferrixd version that introduced each level.

### Changed

- `ferrix-mockhost` reports ABI 5 to `ferrix_on_load` and in `--version`, and
  the ABI constant of every SDK is 5.

### Compatibility

- A plugin built with this version loads on ferrixd 1.4.0 and later. Servers
  before 1.16.0 never call the two new hooks. Declare `abi = 5` in the
  [manifest](https://ferrixd.github.io/ferrixd/reference/plugin-abi) only if
  the plugin is useless without them, as an older server then refuses it.

### Security

- The actions in the workflows that build and publish the SDK are pinned to
  commits, and Dependabot proposes updates (#5).

## [1.1.0] — 2026-12-23

### Added

- **Releases can publish to crates.io** (`ferrixd-plugin`, `ferrix-mockhost`)
  **and npm** (`ferrixd-plugin`) by themselves. Each registry is switched on
  with a repository variable; see [RELEASING.md](RELEASING.md).

### Changed

- **The license is now MIT OR Apache-2.0**, as ferrixd's, instead of
  GPL-3.0-or-later. A plugin built with the SDK can be given to others under
  terms of your choice. 1.0.0 stays under the license it was released with.
- The project moved to the `ferrixd` GitHub organization. The Go module path
  is now `github.com/ferrixd/ferrixd-plugin-sdk/go`; the `go/v1.0.0` tag still
  declares the old path `github.com/JosunLP/ferrixd-plugin-sdk/go`, so the new
  path resolves from this release on.

## [1.0.0] — 2026-12-14

The first release: plugin SDKs for ferrixd's plugin ABI 4 in ten languages,
a mock host to run and test plugins without a server, and a conformance
scenario that every SDK's demo plugin passes.

### Added

- **SDKs** for Rust (`ferrixd-plugin` crate), C (`c/ferrix.h`), C++
  (`c/ferrix.hpp`), Zig, Go (TinyGo), AssemblyScript (`ferrixd-plugin`
  package), Nim, D (LDC, betterC), Odin and C3. Each binds all 27 `ferrix`
  host imports, provides a JSON reader and quoter tuned for wasmi's fuel
  model, typed wrappers (including the length protocol of query imports)
  and a way to export hooks.
- **`ferrix-mockhost`**, a test host with ferrixd's engine configuration and
  host-function contracts: `inspect`, `call`, `conformance`, `wire-start`
  (adds a start section to TinyGo modules that export `_initialize`) and
  `--version`.
- **`spec/abi.json`**, a machine-readable summary of plugin ABI 4, and
  `scripts/check-bindings.py`, which checks every SDK against it.
- **The demo plugin** in every language (`examples/`), and a 53-check
  conformance scenario covering hooks, host queries, actions, the bot
  pseudo-client, escaped and large payloads, fuel and memory growth.
- **Scripts and CI**: `scripts/install-toolchains.sh`,
  `scripts/test-all.sh`, `scripts/package-sdks.sh`, a CI workflow (rustfmt,
  clippy, every SDK built and tested) and a release workflow that attaches
  `ferrix-mockhost` binaries for four platforms, SDK archives, the demo
  plugins and `SHA256SUMS` to a GitHub release.

### Compatibility

- Targets ferrixd plugin ABI 4, which ferrixd has provided since 1.4.0;
  written and tested against the ABI reference of ferrixd 1.8.0.

[Unreleased]: https://github.com/ferrixd/ferrixd-plugin-sdk/compare/v1.4.0...HEAD
[1.4.0]: https://github.com/ferrixd/ferrixd-plugin-sdk/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/ferrixd/ferrixd-plugin-sdk/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/ferrixd/ferrixd-plugin-sdk/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/ferrixd/ferrixd-plugin-sdk/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/ferrixd/ferrixd-plugin-sdk/releases/tag/v1.0.0
