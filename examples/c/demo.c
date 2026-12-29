/* The demo plugin (see examples/README.md) in C. */
#define FERRIX_IMPLEMENTATION
#include "ferrix.h"

static char scratch[512];

/* The commands of the bot (ABI 6). */
#define COMMANDS \
    "{\"commands\":[{\"name\":\"echo\",\"description\":\"Say it again\",\"contexts\":[\"public\",\"private\",\"pm\"]," \
    "\"options\":[{\"name\":\"text\",\"type\":\"string\",\"required\":true}]}]}"

FERRIX_HOOK(ferrix_on_load) {
    ferrix_str ev = ferrix_payload(ptr, len);
    char plugin[64], line[160], count[24];
    ferrix_json_get_string(ev, "plugin", plugin, sizeof plugin);
    ferrix_buf b = ferrix_buf_init(line, sizeof line);
    ferrix_buf_puts(&b, "demo loaded: api=");
    ferrix_buf_puti(&b, ferrix_json_int(ferrix_json_get(ev, "api"), 0));
    ferrix_buf_puts(&b, " plugin=");
    ferrix_buf_puts(&b, plugin);
    ferrix_log_at(FERRIX_INFO, line);

    int64_t loads = 0;
    if (ferrix_kv_get("loads", count, sizeof count) > 0) loads = ferrix_json_int(ferrix_cstr(count), 0);
    b = ferrix_buf_init(count, sizeof count);
    ferrix_buf_puti(&b, loads + 1);
    ferrix_kv_set_str("loads", count);
    ferrix_bot_commands(COMMANDS);
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_message_v2) {
    ferrix_str ev = ferrix_payload(ptr, len);
    static char source[128], target[128], text[2048], badword[128], out[600];
    ferrix_json_get_string(ev, "source", source, sizeof source);
    ferrix_json_get_string(ev, "target", target, sizeof target);
    int32_t tlen = ferrix_json_get_string(ev, "text", text, sizeof text);
    ferrix_str t = { text, tlen < 0 ? 0 : tlen };
    ferrix_buf b = ferrix_buf_init(out, sizeof out);

    ferrix_config_or("badword", "darn", badword, sizeof badword);
    if (badword[0] && ferrix_str_find(t, ferrix_cstr(badword)) >= 0) {
        ferrix_buf_puts(&b, "watch your language, ");
        ferrix_buf_puts(&b, source);
        ferrix_set_reason(out);
        return FERRIX_BLOCK;
    }
    if (ferrix_str_starts_with(t, "!shout ")) {
        for (int32_t i = 7; i < t.len; i++) ferrix_buf_putc(&b, ferrix_ascii_upper(t.ptr[i]));
        ferrix_set_text(out);
    } else if (ferrix_str_eq(t, "!whoami")) {
        if (ferrix_user_info(source, scratch, sizeof scratch) >= 0) {
            char nick[64], account[128];
            ferrix_str info = ferrix_cstr(scratch);
            ferrix_json_get_string(info, "nick", nick, sizeof nick);
            ferrix_buf_puts(&b, "you are ");
            ferrix_buf_puts(&b, nick);
            ferrix_buf_puts(&b, ", account ");
            ferrix_buf_puts(&b, ferrix_json_get_string(info, "account", account, sizeof account) >= 0 ? account : "none");
        } else {
            ferrix_buf_puts(&b, "who are you?");
        }
        ferrix_send_notice(source, out);
    } else if (ferrix_str_eq(t, "!dice")) {
        unsigned char r = 0;
        ferrix_random_bytes(&r, 1);
        ferrix_buf_puts(&b, source);
        ferrix_buf_puts(&b, " rolled ");
        ferrix_buf_puti(&b, r % 6 + 1);
        ferrix_send_message(target, out);
    } else if (ferrix_str_eq(t, "!members")) {
        static char members[16 * 1024];
        int32_t n = ferrix_channel_members(target, members, sizeof members);
        ferrix_str arr = ferrix_cstr(n >= 0 && n < (int32_t)sizeof members ? members : "[]");
        int32_t count = ferrix_json_count(arr);
        ferrix_buf_puti(&b, count);
        ferrix_buf_puts(&b, " members");
        if (count > 0) {
            char first[64];
            ferrix_json_string(ferrix_json_at(arr, 0), first, sizeof first);
            ferrix_buf_puts(&b, ", first: ");
            ferrix_buf_puts(&b, first);
        }
        ferrix_send_message(target, out);
    }
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_join) {
    ferrix_str ev = ferrix_payload(ptr, len);
    char nick[64], channel[128], welcome[128], out[256];
    ferrix_json_get_string(ev, "nick", nick, sizeof nick);
    ferrix_json_get_string(ev, "channel", channel, sizeof channel);
    ferrix_config_or("welcome_channel", "#lobby", welcome, sizeof welcome);
    if (ferrix_str_ieq(ferrix_cstr(channel), ferrix_cstr(welcome))) {
        ferrix_buf b = ferrix_buf_init(out, sizeof out);
        ferrix_buf_puts(&b, "Welcome to ");
        ferrix_buf_puts(&b, channel);
        ferrix_buf_puts(&b, ", ");
        ferrix_buf_puts(&b, nick);
        ferrix_buf_putc(&b, '!');
        ferrix_send_notice(nick, out);
    }
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_timer) {
    ferrix_str ev = ferrix_payload(ptr, len);
    char tick[24];
    ferrix_buf b = ferrix_buf_init(tick, sizeof tick);
    ferrix_buf_puti(&b, ferrix_json_int(ferrix_json_get(ev, "tick"), 0));
    ferrix_kv_set_str("last_tick", tick);
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_bot_message) {
    ferrix_str ev = ferrix_payload(ptr, len);
    static char target[128], text[4096], reply[4200], msgid[128];
    if (ferrix_json_get_string(ev, "channel", target, sizeof target) < 0)
        ferrix_json_get_string(ev, "source", target, sizeof target);
    ferrix_json_get_string(ev, "text", text, sizeof text);
    bool threaded = ferrix_json_get_string(ev, "msgid", msgid, sizeof msgid) >= 0;
    ferrix_buf b = ferrix_buf_init(reply, sizeof reply);
    ferrix_buf_puts(&b, "echo: ");
    ferrix_buf_puts(&b, text);
    ferrix_bot_say(ferrix_cstr(target), ferrix_cstr(reply), threaded ? msgid : 0, false);
    return FERRIX_ALLOW;
}

