//! A stand-in for the ferrixd plugin host, for testing plugins written in any
//! language without running an IRC server.
//!
//! The engine is configured exactly like ferrixd's (`wasmi` 2, fuel metering,
//! a 16 MiB memory cap, *only* the `ferrix` import module), so a module that
//! instantiates here instantiates in ferrixd, and a module that needs WASI or
//! any other import is refused here just like there.
//!
//! The host functions implement the same contracts as ferrixd (length-back
//! queries, the 4-actions-per-call budget, capability gating, text
//! sanitizing), but act on a scripted [`World`] instead of a live network:
//! actions are recorded, not executed.

use std::collections::{BTreeMap, HashMap};

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use wasmi::{
    Caller, Config, Engine, Extern, ExternType, Linker, Memory, Module, Store, StoreLimits,
    StoreLimitsBuilder, TypedFunc,
};

mod bot;
pub mod conformance;

/// ABI level reported in `ferrix_on_load`.
pub const ABI_VERSION: u32 = 6;
/// ferrixd's default per-call fuel budget.
pub const DEFAULT_FUEL: u64 = 5_000_000;
/// ferrixd's default linear-memory cap.
pub const DEFAULT_MAX_MEMORY: usize = 16 * 1024 * 1024;

const MAX_TEXT_BYTES: usize = 400;
const MAX_REASON_BYTES: usize = 200;
const MAX_TARGET_BYTES: usize = 64;
const MAX_RANDOM_BYTES: usize = 256;
const MAX_ACTIONS_PER_CALL: usize = 4;
const MAX_KV_KEYS: usize = 256;
const MAX_KV_KEY_BYTES: usize = 128;
const MAX_KV_VALUE_BYTES: usize = 8192;
const MAX_KV_TOTAL_BYTES: usize = 64 * 1024;
const MAX_BOT_SAY_BYTES: usize = 4000;
const MAX_HTTP_INFLIGHT: u32 = 4;

/// Every hook ferrixd calls, and whether its return value is ignored.
pub const HOOKS: &[(&str, bool)] = &[
    ("ferrix_on_message", false),
    ("ferrix_on_message_v2", false),
    ("ferrix_on_private_message", false),
    ("ferrix_on_tagmsg", false),
    ("ferrix_on_join", false),
    ("ferrix_on_nick", false),
    ("ferrix_on_topic", false),
    ("ferrix_on_part", false),
    ("ferrix_on_kick", false),
    ("ferrix_on_mode", false),
    ("ferrix_on_invite", false),
    ("ferrix_on_connect", true),
    ("ferrix_on_quit", true),
    ("ferrix_on_away", true),
    ("ferrix_on_account", true),
    ("ferrix_on_timer", true),
    ("ferrix_on_load", true),
    ("ferrix_on_http_response", true),
    ("ferrix_on_bot_message", true),
    ("ferrix_on_bot_status", true),
    ("ferrix_on_bot_command", true),
    ("ferrix_on_bot_action", true),
];

/// Host imports and the capability each one needs (`None` = always available).
pub const IMPORTS: &[(&str, Option<&str>)] = &[
    ("log", None),
    ("log_at", None),
    ("set_text", None),
    ("set_reason", None),
    ("kv_set", None),
    ("kv_get", None),
    ("now_ms", None),
    ("channel_members", None),
    ("user_info", None),
    ("user_channels", None),
    ("channel_info", None),
    ("server_info", None),
    ("config_get", None),
    ("random_bytes", None),
    ("send_notice", Some("send_notice")),
    ("send_message", Some("send_message")),
    ("kick", Some("kick")),
    ("set_mode", Some("mode")),
    ("set_topic", Some("topic")),
    ("kline", Some("kline")),
    ("gline", Some("gline")),
    ("connect", Some("connect")),
    ("squit", Some("squit")),
    ("http_request", Some("http")),
    ("bot_join", Some("bot")),
    ("bot_part", Some("bot")),
    ("bot_say", Some("bot")),
    ("bot_commands", Some("bot")),
    ("bot_workflow", Some("bot")),
];

/// Every capability name ferrixd knows.
pub const CAPABILITIES: &[&str] = &[
    "send_notice",
    "send_message",
    "kick",
    "mode",
    "topic",
    "kline",
    "gline",
    "connect",
    "squit",
    "http",
    "bot",
];

