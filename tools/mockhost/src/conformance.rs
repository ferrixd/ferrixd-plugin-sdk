//! The conformance scenario every example plugin in this repository passes.
//!
//! Each language ships the same "demo" plugin (see `examples/README.md`);
//! running the identical scenario against every build proves that each SDK
//! binds the ABI correctly: payload decoding (JSON escapes, `\uXXXX`
//! surrogate pairs, `null`), host queries with the length-back contract,
//! output encoding (JSON strings for `bot_say`), the KV store, and the
//! fixed-buffer `alloc` (memory must not grow call after call).

use std::collections::BTreeMap;

use serde_json::{Value, json};

use crate::{ABI_VERSION, Action, Outcome, Plugin, World};

/// The world the scenario runs in.
#[must_use]
pub fn world() -> World {
    let mut users = BTreeMap::new();
    users.insert(
        "alice".to_owned(),
        json!({"nick":"alice","user":"al","host":"example.org","account":"al\"ice","away":null,"oper":false,"bot":false}),
    );
    users.insert(
        "bob".to_owned(),
        json!({"nick":"bob","user":"b","host":"example.net","account":null,"away":"lunch","oper":true,"bot":false}),
    );
    let mut members = BTreeMap::new();
    members.insert(
        "#lobby".to_owned(),
        vec!["alice".to_owned(), "bob".to_owned(), "carol".to_owned()],
    );
    members.insert("#empty".to_owned(), vec![]);
    World {
        users,
        members,
        random: vec![0x2a],
        now_ms: Some(1_700_000_000_000),
        ..World::default()
    }
}

struct Run {
    failures: Vec<String>,
    checks: usize,
    max_fuel: u64,
}

impl Run {
    fn check(&mut self, what: &str, ok: bool, detail: impl FnOnce() -> String) {
        self.checks += 1;
        if !ok {
            self.failures.push(format!("{what}: {}", detail()));
        }
    }

    fn outcome(&mut self, what: &str, out: &Outcome) -> bool {
        self.max_fuel = self.max_fuel.max(out.fuel_used);
        let ok = out.trap.is_none();
        self.check(what, ok, || {
            format!("trapped: {}", out.trap.clone().unwrap_or_default())
        });
        ok
    }
}

fn msg(source: &str, target: &str, text: &str) -> String {
    json!({"source": source, "target": target, "text": text}).to_string()
}

