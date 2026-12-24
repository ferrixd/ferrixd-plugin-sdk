// The demo plugin (see examples/README.md) in AssemblyScript.
import * as fx from "ferrixd-plugin/assembly";
export { alloc } from "ferrixd-plugin/assembly";

export function ferrix_on_load(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  fx.logAt(fx.INFO, "demo loaded: api=" + ev.get("api").int().toString() + " plugin=" + ev.get("plugin").str());
  const stored = fx.kvGet("loads");
  const loads: i64 = stored === null ? 0 : fx.Json.of(stored).int();
  fx.kvSet("loads", (loads + 1).toString());
  return fx.ALLOW;
}

export function ferrix_on_message_v2(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  const source = ev.get("source").str();
  const target = ev.get("target").str();
  const text = ev.get("text").str();
  const badword = fx.configOr("badword", "darn");
  if (badword.length > 0 && text.includes(badword)) {
    fx.setReason("watch your language, " + source);
    return fx.BLOCK;
  }
  if (text.startsWith("!shout ")) {
    fx.setText(fx.asciiUpper(text.substring(7)));
  } else if (text == "!whoami") {
    const info = fx.userInfo(source);
    let reply = "who are you?";
    if (info !== null) reply = "you are " + info.get("nick").str() + ", account " + info.get("account").str("none");
    fx.sendNotice(source, reply);
  } else if (text == "!dice") {
    const r = fx.randomBytes(1);
    const roll = r.length > 0 ? <i32>r[0] % 6 + 1 : 1;
    fx.sendMessage(target, source + " rolled " + roll.toString());
  } else if (text == "!members") {
    const members = fx.channelMembers(target);
    const n = members === null ? 0 : members.length;
    let reply = n.toString() + " members";
    if (members !== null && n > 0) reply += ", first: " + members.at(0).str();
    fx.sendMessage(target, reply);
  }
  return fx.ALLOW;
}

export function ferrix_on_join(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  const nick = ev.get("nick").str();
  const channel = ev.get("channel").str();
  if (fx.asciiEqualsIgnoreCase(channel, fx.configOr("welcome_channel", "#lobby"))) {
    fx.sendNotice(nick, "Welcome to " + channel + ", " + nick + "!");
  }
  return fx.ALLOW;
}

export function ferrix_on_timer(ptr: i32, len: i32): i32 {
  fx.kvSet("last_tick", fx.payload(ptr, len).get("tick").int().toString());
  return fx.ALLOW;
}

export function ferrix_on_bot_message(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  const channel = ev.get("channel");
  const target = channel.isString ? channel.str() : ev.get("source").str();
  fx.botSay(target, "echo: " + ev.get("text").str(), ev.get("msgid").str());
  return fx.ALLOW;
}

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
export function ferrix_on_tagmsg(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  const reaction = ev.get("tags").get("+draft/react").str();
  const badword = fx.configOr("badword", "darn");
  if (badword.length == 0 || !reaction.includes(badword)) return fx.ALLOW;
  fx.setReason("watch your language, " + ev.get("source").str());
  return fx.BLOCK;
}

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
export function ferrix_on_bot_status(ptr: i32, len: i32): i32 {
  const ev = fx.payload(ptr, len);
  const state = ev.get("connected").bool() ? " up" : " down: " + ev.get("reason").str("?");
  fx.kvSet("bot", ev.get("nick").str() + state);
  return fx.ALLOW;
}