/// The scripted server state the query imports answer from.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct World {
    /// `user_info` answers, keyed by nick (case-insensitive lookup).
    pub users: BTreeMap<String, Value>,
    /// `channel_info` answers, keyed by channel name.
    pub channels: BTreeMap<String, Value>,
    /// `channel_members` answers, keyed by channel name.
    pub members: BTreeMap<String, Vec<String>>,
    /// `user_channels` answers, keyed by nick.
    pub user_channels: BTreeMap<String, Vec<String>>,
    /// `server_info` answer.
    pub server: Option<Value>,
    /// `[plugins.config.<plugin>]`.
    pub config: BTreeMap<String, String>,
    /// Initial key-value store contents.
    pub kv: BTreeMap<String, String>,
    /// Granted capabilities. `None` grants all of them.
    pub grants: Option<Vec<String>>,
    /// Fixed clock (`now_ms`); `None` uses the real clock.
    pub now_ms: Option<i64>,
    /// Bytes `random_bytes` hands out, repeated cyclically; empty = real entropy.
    pub random: Vec<u8>,
}

/// Something a plugin asked the host to do.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum Action {
    Notice {
        target: String,
        text: String,
    },
    Message {
        target: String,
        text: String,
    },
    Kick {
        channel: String,
        nick: String,
        reason: String,
    },
    Mode {
        channel: String,
        modes: String,
    },
    Topic {
        channel: String,
        topic: String,
    },
    Kline {
        mask: String,
        reason: String,
    },
    Gline {
        mask: String,
        reason: String,
    },
    Connect {
        server: String,
    },
    Squit {
        server: String,
        reason: String,
    },
    Http {
        id: i32,
        request: Value,
    },
    BotJoin {
        channel: String,
    },
    BotPart {
        channel: String,
        reason: String,
    },
    BotSay {
        request: Value,
    },
    BotCommands {
        list: Value,
    },
    BotWorkflow {
        report: Value,
    },
}

/// One log line a plugin wrote.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct LogLine {
    pub level: &'static str,
    pub text: String,
}

/// What a hook call produced.
#[derive(Debug, Clone, Default, Serialize)]
pub struct Outcome {
    /// The raw return value (`None` when the hook is not exported or trapped).
    pub returned: Option<i32>,
    /// `true` when the event would be blocked (veto hook, non-zero, no trap).
    pub blocked: bool,
    /// The trap message, if the call trapped (ferrixd allows the event then).
    pub trap: Option<String>,
    /// `set_text` replacement.
    pub replacement: Option<String>,
    /// `set_reason` text.
    pub reason: Option<String>,
    /// Queued actions (dropped when the call trapped, as in ferrixd).
    pub actions: Vec<Action>,
    /// Actions the host refused (no grant, bad target, over budget).
    pub refused: Vec<String>,
    /// Log lines.
    pub logs: Vec<LogLine>,
    /// Fuel the call consumed.
    pub fuel_used: u64,
}

struct State {
    name: String,
    world: World,
    kv: HashMap<String, Vec<u8>>,
    limits: StoreLimits,
    random_pos: usize,
    next_http_id: i32,
    http_inflight: u32,
    allow_replace: bool,
    call: Outcome,
}

impl State {
    fn granted(&self, cap: &str) -> bool {
        self.world
            .grants
            .as_ref()
            .is_none_or(|g| g.iter().any(|c| c == cap))
    }

    fn queue(&mut self, cap: &str, action: Action) -> i32 {
        if !self.granted(cap) {
            self.call.refused.push(format!("{cap}: not granted"));
            return 1;
        }
        if self.call.actions.len() >= MAX_ACTIONS_PER_CALL {
            self.call.refused.push(format!(
                "{cap}: more than {MAX_ACTIONS_PER_CALL} actions in one call"
            ));
            return 1;
        }
        self.call.actions.push(action);
        0
    }

    fn log(&mut self, level: &'static str, text: String) {
        self.call.logs.push(LogLine { level, text });
    }
}

/// A loaded plugin.
pub struct Plugin {
    store: Store<State>,
    memory: Memory,
    alloc: TypedFunc<i32, i32>,
    hooks: HashMap<&'static str, TypedFunc<(i32, i32), i32>>,
    fuel: u64,
    /// Non-`ferrix` imports and malformed imports found while loading (empty
    /// when the module would load in ferrixd).
    pub load_problems: Vec<String>,
}

/// Import/export summary of a module.
#[derive(Debug, Default, Serialize)]
pub struct Inspection {
    pub imports: Vec<String>,
    pub foreign_imports: Vec<String>,
    pub hooks: Vec<String>,
    pub capabilities: Vec<String>,
    pub has_memory: bool,
    pub has_alloc: bool,
    pub has_start: bool,
    /// `_initialize` is exported but nothing calls it (see `wire_initialize`).
    pub needs_start_wiring: bool,
}

fn engine() -> Engine {
    let mut config = Config::default();
    config.consume_fuel(true);
    Engine::new(&config)
}