/// Run the scenario. Returns the number of checks passed, or the failures.
///
/// # Errors
///
/// Returns every failed check.
pub fn run(wasm: &[u8]) -> Result<(usize, u64), Vec<String>> {
    let mut plugin = match Plugin::load("demo", wasm, world()) {
        Ok(p) => p,
        Err(err) => return Err(vec![format!("load: {err:#}")]),
    };
    let mut r = Run {
        failures: Vec::new(),
        checks: 0,
        max_fuel: 0,
    };

    for hook in [
        "ferrix_on_load",
        "ferrix_on_message_v2",
        "ferrix_on_join",
        "ferrix_on_timer",
        "ferrix_on_bot_message",
        "ferrix_on_tagmsg",
        "ferrix_on_bot_status",
        "ferrix_on_bot_command",
        "ferrix_on_bot_action",
    ] {
        r.check(&format!("exports {hook}"), plugin.exports(hook), || {
            "missing".into()
        });
    }

    // on_load: logs and counts loads in the KV store.
    let out = plugin.call_load("demo");
    if r.outcome("on_load", &out) {
        let want = format!("demo loaded: api={ABI_VERSION} plugin=demo");
        let logged = out.logs.iter().any(|l| l.level == "info" && l.text == want);
        r.check("on_load logs", logged, || format!("{:?}", out.logs));
        let loads = plugin.kv().get("loads").cloned();
        r.check("on_load kv loads=1", loads.as_deref() == Some("1"), || {
            format!("{loads:?}")
        });
    }
    // ... and describes the command of its bot (ABI 6).
    let ok = match out.actions.as_slice() {
        [Action::BotCommands { list }] => {
            let command = &list["commands"][0];
            command["name"] == "echo"
                && command["contexts"] == json!(["public", "private", "pm"])
                && command["options"][0]["name"] == "text"
        }
        _ => false,
    };
    r.check("on_load bot_commands", ok, || {
        format!("{:?} refused={:?}", out.actions, out.refused)
    });
    let out = plugin.call_load("demo");
    r.outcome("on_load #2", &out);
    let loads = plugin.kv().get("loads").cloned();
    r.check("on_load kv loads=2", loads.as_deref() == Some("2"), || {
        format!("{loads:?}")
    });

    // Plain message: allowed, nothing happens.
    let out = plugin.call(
        "ferrix_on_message_v2",
        &msg("alice", "#lobby", "hello there"),
    );
    if r.outcome("plain message", &out) {
        r.check(
            "plain message allowed",
            !out.blocked && out.actions.is_empty() && out.replacement.is_none(),
            || format!("{out:?}"),
        );
    }

    // Bad word with the default config.
    let out = plugin.call(
        "ferrix_on_message_v2",
        &msg("alice", "#lobby", "oh darn it"),
    );
    if r.outcome("badword", &out) {
        r.check("badword blocks", out.blocked, || format!("{out:?}"));
        r.check(
            "badword reason",
            out.reason.as_deref() == Some("watch your language, alice"),
            || format!("{:?}", out.reason),
        );
    }

    // Operator config overrides the bad word.
    plugin
        .world_mut()
        .config
        .insert("badword".into(), "heck".into());
    let out = plugin.call("ferrix_on_message_v2", &msg("bob", "#lobby", "oh darn it"));
    r.outcome("config badword (old)", &out);
    r.check("config: old word allowed", !out.blocked, || {
        format!("{out:?}")
    });
    let out = plugin.call(
        "ferrix_on_message_v2",
        &msg("bob", "#lobby", "what the heck"),
    );
    r.outcome("config badword (new)", &out);
    r.check(
        "config: new word blocks",
        out.blocked && out.reason.as_deref() == Some("watch your language, bob"),
        || format!("{out:?}"),
    );

    // !shout rewrites the text.
    let out = plugin.call(
        "ferrix_on_message_v2",
        &msg("alice", "#lobby", "!shout hello, w\u{f6}rld"),
    );
    if r.outcome("!shout", &out) {
        r.check("!shout allowed", !out.blocked, || format!("{out:?}"));
        r.check(
            "!shout replacement",
            out.replacement.as_deref() == Some("HELLO, W\u{f6}RLD"),
            || format!("{:?}", out.replacement),
        );
    }

    // !whoami: user_info with an escaped account name, a null account, and an unknown nick.
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", "!whoami"));
    if r.outcome("!whoami alice", &out) {
        let want = Action::Notice {
            target: "alice".into(),
            text: "you are alice, account al\"ice".into(),
        };
        r.check("!whoami alice notice", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }
    let out = plugin.call("ferrix_on_message_v2", &msg("bob", "#lobby", "!whoami"));
    if r.outcome("!whoami bob", &out) {
        let want = Action::Notice {
            target: "bob".into(),
            text: "you are bob, account none".into(),
        };
        r.check(
            "!whoami bob (null account)",
            out.actions == vec![want],
            || format!("{:?}", out.actions),
        );
    }
    let out = plugin.call("ferrix_on_message_v2", &msg("zed", "#lobby", "!whoami"));
    if r.outcome("!whoami unknown", &out) {
        let want = Action::Notice {
            target: "zed".into(),
            text: "who are you?".into(),
        };
        r.check("!whoami unknown user", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }

    // !dice: random_bytes (scripted 0x2a = 42 → 42 % 6 + 1 = 1).
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", "!dice"));
    if r.outcome("!dice", &out) {
        let want = Action::Message {
            target: "#lobby".into(),
            text: "alice rolled 1".into(),
        };
        r.check("!dice message", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }

    // !members: channel_members → JSON array.
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", "!members"));
    if r.outcome("!members", &out) {
        let want = Action::Message {
            target: "#lobby".into(),
            text: "3 members, first: alice".into(),
        };
        r.check("!members message", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#empty", "!members"));
    if r.outcome("!members empty", &out) {
        let want = Action::Message {
            target: "#empty".into(),
            text: "0 members".into(),
        };
        r.check("!members empty channel", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }

    // Joins: welcome only in the configured channel (case-insensitive).
    let out = plugin.call(
        "ferrix_on_join",
        &json!({"nick":"carol","channel":"#Lobby"}).to_string(),
    );
    if r.outcome("join #Lobby", &out) {
        let want = Action::Notice {
            target: "carol".into(),
            text: "Welcome to #Lobby, carol!".into(),
        };
        r.check("join welcome", out.actions == vec![want], || {
            format!("{:?}", out.actions)
        });
    }
    let out = plugin.call(
        "ferrix_on_join",
        &json!({"nick":"carol","channel":"#other"}).to_string(),
    );
    if r.outcome("join #other", &out) {
        r.check(
            "join elsewhere silent",
            out.actions.is_empty() && !out.blocked,
            || format!("{out:?}"),
        );
    }

    // Timer: remembers the tick.
    let out = plugin.call(
        "ferrix_on_timer",
        &json!({"tick": 1234, "now_ms": 1_700_000_000_000_i64}).to_string(),
    );
    if r.outcome("timer", &out) {
        let tick = plugin.kv().get("last_tick").cloned();
        r.check(
            "timer kv last_tick",
            tick.as_deref() == Some("1234"),
            || format!("{tick:?}"),
        );
    }

    // Bot message: escapes in, escapes out, threading via msgid.
    let text = "say \"hi\" \\ \u{fc} \u{1f600}\ttab";
    let payload = r##"{"source":"alice","account":null,"target":"demobot","channel":"#lobby","private":false,"text":"say \"hi\" \\ \u00fc \ud83d\ude00\ttab","msgid":"abc123"}"##;
    let out = plugin.call("ferrix_on_bot_message", payload);
    if r.outcome("bot message (channel)", &out) {
        let ok = match out.actions.as_slice() {
            [Action::BotSay { request }] => {
                request.get("target") == Some(&json!("#lobby"))
                    && request.get("text") == Some(&json!(format!("echo: {text}")))
                    && request.get("reply_to") == Some(&json!("abc123"))
            }
            _ => false,
        };
        r.check("bot reply in channel", ok, || {
            format!("{:?} refused={:?}", out.actions, out.refused)
        });
    }
    let payload = json!({"source":"bob","account":"bob","target":"demobot","channel":null,"private":true,"text":"ping","msgid":null}).to_string();
    let out = plugin.call("ferrix_on_bot_message", &payload);
    if r.outcome("bot message (private)", &out) {
        let ok = match out.actions.as_slice() {
            [Action::BotSay { request }] => {
                request.get("target") == Some(&json!("bob"))
                    && request.get("text") == Some(&json!("echo: ping"))
                    && request.get("reply_to").is_none_or(Value::is_null)
            }
            _ => false,
        };
        r.check("bot reply in private", ok, || {
            format!("{:?} refused={:?}", out.actions, out.refused)
        });
    }

    // Tag-only messages (ABI 5): the bad word is "heck" by now. Tag names come
    // unescaped, and a tag without a value is null.
    let tagmsg = |tags: Value| json!({"source":"bob","target":"#lobby","tags":tags}).to_string();
    let out = plugin.call(
        "ferrix_on_tagmsg",
        &tagmsg(json!({"+draft/reply":"abc123","+draft/react":"what the \u{1f600} heck"})),
    );
    if r.outcome("tagmsg badword", &out) {
        r.check(
            "tagmsg badword blocks",
            out.blocked && out.reason.as_deref() == Some("watch your language, bob"),
            || format!("{out:?}"),
        );
    }
    // Client tags take up to 4094 bytes: the end counts too.
    let long = format!("{} heck", "x".repeat(4000));
    let out = plugin.call("ferrix_on_tagmsg", &tagmsg(json!({"+draft/react":long})));
    if r.outcome("tagmsg long reaction", &out) {
        r.check("tagmsg long reaction blocks", out.blocked, || {
            format!("{out:?}")
        });
    }
    for (what, tags) in [
        ("tagmsg plain reaction", json!({"+draft/react":"\u{1f600}"})),
        ("tagmsg tag without value", json!({"+draft/react":null})),
        ("tagmsg other tag", json!({"+typing":"heck"})),
        ("tagmsg without tags", json!({})),
    ] {
        let out = plugin.call("ferrix_on_tagmsg", &tagmsg(tags));
        if r.outcome(what, &out) {
            r.check(&format!("{what} allowed"), !out.blocked, || {
                format!("{out:?}")
            });
        }
    }

    // Bot status (ABI 5): booleans, and a reason that is null while connected.
    for (what, payload, want) in [
        (
            "bot status (up)",
            json!({"nick":"demobot","connected":true,"reason":null}),
            "demobot up",
        ),
        (
            "bot status (down)",
            json!({"nick":"demobot","connected":false,"reason":"Killed (alice (\"bye\"))"}),
            "demobot down: Killed (alice (\"bye\"))",
        ),
    ] {
        let out = plugin.call("ferrix_on_bot_status", &payload.to_string());
        if r.outcome(what, &out) {
            let status = plugin.kv().get("bot").cloned();
            r.check(
                &format!("{what} kv bot"),
                status.as_deref() == Some(want),
                || format!("{status:?}"),
            );
        }
    }

    // A command (ABI 6): the bot starts a workflow and ends it with the answer.
    // In a channel for all to see, about a channel to the bot alone, and in a
    // private message.
    let text = "say \"hi\" \\ \u{fc} \u{1f600}";
    for (what, context, channel, msgid, target) in [
        (
            "bot command (public)",
            "public",
            json!("#lobby"),
            json!("abc123"),
            "#lobby",
        ),
        (
            "bot command (private)",
            "private",
            json!("#lobby"),
            json!("abc124"),
            "alice",
        ),
        ("bot command (pm)", "pm", json!(null), json!(null), "alice"),
    ] {
        let payload = json!({"source":"alice","account":null,"context":context,"channel":channel,
            "command":"echo","options":{"text":text},"msgid":msgid});
        let out = plugin.call("ferrix_on_bot_command", &payload.to_string());
        if r.outcome(what, &out) {
            let ok = match out.actions.as_slice() {
                [Action::BotWorkflow { report }, Action::BotSay { request }] => {
                    let about = if context == "private" {
                        &channel
                    } else {
                        &Value::Null
                    };
                    report["workflow"] == "echo"
                        && report["state"] == "start"
                        && report["target"] == target
                        && report["trigger"] == msgid
                        && request["target"] == target
                        && request["text"] == format!("echo: {text}")
                        && request["reply_to"] == msgid
                        && request["channel_context"] == *about
                        && request["workflow"] == "echo"
                        && request["failed"] != true
                }
                _ => false,
            };
            r.check(&format!("{what} answer"), ok, || {
                format!("{:?} refused={:?}", out.actions, out.refused)
            });
        }
    }

    // Decisions about a workflow (ABI 6).
    let action = |action: &str, content: Value| {
        json!({"source":"alice","account":null,"operator":false,"target":"#lobby",
            "action":action,"workflow":"w.1~a","step":null,"content":content})
        .to_string()
    };
    let out = plugin.call("ferrix_on_bot_action", &action("cancel", json!(null)));
    if r.outcome("bot action cancel", &out) {
        let want = Action::BotWorkflow {
            report: json!({"workflow":"w.1~a","state":"cancelled"}),
        };
        r.check(
            "bot action cancel report",
            out.actions == vec![want],
            || format!("{:?} refused={:?}", out.actions, out.refused),
        );
    }
    for (what, payload, want) in [
        (
            "bot action input",
            action("input", json!("the \"red\" one")),
            "alice: input the \"red\" one",
        ),
        (
            "bot action approve",
            action("approve", json!(null)),
            "alice: approve",
        ),
    ] {
        let out = plugin.call("ferrix_on_bot_action", &payload);
        if r.outcome(what, &out) {
            let stored = plugin.kv().get("action").cloned();
            r.check(
                &format!("{what} kv action"),
                stored.as_deref() == Some(want) && out.actions.is_empty(),
                || format!("{stored:?} {:?}", out.actions),
            );
        }
    }

    // Unknown fields and odd spacing must be tolerated (the ABI promises new fields).
    let payload = "{ \"extra\" : {\"nested\": [1, {\"text\": \"nope\"}]} , \"source\" : \"alice\", \"target\":\"#lobby\",\"text\" : \"!dice\" }";
    let out = plugin.call("ferrix_on_message_v2", payload);
    if r.outcome("lenient JSON", &out) {
        let ok = matches!(out.actions.as_slice(), [Action::Message { text, .. }] if text.starts_with("alice rolled "));
        r.check("lenient JSON parsing", ok, || format!("{:?}", out.actions));
    }

    // The payload buffer must be reused: memory may not grow call after call.
    let big = "x".repeat(8 * 1024);
    for _ in 0..20 {
        plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", &big));
    }
    // An 8 KiB message (about the longest IRC line) must leave most of the
    // 5M fuel budget to the plugin's own logic.
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", &big));
    r.outcome("8 KiB message", &out);
    r.check(
        "8 KiB message under 2M fuel",
        out.fuel_used < 2_000_000,
        || format!("used {} fuel", out.fuel_used),
    );
    let before = plugin.memory_bytes();
    let mut trapped = None;
    for i in 0..2000 {
        let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", &big));
        r.max_fuel = r.max_fuel.max(out.fuel_used);
        if out.trap.is_some() {
            trapped = Some(format!("call {i}: {:?}", out.trap));
            break;
        }
    }
    r.check("2000 calls without a trap", trapped.is_none(), || {
        trapped.unwrap_or_default()
    });
    let after = plugin.memory_bytes();
    r.check("memory stays bounded", after == before, || {
        format!("grew from {before} to {after} bytes")
    });

    // A payload larger than the plugin's buffer must fail open, not crash
    // the instance: the next call still works.
    let huge = "y".repeat(300 * 1024);
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", &huge));
    r.check("oversized payload not blocked", !out.blocked, || {
        format!("{out:?}")
    });
    let out = plugin.call("ferrix_on_message_v2", &msg("alice", "#lobby", "oh heck"));
    r.outcome("after oversized payload", &out);
    r.check(
        "plugin still works after oversized payload",
        out.blocked,
        || format!("{out:?}"),
    );

    if r.failures.is_empty() {
        Ok((r.checks, r.max_fuel))
    } else {
        Err(r.failures)
    }
}