/* ABI 5 (ferrixd 1.16): messages that consist of tags only. */
FERRIX_HOOK(ferrix_on_tagmsg) {
    ferrix_str ev = ferrix_payload(ptr, len);
    /* (A client may send up to 4094 bytes of tags.) */
    static char source[128], reaction[4096], badword[128], out[256];
    ferrix_config_or("badword", "darn", badword, sizeof badword);
    int32_t rlen = ferrix_json_get_string(ferrix_json_get(ev, "tags"), "+draft/react", reaction, sizeof reaction);
    if (rlen < 0 || !badword[0] || ferrix_str_find(ferrix_cstr(reaction), ferrix_cstr(badword)) < 0) return FERRIX_ALLOW;
    ferrix_json_get_string(ev, "source", source, sizeof source);
    ferrix_buf b = ferrix_buf_init(out, sizeof out);
    ferrix_buf_puts(&b, "watch your language, ");
    ferrix_buf_puts(&b, source);
    ferrix_set_reason(out);
    return FERRIX_BLOCK;
}

/* ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away. */
FERRIX_HOOK(ferrix_on_bot_status) {
    ferrix_str ev = ferrix_payload(ptr, len);
    char nick[64], reason[256], status[360];
    ferrix_json_get_string(ev, "nick", nick, sizeof nick);
    ferrix_buf b = ferrix_buf_init(status, sizeof status);
    ferrix_buf_puts(&b, nick);
    if (ferrix_json_bool(ferrix_json_get(ev, "connected"), false)) {
        ferrix_buf_puts(&b, " up");
    } else {
        ferrix_buf_puts(&b, " down: ");
        ferrix_buf_puts(&b, ferrix_json_get_string(ev, "reason", reason, sizeof reason) >= 0 ? reason : "?");
    }
    ferrix_kv_set_str("bot", status);
    return FERRIX_ALLOW;
}

/* ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
 * that it works on it, and ends that with the answer. */
FERRIX_HOOK(ferrix_on_bot_command) {
    ferrix_str ev = ferrix_payload(ptr, len);
    static char context[16], target[128], channel[128], msgid[128], text[4096], reply[4200], report[1024];
    ferrix_json_get_string(ev, "context", context, sizeof context);
    bool in_channel = ferrix_json_get_string(ev, "channel", channel, sizeof channel) >= 0;
    bool threaded = ferrix_json_get_string(ev, "msgid", msgid, sizeof msgid) >= 0;
    bool public_call = ferrix_str_eq(ferrix_cstr(context), "public");
    ferrix_json_get_string(ev, public_call ? "channel" : "source", target, sizeof target);
    ferrix_json_get_string(ferrix_json_get(ev, "options"), "text", text, sizeof text);

    ferrix_buf b = ferrix_buf_init(report, sizeof report);
    ferrix_buf_puts(&b, "{\"workflow\":\"echo\",\"state\":\"start\",\"target\":");
    ferrix_buf_json_string(&b, ferrix_cstr(target));
    if (threaded) {
        ferrix_buf_puts(&b, ",\"trigger\":");
        ferrix_buf_json_string(&b, ferrix_cstr(msgid));
    }
    ferrix_buf_putc(&b, '}');
    ferrix_bot_workflow(report);

    b = ferrix_buf_init(reply, sizeof reply);
    ferrix_buf_puts(&b, "echo: ");
    ferrix_buf_puts(&b, text);
    ferrix_bot_message m = {0};
    m.target = ferrix_cstr(target);
    m.text = ferrix_cstr(reply);
    m.reply_to = threaded ? msgid : 0;
    m.channel_context = in_channel && !public_call ? channel : 0;
    m.workflow = "echo";
    ferrix_bot_reply(&m);
    return FERRIX_ALLOW;
}

/* ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it. */
FERRIX_HOOK(ferrix_on_bot_action) {
    ferrix_str ev = ferrix_payload(ptr, len);
    static char source[128], action[16], workflow[128], content[1100], out[1400];
    ferrix_json_get_string(ev, "action", action, sizeof action);
    ferrix_buf b = ferrix_buf_init(out, sizeof out);
    if (ferrix_str_eq(ferrix_cstr(action), "cancel")) {
        ferrix_json_get_string(ev, "workflow", workflow, sizeof workflow);
        ferrix_buf_puts(&b, "{\"workflow\":");
        ferrix_buf_json_string(&b, ferrix_cstr(workflow));
        ferrix_buf_puts(&b, ",\"state\":\"cancelled\"}");
        ferrix_bot_workflow(out);
        return FERRIX_ALLOW;
    }
    ferrix_json_get_string(ev, "source", source, sizeof source);
    ferrix_buf_puts(&b, source);
    ferrix_buf_puts(&b, ": ");
    ferrix_buf_puts(&b, action);
    if (ferrix_json_get_string(ev, "content", content, sizeof content) >= 0) {
        ferrix_buf_putc(&b, ' ');
        ferrix_buf_puts(&b, content);
    }
    ferrix_kv_set_str("action", out);
    return FERRIX_ALLOW;
}