/// List a module's imports and hook exports without instantiating it.
///
/// # Errors
///
/// Fails when the bytes are not a valid module for ferrixd's engine.
pub fn inspect(wasm: &[u8]) -> Result<Inspection> {
    let module = Module::new(&engine(), wasm).context("compiling module")?;
    let mut out = Inspection::default();
    for import in module.imports() {
        let name = format!("{}.{}", import.module(), import.name());
        if import.module() != "ferrix" || !IMPORTS.iter().any(|(n, _)| *n == import.name()) {
            out.foreign_imports.push(name.clone());
        } else if let Some((_, Some(cap))) = IMPORTS.iter().find(|(n, _)| *n == import.name())
            && !out.capabilities.iter().any(|c| c == cap)
        {
            out.capabilities.push((*cap).to_owned());
        }
        out.imports.push(name);
    }
    for export in module.exports() {
        match (export.name(), export.ty()) {
            ("memory", ExternType::Memory(_)) => out.has_memory = true,
            ("alloc", ExternType::Func(_)) => out.has_alloc = true,
            (name, ExternType::Func(_)) if HOOKS.iter().any(|(h, _)| *h == name) => {
                out.hooks.push(name.to_owned());
            }
            _ => {}
        }
    }
    out.has_start = wasm_has_start_section(wasm);
    out.needs_start_wiring = needs_start_wiring(wasm);
    Ok(out)
}

/// Does the module carry a `start` section (section id 8)?
fn wasm_has_start_section(wasm: &[u8]) -> bool {
    let mut pos = 8;
    while pos < wasm.len() {
        let id = wasm[pos];
        pos += 1;
        let (size, read) = leb128(&wasm[pos..]);
        pos += read;
        if id == 8 {
            return true;
        }
        pos += size;
    }
    false
}

fn leb128(bytes: &[u8]) -> (usize, usize) {
    let mut value = 0usize;
    for (i, &b) in bytes.iter().enumerate().take(5) {
        value |= usize::from(b & 0x7f) << (7 * i);
        if b & 0x80 == 0 {
            return (value, i + 1);
        }
    }
    (value, bytes.len())
}

fn read_bytes(caller: &Caller<'_, State>, ptr: i32, len: i32, max: usize) -> Option<Vec<u8>> {
    let Some(Extern::Memory(memory)) = caller.get_export("memory") else {
        return None;
    };
    let len = (len.max(0) as usize).min(max);
    let mut buf = vec![0u8; len];
    memory.read(caller, ptr.max(0) as usize, &mut buf).ok()?;
    Some(buf)
}

fn read_string(caller: &Caller<'_, State>, ptr: i32, len: i32, max: usize) -> Option<String> {
    read_bytes(caller, ptr, len, max).map(|b| String::from_utf8_lossy(&b).into_owned())
}

/// ferrixd's "return the needed length, write only when it fits" contract.
fn write_back(caller: &mut Caller<'_, State>, ptr: i32, cap: i32, bytes: &[u8]) -> i32 {
    let Ok(needed) = i32::try_from(bytes.len()) else {
        return -1;
    };
    if needed > cap.max(0) {
        return needed;
    }
    let Some(Extern::Memory(memory)) = caller.get_export("memory") else {
        return -1;
    };
    if memory.write(caller, ptr.max(0) as usize, bytes).is_err() {
        return -1;
    }
    needed
}

fn sanitize(text: &str, max: usize, strip_all_controls: bool) -> String {
    let mut out = String::new();
    for c in text.chars() {
        let drop = matches!(c, '\r' | '\n' | '\0') || (strip_all_controls && c.is_control());
        if drop {
            continue;
        }
        if out.len() + c.len_utf8() > max {
            break;
        }
        out.push(c);
    }
    out
}

fn valid_target(target: &str) -> bool {
    !target.is_empty()
        && target.len() <= MAX_TARGET_BYTES
        && !target
            .chars()
            .any(|c| c.is_whitespace() || c.is_control() || ",*?!".contains(c))
}

fn lookup<'a, T>(map: &'a BTreeMap<String, T>, key: &str) -> Option<&'a T> {
    map.get(key).or_else(|| {
        map.iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(key))
            .map(|(_, v)| v)
    })
}

fn json_query(caller: &mut Caller<'_, State>, out: i32, cap: i32, value: Option<String>) -> i32 {
    match value {
        Some(json) => write_back(caller, out, cap, json.as_bytes()),
        None => -1,
    }
}

type Linked = Linker<State>;

