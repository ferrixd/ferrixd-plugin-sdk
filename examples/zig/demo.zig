//! The demo plugin (see examples/README.md) in Zig.
const std = @import("std");
const fx = @import("ferrix");

comptime {
    fx.exportHook("ferrix_on_load", onLoad);
    fx.exportHook("ferrix_on_message_v2", onMessage);
    fx.exportHook("ferrix_on_join", onJoin);
    fx.exportHook("ferrix_on_timer", onTimer);
    fx.exportHook("ferrix_on_bot_message", onBotMessage);
    fx.exportHook("ferrix_on_tagmsg", onTagmsg);
    fx.exportHook("ferrix_on_bot_status", onBotStatus);
    fx.exportHook("ferrix_on_bot_command", onBotCommand);
    fx.exportHook("ferrix_on_bot_action", onBotAction);
}

/// The commands of the bot (ABI 6).
const commands =
    \\{"commands":[{"name":"echo","description":"Say it again","contexts":["public","private","pm"],"options":[{"name":"text","type":"string","required":true}]}]}
;

fn onLoad(ev: fx.Json) void {
    fx.logAt(.info, fx.fmt("demo loaded: api={d} plugin={s}", .{ ev.get("api").int() orelse 0, ev.get("plugin").str("") }));
    const loads = if (fx.kvGet("loads")) |v| std.fmt.parseInt(i64, v, 10) catch 0 else 0;
    _ = fx.kvSet("loads", fx.fmt("{d}", .{loads + 1}));
    _ = fx.botCommands(commands);
}

fn onMessage(ev: fx.Json) fx.Verdict {
    const source = ev.get("source").str("");
    const target = ev.get("target").str("");
    const text = ev.get("text").str("");
    const badword = fx.configOr("badword", "darn");
    if (badword.len > 0 and fx.contains(text, badword)) {
        fx.setReason(fx.fmt("watch your language, {s}", .{source}));
        return .block;
    }
    if (std.mem.startsWith(u8, text, "!shout ")) {
        const rest = text["!shout ".len..];
        const loud = fx.arena().alloc(u8, rest.len) catch return .allow;
        fx.setText(std.ascii.upperString(loud, rest));
    } else if (std.mem.eql(u8, text, "!whoami")) {
        const reply = if (fx.userInfo(source)) |info|
            fx.fmt("you are {s}, account {s}", .{ info.get("nick").str(""), info.get("account").str("none") })
        else
            "who are you?";
        _ = fx.sendNotice(source, reply);
    } else if (std.mem.eql(u8, text, "!dice")) {
        var b: [1]u8 = .{0};
        _ = fx.randomBytes(&b);
        _ = fx.sendMessage(target, fx.fmt("{s} rolled {d}", .{ source, b[0] % 6 + 1 }));
    } else if (std.mem.eql(u8, text, "!members")) {
        const members = fx.channelMembers(target) orelse fx.Json.of("[]");
        const n = members.count();
        const reply = if (n > 0)
            fx.fmt("{d} members, first: {s}", .{ n, members.at(0).str("") })
        else
            fx.fmt("{d} members", .{n});
        _ = fx.sendMessage(target, reply);
    }
    return .allow;
}

fn onJoin(ev: fx.Json) void {
    const nick = ev.get("nick").str("");
    const channel = ev.get("channel").str("");
    if (std.ascii.eqlIgnoreCase(channel, fx.configOr("welcome_channel", "#lobby")))
        _ = fx.sendNotice(nick, fx.fmt("Welcome to {s}, {s}!", .{ channel, nick }));
}

fn onTimer(ev: fx.Json) void {
    _ = fx.kvSet("last_tick", fx.fmt("{d}", .{ev.get("tick").int() orelse 0}));
}

fn onBotMessage(ev: fx.Json) void {
    const target = ev.get("channel").string() orelse ev.get("source").str("");
    _ = fx.botSay(.{
        .target = target,
        .text = fx.fmt("echo: {s}", .{ev.get("text").str("")}),
        .reply_to = ev.get("msgid").string(),
    });
}

/// ABI 5 (ferrixd 1.16): messages that consist of tags only.
fn onTagmsg(ev: fx.Json) fx.Verdict {
    const reaction = ev.get("tags").get("+draft/react").str("");
    const badword = fx.configOr("badword", "darn");
    if (badword.len == 0 or !fx.contains(reaction, badword)) return .allow;
    fx.setReason(fx.fmt("watch your language, {s}", .{ev.get("source").str("")}));
    return .block;
}

/// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
fn onBotStatus(ev: fx.Json) void {
    const nick = ev.get("nick").str("");
    const status = if (ev.get("connected").boolean() orelse false)
        fx.fmt("{s} up", .{nick})
    else
        fx.fmt("{s} down: {s}", .{ nick, ev.get("reason").str("?") });
    _ = fx.kvSet("bot", status);
}

/// ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
/// that it works on it, and ends that with the answer.
fn onBotCommand(ev: fx.Json) void {
    const context = ev.get("context").str("");
    const channel = ev.get("channel").string();
    const msgid = ev.get("msgid").string();
    const source = ev.get("source").str("");
    const target = if (std.mem.eql(u8, context, "public")) channel orelse source else source;
    const trigger = if (msgid) |id| fx.fmt(",\"trigger\":{s}", .{fx.quote(id)}) else "";
    _ = fx.botWorkflow(fx.fmt("{{\"workflow\":\"echo\",\"state\":\"start\",\"target\":{s}{s}}}", .{ fx.quote(target), trigger }));
    _ = fx.botSay(.{
        .target = target,
        .text = fx.fmt("echo: {s}", .{ev.get("options").get("text").str("")}),
        .reply_to = msgid,
        .channel_context = if (std.mem.eql(u8, context, "private")) channel else null,
        .workflow = "echo",
    });
}

/// ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it.
fn onBotAction(ev: fx.Json) void {
    const action = ev.get("action").str("");
    if (std.mem.eql(u8, action, "cancel")) {
        _ = fx.botWorkflow(fx.fmt("{{\"workflow\":{s},\"state\":\"cancelled\"}}", .{fx.quote(ev.get("workflow").str(""))}));
        return;
    }
    const source = ev.get("source").str("");
    const decision = if (ev.get("content").string()) |content|
        fx.fmt("{s}: {s} {s}", .{ source, action, content })
    else
        fx.fmt("{s}: {s}", .{ source, action });
    _ = fx.kvSet("action", decision);
}
