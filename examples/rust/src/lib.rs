//! The demo plugin (see `examples/README.md`) in Rust.

use ferrixd_plugin::{self as fx, BotReply, BotSay, Json, Level, Verdict, json};

/// The commands of the bot (ABI 6).
const COMMANDS: &str = r#"{"commands":[{"name":"echo","description":"Say it again","contexts":["public","private","pm"],"options":[{"name":"text","type":"string","required":true}]}]}"#;

fx::hook!(ferrix_on_load, |ev| {
    let api = ev.get("api").as_i64().unwrap_or(0);
    fx::log_at(
        Level::Info,
        &format!("demo loaded: api={api} plugin={}", ev.str("plugin")),
    );
    let loads: i64 = fx::kv_get_string("loads")
        .and_then(|v| v.parse().ok())
        .unwrap_or(0);
    fx::kv_set("loads", (loads + 1).to_string());
    fx::bot_commands(COMMANDS);
});

fx::hook!(ferrix_on_message_v2, |ev| on_message(ev));

fn on_message(ev: &Json) -> Verdict {
    let (source, target, text) = (ev.str("source"), ev.str("target"), ev.str("text"));
    let badword = fx::config_or("badword", "darn");
    if !badword.is_empty() && text.contains(&badword) {
        fx::set_reason(&format!("watch your language, {source}"));
        return Verdict::Block;
    }
    if let Some(rest) = text.strip_prefix("!shout ") {
        fx::set_text(&rest.to_ascii_uppercase());
    } else if text == "!whoami" {
        let reply = match fx::user_info(source) {
            Some(info) => format!(
                "you are {}, account {}",
                info.str("nick"),
                info.opt_str("account").unwrap_or("none")
            ),
            None => "who are you?".to_owned(),
        };
        fx::send_notice(source, &reply);
    } else if text == "!dice" {
        let mut b = [0u8; 1];
        fx::random_bytes(&mut b);
        fx::send_message(target, &format!("{source} rolled {}", b[0] % 6 + 1));
    } else if text == "!members" {
        let members = fx::channel_members(target).unwrap_or_default();
        let reply = match members.first() {
            Some(first) => format!("{} members, first: {first}", members.len()),
            None => "0 members".to_owned(),
        };
        fx::send_message(target, &reply);
    }
    Verdict::Allow
}

fx::hook!(ferrix_on_join, |ev| {
    let (nick, channel) = (ev.str("nick"), ev.str("channel"));
    if channel.eq_ignore_ascii_case(&fx::config_or("welcome_channel", "#lobby")) {
        fx::send_notice(nick, &format!("Welcome to {channel}, {nick}!"));
    }
});

fx::hook!(ferrix_on_timer, |ev| {
    fx::kv_set(
        "last_tick",
        ev.get("tick").as_i64().unwrap_or(0).to_string(),
    );
});

fx::hook!(ferrix_on_bot_message, |ev| {
    let target = ev.opt_str("channel").unwrap_or(ev.str("source"));
    fx::bot_say(&BotSay {
        target,
        text: &format!("echo: {}", ev.str("text")),
        reply_to: ev.opt_str("msgid"),
        notice: false,
    });
});

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
fx::hook!(ferrix_on_tagmsg, |ev| {
    let badword = fx::config_or("badword", "darn");
    let reaction = ev.get("tags").str("+draft/react");
    if !badword.is_empty() && reaction.contains(&badword) {
        fx::set_reason(&format!("watch your language, {}", ev.str("source")));
        return Verdict::Block;
    }
    Verdict::Allow
});

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
fx::hook!(ferrix_on_bot_status, |ev| {
    let status = if ev.get("connected").as_bool().unwrap_or(false) {
        format!("{} up", ev.str("nick"))
    } else {
        format!(
            "{} down: {}",
            ev.str("nick"),
            ev.opt_str("reason").unwrap_or("?")
        )
    };
    fx::kv_set("bot", status);
});

// ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
// that it works on it, and ends that with the answer.
fx::hook!(ferrix_on_bot_command, |ev| {
    let (source, context) = (ev.str("source"), ev.str("context"));
    let (channel, msgid) = (ev.opt_str("channel"), ev.opt_str("msgid"));
    let target = match (context, channel) {
        ("public", Some(channel)) => channel,
        _ => source,
    };
    let start = json::object([
        ("workflow", "echo".into()),
        ("state", "start".into()),
        ("target", target.into()),
        ("trigger", msgid.into()),
    ]);
    fx::bot_workflow(&start.to_json());
    let text = format!("echo: {}", ev.get("options").str("text"));
    let about = channel.filter(|_| context == "private");
    fx::bot_reply(
        &BotReply::new(target, &text)
            .reply_to(msgid)
            .channel_context(about)
            .workflow("echo"),
    );
});

// ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it.
fx::hook!(ferrix_on_bot_action, |ev| {
    let action = ev.str("action");
    if action == "cancel" {
        let report = json::object([
            ("workflow", ev.str("workflow").into()),
            ("state", "cancelled".into()),
        ]);
        fx::bot_workflow(&report.to_json());
        return;
    }
    let mut decision = format!("{}: {action}", ev.str("source"));
    if let Some(content) = ev.opt_str("content") {
        decision.push(' ');
        decision.push_str(content);
    }
    fx::kv_set("action", decision);
});