macro_rules! action2 {
    ($linker:expr, $name:literal, $cap:literal, |$a:ident, $b:ident| $build:expr) => {
        $linker.func_wrap(
            "ferrix",
            $name,
            |mut caller: Caller<'_, State>, ap: i32, al: i32, bp: i32, bl: i32| -> i32 {
                let (Some($a), Some($b)) = (
                    read_string(&caller, ap, al, 4096),
                    read_string(&caller, bp, bl, 4096),
                ) else {
                    return 1;
                };
                let action: Option<Action> = $build;
                match action {
                    Some(action) => caller.data_mut().queue($cap, action),
                    None => {
                        caller
                            .data_mut()
                            .call
                            .refused
                            .push(format!("{}: invalid arguments", $name));
                        1
                    }
                }
            },
        )?;
    };
}

fn register(linker: &mut Linked) -> Result<()> {
    linker.func_wrap(
        "ferrix",
        "log",
        |mut caller: Caller<'_, State>, ptr: i32, len: i32| {
            if let Some(text) = read_string(&caller, ptr, len, 4096) {
                caller.data_mut().log("info", text);
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "log_at",
        |mut caller: Caller<'_, State>, level: i32, ptr: i32, len: i32| {
            if let Some(text) = read_string(&caller, ptr, len, 4096) {
                let level = match level {
                    0 => "debug",
                    2 => "warn",
                    3 => "error",
                    _ => "info",
                };
                caller.data_mut().log(level, text);
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "set_text",
        |mut caller: Caller<'_, State>, ptr: i32, len: i32| {
            let Some(text) = read_string(&caller, ptr, len, 4096) else {
                return;
            };
            let state = caller.data_mut();
            if !state.allow_replace {
                state.log(
                    "warn",
                    "[mockhost] ferrix.set_text outside a message hook ignored".into(),
                );
                return;
            }
            let text = sanitize(&text, MAX_TEXT_BYTES, false);
            if !text.is_empty() {
                state.call.replacement = Some(text);
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "set_reason",
        |mut caller: Caller<'_, State>, ptr: i32, len: i32| {
            let Some(text) = read_string(&caller, ptr, len, 1024) else {
                return;
            };
            let reason = sanitize(&text, MAX_REASON_BYTES, true);
            if !reason.is_empty() {
                caller.data_mut().call.reason = Some(reason);
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "kv_set",
        |mut caller: Caller<'_, State>, kp: i32, kl: i32, vp: i32, vl: i32| -> i32 {
            let Some(key) = read_string(&caller, kp, kl, MAX_KV_KEY_BYTES + 1) else {
                return 1;
            };
            let Some(value) = read_bytes(&caller, vp, vl, MAX_KV_VALUE_BYTES + 1) else {
                return 1;
            };
            let kv = &mut caller.data_mut().kv;
            if key.is_empty() || key.len() > MAX_KV_KEY_BYTES || value.len() > MAX_KV_VALUE_BYTES {
                return 1;
            }
            if value.is_empty() {
                kv.remove(&key);
                return 0;
            }
            let others: usize = kv
                .iter()
                .filter(|(k, _)| **k != key)
                .map(|(k, v)| k.len() + v.len())
                .sum();
            let new_key = !kv.contains_key(&key);
            if (new_key && kv.len() >= MAX_KV_KEYS)
                || others + key.len() + value.len() > MAX_KV_TOTAL_BYTES
            {
                return 1;
            }
            kv.insert(key, value);
            0
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "kv_get",
        |mut caller: Caller<'_, State>, kp: i32, kl: i32, out: i32, cap: i32| -> i32 {
            let Some(key) = read_string(&caller, kp, kl, MAX_KV_KEY_BYTES + 1) else {
                return -1;
            };
            let Some(value) = caller.data().kv.get(&key).cloned() else {
                return -1;
            };
            write_back(&mut caller, out, cap, &value)
        },
    )?;
    linker.func_wrap("ferrix", "now_ms", |caller: Caller<'_, State>| -> i64 {
        caller.data().world.now_ms.unwrap_or_else(|| {
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map_or(0, |d| d.as_millis() as i64)
        })
    })?;
    linker.func_wrap(
        "ferrix",
        "channel_members",
        |mut caller: Caller<'_, State>, p: i32, l: i32, out: i32, cap: i32| -> i32 {
            let Some(name) = read_string(&caller, p, l, 512) else {
                return -1;
            };
            let json = lookup(&caller.data().world.members, &name)
                .map(|m| serde_json::to_string(m).unwrap());
            json_query(&mut caller, out, cap, json)
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "user_info",
        |mut caller: Caller<'_, State>, p: i32, l: i32, out: i32, cap: i32| -> i32 {
            let Some(name) = read_string(&caller, p, l, 512) else {
                return -1;
            };
            let json = lookup(&caller.data().world.users, &name).map(Value::to_string);
            json_query(&mut caller, out, cap, json)
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "user_channels",
        |mut caller: Caller<'_, State>, p: i32, l: i32, out: i32, cap: i32| -> i32 {
            let Some(name) = read_string(&caller, p, l, 512) else {
                return -1;
            };
            let json = lookup(&caller.data().world.user_channels, &name)
                .map(|m| serde_json::to_string(m).unwrap());
            json_query(&mut caller, out, cap, json)
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "channel_info",
        |mut caller: Caller<'_, State>, p: i32, l: i32, out: i32, cap: i32| -> i32 {
            let Some(name) = read_string(&caller, p, l, 512) else {
                return -1;
            };
            let json = lookup(&caller.data().world.channels, &name).map(Value::to_string);
            json_query(&mut caller, out, cap, json)
        },
    )?;
    linker.func_wrap("ferrix", "server_info", |mut caller: Caller<'_, State>, out: i32, cap: i32| -> i32 {
        let json = caller.data().world.server.clone().unwrap_or_else(|| {
            serde_json::json!({"name":"mock.ferrixd","sid":"0MK","network":"MockNet","version":"mockhost",
                "users":1,"remote_users":0,"channels":1,"opers":0,"servers":1,"uptime_secs":0})
        });
        write_back(&mut caller, out, cap, json.to_string().as_bytes())
    })?;
    linker.func_wrap(
        "ferrix",
        "config_get",
        |mut caller: Caller<'_, State>, p: i32, l: i32, out: i32, cap: i32| -> i32 {
            let Some(key) = read_string(&caller, p, l, 512) else {
                return -1;
            };
            let value = caller.data().world.config.get(&key).cloned();
            json_query(&mut caller, out, cap, value)
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "random_bytes",
        |mut caller: Caller<'_, State>, out: i32, len: i32| -> i32 {
            let len = (len.max(0) as usize).min(MAX_RANDOM_BYTES);
            let state = caller.data_mut();
            let buf: Vec<u8> = if state.world.random.is_empty() {
                let mut buf = vec![0u8; len];
                if getrandom::fill(&mut buf).is_err() {
                    return -1;
                }
                buf
            } else {
                (0..len)
                    .map(|_| {
                        let b = state.world.random[state.random_pos % state.world.random.len()];
                        state.random_pos += 1;
                        b
                    })
                    .collect()
            };
            let written = write_back(&mut caller, out, len as i32, &buf);
            if written < 0 { -1 } else { written }
        },
    )?;

    action2!(linker, "send_notice", "send_notice", |target, text| {
        valid_target(&target).then(|| Action::Notice {
            target,
            text: sanitize(&text, MAX_TEXT_BYTES, false),
        })
    });
    action2!(linker, "send_message", "send_message", |target, text| {
        valid_target(&target).then(|| Action::Message {
            target,
            text: sanitize(&text, MAX_TEXT_BYTES, false),
        })
    });
    action2!(linker, "set_mode", "mode", |channel, modes| {
        let ok = valid_target(&channel) && channel.starts_with('#') && !modes.trim().is_empty();
        ok.then_some(Action::Mode { channel, modes })
    });
    action2!(linker, "set_topic", "topic", |channel, topic| {
        (valid_target(&channel) && channel.starts_with('#')).then(|| Action::Topic {
            channel,
            topic: sanitize(&topic, 390, true),
        })
    });
    action2!(linker, "kline", "kline", |mask, reason| (!mask.is_empty()
        && mask.len() <= 128
        && !mask.starts_with(':')
        && !mask.contains(char::is_whitespace))
    .then(|| Action::Kline {
        mask,
        reason: sanitize(&reason, MAX_REASON_BYTES, true)
    }));
    action2!(linker, "gline", "gline", |mask, reason| (!mask.is_empty()
        && mask.len() <= 128
        && !mask.starts_with(':')
        && !mask.contains(char::is_whitespace))
    .then(|| Action::Gline {
        mask,
        reason: sanitize(&reason, MAX_REASON_BYTES, true)
    }));
    action2!(linker, "squit", "squit", |server, reason| (!server
        .is_empty())
    .then(|| Action::Squit {
        server,
        reason: sanitize(&reason, MAX_REASON_BYTES, true)
    }));
    action2!(linker, "bot_part", "bot", |channel, reason| channel
        .starts_with('#')
        .then(|| Action::BotPart {
            channel,
            reason: sanitize(&reason, MAX_REASON_BYTES, true)
        }));

    linker.func_wrap(
        "ferrix",
        "kick",
        |mut caller: Caller<'_, State>,
         cp: i32,
         cl: i32,
         np: i32,
         nl: i32,
         rp: i32,
         rl: i32|
         -> i32 {
            let (Some(channel), Some(nick), Some(reason)) = (
                read_string(&caller, cp, cl, 512),
                read_string(&caller, np, nl, 512),
                read_string(&caller, rp, rl, 1024),
            ) else {
                return 1;
            };
            if !channel.starts_with('#') || !valid_target(&channel) || !valid_target(&nick) {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push("kick: invalid arguments".into());
                return 1;
            }
            let mut reason = sanitize(&reason, MAX_REASON_BYTES, true);
            if reason.is_empty() {
                reason = format!("Kicked by {}", caller.data().name);
            }
            caller.data_mut().queue(
                "kick",
                Action::Kick {
                    channel,
                    nick,
                    reason,
                },
            )
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "connect",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            let Some(server) = read_string(&caller, p, l, 256) else {
                return 1;
            };
            if server.is_empty() {
                return 1;
            }
            caller
                .data_mut()
                .queue("connect", Action::Connect { server })
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "bot_join",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            let Some(channel) = read_string(&caller, p, l, 512) else {
                return 1;
            };
            if !channel.starts_with('#') || !valid_target(&channel) {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push("bot_join: invalid channel".into());
                return 1;
            }
            caller.data_mut().queue("bot", Action::BotJoin { channel })
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "bot_say",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            let Some(raw) = read_string(&caller, p, l, MAX_BOT_SAY_BYTES * 2) else {
                return 1;
            };
            let Ok(request) = serde_json::from_str::<Value>(&raw) else {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push(format!("bot_say: malformed JSON: {raw}"));
                return 1;
            };
            let target_ok = request
                .get("target")
                .and_then(Value::as_str)
                .is_some_and(valid_target);
            let text_ok = request
                .get("text")
                .and_then(Value::as_str)
                .is_some_and(|t| !t.is_empty());
            if !target_ok || !text_ok {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push(format!("bot_say: needs \"target\" and \"text\": {raw}"));
                return 1;
            }
            caller.data_mut().queue("bot", Action::BotSay { request })
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "bot_commands",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            // One byte more, so that a longer one is refused and not cut.
            let Some(raw) = read_string(&caller, p, l, bot::MAX_LIST_BYTES + 1) else {
                return 1;
            };
            let state = caller.data_mut();
            match bot::check_commands(&raw) {
                Ok(list) => state.queue("bot", Action::BotCommands { list }),
                Err(problem) => {
                    state.call.refused.push(format!("bot_commands: {problem}"));
                    1
                }
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "bot_workflow",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            let Some(raw) = read_string(&caller, p, l, bot::MAX_REPORT_BYTES + 1) else {
                return 1;
            };
            let state = caller.data_mut();
            match bot::check_report(&raw) {
                Ok(report) => state.queue("bot", Action::BotWorkflow { report }),
                Err(problem) => {
                    state.call.refused.push(format!("bot_workflow: {problem}"));
                    1
                }
            }
        },
    )?;
    linker.func_wrap(
        "ferrix",
        "http_request",
        |mut caller: Caller<'_, State>, p: i32, l: i32| -> i32 {
            let Some(raw) = read_string(&caller, p, l, 64 * 1024) else {
                return -2;
            };
            if !caller.data().granted("http") {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push("http: not granted".into());
                return -1;
            }
            let Ok(request) = serde_json::from_str::<Value>(&raw) else {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push(format!("http_request: malformed JSON: {raw}"));
                return -2;
            };
            let url_ok = request
                .get("url")
                .and_then(Value::as_str)
                .is_some_and(|u| u.starts_with("http://") || u.starts_with("https://"));
            if !url_ok {
                caller
                    .data_mut()
                    .call
                    .refused
                    .push(format!("http_request: bad url: {raw}"));
                return -2;
            }
            let state = caller.data_mut();
            if state.http_inflight >= MAX_HTTP_INFLIGHT
                || state.call.actions.len() >= MAX_ACTIONS_PER_CALL
            {
                state
                    .call
                    .refused
                    .push("http_request: too many in flight".into());
                return -3;
            }
            let id = state.next_http_id;
            state.next_http_id += 1;
            state.http_inflight += 1;
            state.call.actions.push(Action::Http { id, request });
            id
        },
    )?;
    Ok(())
}

