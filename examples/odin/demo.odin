// The demo plugin (see examples/README.md) in Odin.
package demo

import fx "ferrix:ferrix"

// The commands of the bot (ABI 6).
COMMANDS :: `{"commands":[{"name":"echo","description":"Say it again","contexts":["public","private","pm"],"options":[{"name":"text","type":"string","required":true}]}]}`

@(export, link_name = "ferrix_on_load")
on_load :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	fx.log_at(.Info, fx.cat("demo loaded: api=", fx.itoa(fx.to_int(fx.get(ev, "api"))), " plugin=", fx.str(fx.get(ev, "plugin"))))
	stored, found := fx.kv_get("loads")
	loads := fx.to_int(fx.Json(stored)) if found else 0
	fx.kv_set("loads", fx.itoa(loads + 1))
	fx.bot_commands(COMMANDS)
	return fx.ALLOW
}

@(export, link_name = "ferrix_on_message_v2")
on_message :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	source := fx.str(fx.get(ev, "source"))
	target := fx.str(fx.get(ev, "target"))
	text := fx.str(fx.get(ev, "text"))
	badword := fx.config_or("badword", "darn")
	if len(badword) > 0 && fx.contains(text, badword) {
		fx.set_reason(fx.cat("watch your language, ", source))
		return fx.BLOCK
	}
	switch {
	case fx.starts_with(text, "!shout "):
		fx.set_text(fx.to_upper_ascii(text[7:]))
	case text == "!whoami":
		info, ok := fx.user_info(source)
		reply := "who are you?"
		if ok {
			reply = fx.cat("you are ", fx.str(fx.get(info, "nick")), ", account ", fx.str(fx.get(info, "account"), "none"))
		}
		fx.send_notice(source, reply)
	case text == "!dice":
		r: [1]u8
		fx.random_bytes(r[:])
		fx.send_message(target, fx.cat(source, " rolled ", fx.itoa(i64(r[0] % 6 + 1))))
	case text == "!members":
		members, _ := fx.channel_members(target)
		n := fx.count(members)
		reply := fx.cat(fx.itoa(i64(n)), " members")
		if n > 0 {
			reply = fx.cat(reply, ", first: ", fx.str(fx.at(members, 0)))
		}
		fx.send_message(target, reply)
	}
	return fx.ALLOW
}

@(export, link_name = "ferrix_on_join")
on_join :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	nick := fx.str(fx.get(ev, "nick"))
	channel := fx.str(fx.get(ev, "channel"))
	if fx.equal_fold_ascii(channel, fx.config_or("welcome_channel", "#lobby")) {
		fx.send_notice(nick, fx.cat("Welcome to ", channel, ", ", nick, "!"))
	}
	return fx.ALLOW
}

@(export, link_name = "ferrix_on_timer")
on_timer :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	fx.kv_set("last_tick", fx.itoa(fx.to_int(fx.get(fx.payload(ptr, length), "tick"))))
	return fx.ALLOW
}

@(export, link_name = "ferrix_on_bot_message")
on_bot_message :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	channel := fx.get(ev, "channel")
	target := fx.str(channel) if fx.is_string(channel) else fx.str(fx.get(ev, "source"))
	fx.bot_say(target, fx.cat("echo: ", fx.str(fx.get(ev, "text"))), fx.str(fx.get(ev, "msgid")))
	return fx.ALLOW
}

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
@(export, link_name = "ferrix_on_tagmsg")
on_tagmsg :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	reaction := fx.str(fx.get(fx.get(ev, "tags"), "+draft/react"))
	badword := fx.config_or("badword", "darn")
	if len(badword) == 0 || !fx.contains(reaction, badword) {
		return fx.ALLOW
	}
	fx.set_reason(fx.cat("watch your language, ", fx.str(fx.get(ev, "source"))))
	return fx.BLOCK
}

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
@(export, link_name = "ferrix_on_bot_status")
on_bot_status :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	nick := fx.str(fx.get(ev, "nick"))
	status := fx.cat(nick, " up") if fx.to_bool(fx.get(ev, "connected")) else fx.cat(nick, " down: ", fx.str(fx.get(ev, "reason"), "?"))
	fx.kv_set("bot", status)
	return fx.ALLOW
}

// ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
// that it works on it, and ends that with the answer.
@(export, link_name = "ferrix_on_bot_command")
on_bot_command :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	place := fx.str(fx.get(ev, "context"))
	channel := fx.str(fx.get(ev, "channel"))
	msgid := fx.str(fx.get(ev, "msgid"))
	target := channel if place == "public" else fx.str(fx.get(ev, "source"))
	trigger := fx.cat(`,"trigger":`, fx.quote(msgid)) if len(msgid) > 0 else ""
	fx.bot_workflow(fx.cat(`{"workflow":"echo","state":"start","target":`, fx.quote(target), trigger, "}"))
	fx.bot_say(
		target,
		fx.cat("echo: ", fx.str(fx.get(fx.get(ev, "options"), "text"))),
		msgid,
		channel_context = channel if place == "private" else "",
		workflow = "echo",
	)
	return fx.ALLOW
}

// ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it.
@(export, link_name = "ferrix_on_bot_action")
on_bot_action :: proc "c" (ptr, length: i32) -> i32 {
	context = fx.begin()
	ev := fx.payload(ptr, length)
	action := fx.str(fx.get(ev, "action"))
	if action == "cancel" {
		fx.bot_workflow(fx.cat(`{"workflow":`, fx.quote(fx.str(fx.get(ev, "workflow"))), `,"state":"cancelled"}`))
		return fx.ALLOW
	}
	content := fx.get(ev, "content")
	words := fx.cat(" ", fx.str(content)) if fx.is_string(content) else ""
	fx.kv_set("action", fx.cat(fx.str(fx.get(ev, "source")), ": ", action, words))
	return fx.ALLOW
}
