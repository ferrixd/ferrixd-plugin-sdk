// The demo plugin (see examples/README.md) in C3.
module demo;
import ferrix;

// The commands of the bot (ABI 6).
const String COMMANDS = `{"commands":[{"name":"echo","description":"Say it again","contexts":["public","private","pm"],"options":[{"name":"text","type":"string","required":true}]}]}`;

fn int on_load(int ptr, int len) @export("ferrix_on_load")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	ferrix::log_at(INFO, ferrix::cat("demo loaded: api=", ferrix::itoa(ev.get("api").to_int()), " plugin=", ev.get("plugin").str()));
	String stored;
	long loads = ferrix::kv_get("loads", &stored) ? (Json){ stored }.to_int() : 0;
	ferrix::kv_set("loads", ferrix::itoa(loads + 1));
	ferrix::bot_commands(COMMANDS);
	return ferrix::ALLOW;
}

fn int on_message(int ptr, int len) @export("ferrix_on_message_v2")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String source = ev.get("source").str();
	String target = ev.get("target").str();
	String text = ev.get("text").str();
	String badword = ferrix::config_or("badword", "darn");
	if (badword.len > 0 && ferrix::contains(text, badword))
	{
		ferrix::set_reason(ferrix::cat("watch your language, ", source));
		return ferrix::BLOCK;
	}
	if (ferrix::starts_with(text, "!shout "))
	{
		ferrix::set_text(ferrix::to_upper_ascii(text[7:text.len - 7]));
	}
	else if (ferrix::eq(text, "!whoami"))
	{
		Json info;
		String reply = "who are you?";
		if (ferrix::user_info(source, &info))
		{
			reply = ferrix::cat("you are ", info.get("nick").str(), ", account ", info.get("account").str("none"));
		}
		ferrix::send_notice(source, reply);
	}
	else if (ferrix::eq(text, "!dice"))
	{
		char[1] r;
		ferrix::random_bytes(&r);
		ferrix::send_message(target, ferrix::cat(source, " rolled ", ferrix::itoa((long)(r[0] % 6) + 1)));
	}
	else if (ferrix::eq(text, "!members"))
	{
		Json members;
		ferrix::channel_members(target, &members);
		usz n = members.count();
		String reply = ferrix::cat(ferrix::itoa((long)n), " members");
		if (n > 0) reply = ferrix::cat(reply, ", first: ", members.at(0).str());
		ferrix::send_message(target, reply);
	}
	return ferrix::ALLOW;
}

fn int on_join(int ptr, int len) @export("ferrix_on_join")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String nick = ev.get("nick").str();
	String channel = ev.get("channel").str();
	if (ferrix::eq_fold_ascii(channel, ferrix::config_or("welcome_channel", "#lobby")))
	{
		ferrix::send_notice(nick, ferrix::cat("Welcome to ", channel, ", ", nick, "!"));
	}
	return ferrix::ALLOW;
}

fn int on_timer(int ptr, int len) @export("ferrix_on_timer")
{
	ferrix::begin();
	ferrix::kv_set("last_tick", ferrix::itoa(ferrix::payload(ptr, len).get("tick").to_int()));
	return ferrix::ALLOW;
}

fn int on_bot_message(int ptr, int len) @export("ferrix_on_bot_message")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	Json channel = ev.get("channel");
	String target = channel.is_string() ? channel.str() : ev.get("source").str();
	ferrix::bot_say(target, ferrix::cat("echo: ", ev.get("text").str()), ev.get("msgid").str());
	return ferrix::ALLOW;
}

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
fn int on_tagmsg(int ptr, int len) @export("ferrix_on_tagmsg")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String reaction = ev.get("tags").get("+draft/react").str();
	String badword = ferrix::config_or("badword", "darn");
	if (badword.len == 0 || !ferrix::contains(reaction, badword)) return ferrix::ALLOW;
	ferrix::set_reason(ferrix::cat("watch your language, ", ev.get("source").str()));
	return ferrix::BLOCK;
}

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
fn int on_bot_status(int ptr, int len) @export("ferrix_on_bot_status")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String nick = ev.get("nick").str();
	String status = ev.get("connected").to_bool()
		? ferrix::cat(nick, " up")
		: ferrix::cat(nick, " down: ", ev.get("reason").str("?"));
	ferrix::kv_set("bot", status);
	return ferrix::ALLOW;
}

// ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
// that it works on it, and ends that with the answer.
fn int on_bot_command(int ptr, int len) @export("ferrix_on_bot_command")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String context = ev.get("context").str();
	String channel = ev.get("channel").str();
	String msgid = ev.get("msgid").str();
	String target = ferrix::eq(context, "public") ? channel : ev.get("source").str();
	String trigger = msgid.len > 0 ? ferrix::cat(`,"trigger":`, ferrix::quote(msgid)) : "";
	ferrix::bot_workflow(ferrix::cat(`{"workflow":"echo","state":"start","target":`, ferrix::quote(target), trigger, "}"));
	ferrix::bot_say(target, ferrix::cat("echo: ", ev.get("options").get("text").str()), msgid,
		channel_context: ferrix::eq(context, "private") ? channel : "", workflow: "echo");
	return ferrix::ALLOW;
}

// ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it.
fn int on_bot_action(int ptr, int len) @export("ferrix_on_bot_action")
{
	ferrix::begin();
	Json ev = ferrix::payload(ptr, len);
	String action = ev.get("action").str();
	if (ferrix::eq(action, "cancel"))
	{
		ferrix::bot_workflow(ferrix::cat(`{"workflow":`, ferrix::quote(ev.get("workflow").str()), `,"state":"cancelled"}`));
		return ferrix::ALLOW;
	}
	Json content = ev.get("content");
	String words = content.is_string() ? ferrix::cat(" ", content.str()) : "";
	ferrix::kv_set("action", ferrix::cat(ev.get("source").str(), ": ", action, words));
	return ferrix::ALLOW;
}