impl Plugin {
    /// Load a module the way ferrixd does (fuel, memory cap, `ferrix` imports only).
    ///
    /// # Errors
    ///
    /// Fails when ferrixd would refuse the module: invalid bytes, an unknown
    /// import, a trapping start function, or missing `memory`/`alloc`.
    pub fn load(name: &str, wasm: &[u8], world: World) -> Result<Self> {
        let engine = engine();
        let module = Module::new(&engine, wasm).context("compiling module")?;
        let mut load_problems = Vec::new();
        for import in module.imports() {
            if import.module() != "ferrix" || !IMPORTS.iter().any(|(n, _)| *n == import.name()) {
                load_problems.push(format!(
                    "unknown import {}.{}",
                    import.module(),
                    import.name()
                ));
            }
        }
        if !load_problems.is_empty() {
            bail!(
                "ferrixd would refuse this module: {}",
                load_problems.join(", ")
            );
        }
        if needs_start_wiring(wasm) {
            bail!(
                "the module exports `_initialize` (its runtime setup), but ferrixd never calls it; \
                 run `ferrix-mockhost wire-start <plugin.wasm>` to make it the start function"
            );
        }
        let kv = world
            .kv
            .iter()
            .map(|(k, v)| (k.clone(), v.clone().into_bytes()))
            .collect();
        let mut store = Store::new(
            &engine,
            State {
                name: name.to_owned(),
                world,
                kv,
                limits: StoreLimitsBuilder::new()
                    .memory_size(DEFAULT_MAX_MEMORY)
                    .build(),
                random_pos: 0,
                next_http_id: 1,
                http_inflight: 0,
                allow_replace: false,
                call: Outcome::default(),
            },
        );
        store.limiter(|s: &mut State| &mut s.limits);
        store.set_fuel(DEFAULT_FUEL)?;
        let mut linker = Linker::new(&engine);
        register(&mut linker)?;
        let instance = linker
            .instantiate_and_start(&mut store, &module)
            .context("instantiating module (does the start function trap or run out of fuel?)")?;
        let memory = instance
            .get_memory(&store, "memory")
            .context("plugin must export its memory as `memory`")?;
        let alloc = instance
            .get_typed_func::<i32, i32>(&store, "alloc")
            .context("plugin must export `alloc(i32) -> i32`")?;
        let mut hooks = HashMap::new();
        for &(hook, _) in HOOKS {
            if let Ok(func) = instance.get_typed_func::<(i32, i32), i32>(&store, hook) {
                hooks.insert(hook, func);
            }
        }
        Ok(Plugin {
            store,
            memory,
            alloc,
            hooks,
            fuel: DEFAULT_FUEL,
            load_problems,
        })
    }

