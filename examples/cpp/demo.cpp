// The demo plugin (see examples/README.md) in C++.
#define FERRIX_IMPLEMENTATION
#include "ferrix.hpp"

using namespace ferrix;

FERRIX_HOOK(ferrix_on_load) {
    Json ev = Json::payload(ptr, len);
    log(Text<160>() << "demo loaded: api=" << ev["api"].as_int() << " plugin=" << ev["plugin"].string<64>());
    auto loads = kv_get<24>("loads");
    int64_t n = loads.found() ? ferrix_json_int(Str(loads.data, loads.len), 0) : 0;
    kv_set("loads", Text<24>() << n + 1);
    return FERRIX_ALLOW;
}

static Verdict on_message(Json ev) {
    auto source = ev["source"].string<128>();
    auto target = ev["target"].string<128>();
    static Text<2048> text;
    text = ev["text"].string<2048>();
    auto badword = config<128>("badword", "darn");

    if (!badword.str().empty() && text.str().contains(badword)) {
        set_reason(Text<256>() << "watch your language, " << source);
        return Verdict::Block;
    }
    Str t = text;
    if (t.starts_with("!shout ")) {
        Text<512> loud;
        Str rest = t.substr(7);
        for (int32_t i = 0; i < rest.len; i++) loud << ferrix_ascii_upper(rest.ptr[i]);
        set_text(loud);
    } else if (t == "!whoami") {
        auto info = user_info(source);
        Text<256> reply;
        if (info.found()) {
            Json who = info.json();
            reply << "you are " << who["nick"].string<64>() << ", account ";
            if (who["account"].is_string()) reply << who["account"].string<128>();
            else reply << "none";
        } else {
            reply << "who are you?";
        }
        send_notice(source, reply);
    } else if (t == "!dice") {
        unsigned char r = 0;
        random_bytes(&r, 1);
        send_message(target, Text<256>() << source << " rolled " << (r % 6 + 1));
    } else if (t == "!members") {
        static Answer<16384> members;
        members = channel_members<16384>(target);
        Json list = members.json();
        int32_t count = list.size();
        Text<256> reply;
        reply << count << " members";
        if (count > 0) reply << ", first: " << list[0].string<64>();
        send_message(target, reply);
    }
    return Verdict::Allow;
}

FERRIX_HOOK(ferrix_on_message_v2) { return static_cast<int32_t>(on_message(Json::payload(ptr, len))); }

FERRIX_HOOK(ferrix_on_join) {
    Json ev = Json::payload(ptr, len);
    auto nick = ev["nick"].string<64>();
    auto channel = ev["channel"].string<128>();
    if (channel.str().iequals(config<128>("welcome_channel", "#lobby")))
        send_notice(nick, Text<256>() << "Welcome to " << channel << ", " << nick << "!");
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_timer) {
    kv_set("last_tick", Text<24>() << Json::payload(ptr, len)["tick"].as_int());
    return FERRIX_ALLOW;
}

FERRIX_HOOK(ferrix_on_bot_message) {
    Json ev = Json::payload(ptr, len);
    Json channel = ev["channel"];
    auto target = (channel.is_string() ? channel : ev["source"]).string<128>();
    static Text<4200> reply;
    reply = Text<4200>("echo: ");
    reply << ev["text"].string<4096>();
    auto msgid = ev["msgid"].string<128>();
    bot_say(target, reply, msgid);
    return FERRIX_ALLOW;
}

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
FERRIX_HOOK(ferrix_on_tagmsg) {
    Json ev = Json::payload(ptr, len);
    // (A client may send up to 4094 bytes of tags.)
    auto reaction = ev["tags"]["+draft/react"].string<4096>();
    auto badword = config<128>("badword", "darn");
    if (badword.str().empty() || !reaction.str().contains(badword)) return FERRIX_ALLOW;
    set_reason(Text<256>() << "watch your language, " << ev["source"].string<128>());
    return FERRIX_BLOCK;
}

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
FERRIX_HOOK(ferrix_on_bot_status) {
    Json ev = Json::payload(ptr, len);
    Text<360> status;
    status << ev["nick"].string<64>();
    if (ev["connected"].as_bool()) status << " up";
    else if (ev["reason"].is_string()) status << " down: " << ev["reason"].string<256>();
    else status << " down: ?";
    kv_set("bot", status);
    return FERRIX_ALLOW;
}
