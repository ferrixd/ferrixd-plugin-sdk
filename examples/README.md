# The demo plugin

Every SDK ships the same demo plugin, so the languages can be compared side
by side and every build can be checked against one scenario
(`ferrix-mockhost conformance`, see `tools/mockhost/src/conformance.rs`).

| Directory | Language |
|-----------|----------|
| `rust/` | Rust |
| `c/`, `cpp/` | C, C++ |
| `zig/` | Zig |
| `go/` | Go (TinyGo) |
| `assemblyscript/` | AssemblyScript |
| `nim/` | Nim |
| `d/` | D (LDC, betterC) |
| `odin/` | Odin |
| `c3/` | C3 |

## Behaviour

Operator settings (`[plugins.config.demo]`): `badword` (default `darn`) and
`welcome_channel` (default `#lobby`).

- **`ferrix_on_load`** logs `demo loaded: api=<api> plugin=<name>`,
  counts loads in the key-value store under `loads` and describes the bot's
  command `echo` with `bot_commands` (ABI 6).
- **`ferrix_on_message_v2`**
  - blocks a message containing `badword`, with the reason
    `watch your language, <nick>`;
  - `!shout <text>` rewrites the message to `<TEXT>` (ASCII upper case);
  - `!whoami` answers with a notice `you are <nick>, account <account|none>`,
    or `who are you?` for an unknown user;
  - `!dice` says `<nick> rolled <1-6>` in the channel (one host random byte);
  - `!members` says `<n> members, first: <nick>` or `0 members`.
- **`ferrix_on_join`** greets `Welcome to <channel>, <nick>!` by notice when
  the channel is `welcome_channel` (case-insensitive).
- **`ferrix_on_timer`** stores the tick number under `last_tick`.
- **`ferrix_on_bot_message`** echoes `echo: <text>` through the bot
  pseudo-client, into the channel (replying to the message id) or back to the
  sender of a private message.
- **`ferrix_on_tagmsg`** (ABI 5) blocks a reaction (`+draft/react`) containing
  `badword`, with the same reason as a message.
- **`ferrix_on_bot_status`** (ABI 5) stores `<nick> up` or
  `<nick> down: <reason>` under `bot`.
- **`ferrix_on_bot_command`** (ABI 6) runs the command `echo`: it reports the
  workflow `echo` as started with `bot_workflow` and answers `echo: <text>`
  as part of it, where the command was sent.
- **`ferrix_on_bot_action`** (ABI 6) reports a cancelled workflow as
  `cancelled`, and stores any other decision as `<nick>: <action> <content>`
  under `action`.

The demo calls the host functions of ABI 6, so it needs ferrixd 1.17.0 or
newer. A plugin that does not call them also loads on older servers.

## Running it

```sh
scripts/test-all.sh                                         # build + test every language
cargo run --release -p ferrix-mockhost -- call build/demo_c.wasm ferrix_on_message_v2 \
  '{"source":"alice","target":"#lobby","text":"!shout hi"}'
```