    /// Does the plugin export `hook`?
    #[must_use]
    pub fn exports(&self, hook: &str) -> bool {
        self.hooks.contains_key(hook)
    }

    /// Current linear-memory size in bytes.
    #[must_use]
    pub fn memory_bytes(&self) -> usize {
        self.memory.data(&self.store).len()
    }

    /// The plugin's key-value store as UTF-8 (lossy).
    #[must_use]
    pub fn kv(&self) -> BTreeMap<String, String> {
        self.store
            .data()
            .kv
            .iter()
            .map(|(k, v)| (k.clone(), String::from_utf8_lossy(v).into_owned()))
            .collect()
    }

    /// Change the scripted world between calls.
    pub fn world_mut(&mut self) -> &mut World {
        &mut self.store.data_mut().world
    }

    /// Mark one in-flight HTTP request as answered (frees its slot).
    pub fn http_answered(&mut self) {
        let state = self.store.data_mut();
        state.http_inflight = state.http_inflight.saturating_sub(1);
    }

    /// Call `hook` with `payload`, following ferrixd's call sequence
    /// (`alloc` → write → call under fuel → interpret).
    pub fn call(&mut self, hook: &str, payload: &str) -> Outcome {
        let observe = HOOKS
            .iter()
            .find(|(h, _)| *h == hook)
            .is_some_and(|(_, o)| *o);
        let Some(func) = self.hooks.get(hook).copied() else {
            return Outcome::default();
        };
        {
            let state = self.store.data_mut();
            state.call = Outcome::default();
            state.allow_replace = matches!(
                hook,
                "ferrix_on_message" | "ferrix_on_message_v2" | "ferrix_on_private_message"
            );
        }
        let _ = self.store.set_fuel(self.fuel);
        let Ok(len) = i32::try_from(payload.len()) else {
            return Outcome {
                trap: Some("payload too large".into()),
                ..Outcome::default()
            };
        };
        let ptr = match self.alloc.call(&mut self.store, len) {
            Ok(ptr) => ptr,
            Err(err) => return self.finish_trap(format!("alloc trapped: {err}")),
        };
        if let Err(err) =
            self.memory
                .write(&mut self.store, ptr.max(0) as usize, payload.as_bytes())
        {
            let mut out = std::mem::take(&mut self.store.data_mut().call);
            out.trap = Some(format!(
                "writing the payload at {ptr} failed ({err}); ferrixd allows the event"
            ));
            return out;
        }
        let _ = self.store.set_fuel(self.fuel);
        let result = func.call(&mut self.store, (ptr, len));
        let fuel_used = self.fuel - self.store.get_fuel().unwrap_or(0);
        match result {
            Ok(ret) => {
                let mut out = std::mem::take(&mut self.store.data_mut().call);
                out.returned = Some(ret);
                out.blocked = ret != 0 && !observe;
                out.fuel_used = fuel_used;
                out
            }
            Err(err) => {
                let mut out = self.finish_trap(err.to_string());
                out.fuel_used = fuel_used;
                out
            }
        }
    }

    fn finish_trap(&mut self, trap: String) -> Outcome {
        let state = self.store.data_mut();
        let logs = std::mem::take(&mut state.call.logs);
        let http = state
            .call
            .actions
            .iter()
            .filter(|a| matches!(a, Action::Http { .. }))
            .count();
        state.http_inflight = state.http_inflight.saturating_sub(http as u32);
        state.call = Outcome::default();
        Outcome {
            trap: Some(trap),
            logs,
            ..Outcome::default()
        }
    }

    /// Call `ferrix_on_load` the way ferrixd does at load time.
    pub fn call_load(&mut self, name: &str) -> Outcome {
        let granted: Vec<&str> = match &self.store.data().world.grants {
            Some(g) => g.iter().map(String::as_str).collect(),
            None => CAPABILITIES.to_vec(),
        };
        let payload =
            serde_json::json!({"api": ABI_VERSION, "plugin": name, "granted": granted}).to_string();
        self.call("ferrix_on_load", &payload)
    }
}

/// Find the function index of an export by name (`None` if absent or not a function).
fn exported_func(wasm: &[u8], wanted: &str) -> Option<u32> {
    let mut pos = 8;
    while pos < wasm.len() {
        let id = wasm[pos];
        let (size, read) = leb128(&wasm[pos + 1..]);
        let body = pos + 1 + read;
        if id == 7 {
            let mut p = body;
            let (count, r) = leb128(&wasm[p..]);
            p += r;
            for _ in 0..count {
                let (len, r) = leb128(wasm.get(p..)?);
                p += r;
                let name = wasm.get(p..p + len)?;
                p += len;
                let kind = *wasm.get(p)?;
                p += 1;
                let (index, r) = leb128(wasm.get(p..)?);
                p += r;
                if kind == 0 && name == wanted.as_bytes() {
                    return u32::try_from(index).ok();
                }
            }
            return None;
        }
        pos = body + size;
    }
    None
}

/// Does the module need its `_initialize` export called before anything
/// else (TinyGo, WASI-reactor style toolchains) without a start section to
/// do it? ferrixd never calls `_initialize`.
#[must_use]
pub fn needs_start_wiring(wasm: &[u8]) -> bool {
    exported_func(wasm, "_initialize").is_some() && !wasm_has_start_section(wasm)
}

fn push_leb(out: &mut Vec<u8>, mut v: usize) {
    loop {
        let byte = (v & 0x7f) as u8;
        v >>= 7;
        if v == 0 {
            out.push(byte);
            return;
        }
        out.push(byte | 0x80);
    }
}

/// Make the module's `_initialize` export its start function, so the
/// language runtime is initialized when ferrixd instantiates the plugin.
///
/// # Errors
///
/// Fails when there is no `_initialize` export or a start section already exists.
pub fn wire_initialize(wasm: &[u8]) -> Result<Vec<u8>> {
    if wasm.len() < 8 || &wasm[..4] != b"\0asm" {
        bail!("not a wasm module");
    }
    if wasm_has_start_section(wasm) {
        bail!("the module already has a start function");
    }
    let Some(index) = exported_func(wasm, "_initialize") else {
        bail!("the module exports no `_initialize` function");
    };
    let mut start = Vec::new();
    push_leb(&mut start, index as usize);
    let mut section = vec![8u8];
    push_leb(&mut section, start.len());
    section.extend_from_slice(&start);

    // The start section (id 8) goes after export (7) and before element (9),
    // i.e. before the first section whose id is 9..=11 or the data count (12).
    let mut out = wasm[..8].to_vec();
    let mut pos = 8;
    let mut inserted = false;
    while pos < wasm.len() {
        let id = wasm[pos];
        let (size, read) = leb128(&wasm[pos + 1..]);
        let end = pos + 1 + read + size;
        if !inserted && (9..=12).contains(&id) {
            out.extend_from_slice(&section);
            inserted = true;
        }
        out.extend_from_slice(&wasm[pos..end]);
        pos = end;
    }
    if !inserted {
        bail!("module has no code section");
    }
    Module::new(&engine(), &out[..]).context("the rewritten module does not validate")?;
    Ok(out)
}
