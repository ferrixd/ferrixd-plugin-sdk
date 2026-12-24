/// The demo plugin (see examples/README.md) in D (LDC, -betterC).
module demo;

import ferrix;

mixin FerrixAlloc;

extern (C) nothrow @nogc:

export int ferrix_on_load(int ptr, int len) {
    auto ev = payload(ptr, len);
    logAt(Level.info, cat("demo loaded: api=", ev["api"].toInt, " plugin=", ev["plugin"].str));
    bool found;
    auto stored = kvGet("loads", found);
    const loads = found ? Json(stored).toInt : 0;
    kvSet("loads", cat(loads + 1));
    return ALLOW;
}

export int ferrix_on_message_v2(int ptr, int len) {
    auto ev = payload(ptr, len);
    auto source = ev["source"].str;
    auto target = ev["target"].str;
    auto text = ev["text"].str;
    auto badword = configOr("badword", "darn");
    if (badword.length && text.contains(badword)) {
        setReason(cat("watch your language, ", source));
        return BLOCK;
    }
    if (text.startsWith("!shout ")) {
        setText(toUpperAscii(text[7 .. $]));
    } else if (text == "!whoami") {
        bool found;
        auto info = userInfo(source, found);
        sendNotice(source, found
            ? cat("you are ", info["nick"].str, ", account ", info["account"].str("none"))
            : "who are you?");
    } else if (text == "!dice") {
        ubyte[1] r;
        randomBytes(r[]);
        sendMessage(target, cat(source, " rolled ", r[0] % 6 + 1));
    } else if (text == "!members") {
        bool found;
        auto members = channelMembers(target, found);
        const n = members.length;
        sendMessage(target, n ? cat(n, " members, first: ", members[0].str) : cat(n, " members"));
    }
    return ALLOW;
}

export int ferrix_on_join(int ptr, int len) {
    auto ev = payload(ptr, len);
    auto nick = ev["nick"].str;
    auto channel = ev["channel"].str;
    if (equalsIgnoreCase(channel, configOr("welcome_channel", "#lobby")))
        sendNotice(nick, cat("Welcome to ", channel, ", ", nick, "!"));
    return ALLOW;
}

export int ferrix_on_timer(int ptr, int len) {
    kvSet("last_tick", cat(payload(ptr, len)["tick"].toInt));
    return ALLOW;
}

export int ferrix_on_bot_message(int ptr, int len) {
    auto ev = payload(ptr, len);
    auto channel = ev["channel"];
    auto target = channel.isString ? channel.str : ev["source"].str;
    botSay(target, cat("echo: ", ev["text"].str), ev["msgid"].str);
    return ALLOW;
}

/// ABI 5 (ferrixd 1.16): messages that consist of tags only.
export int ferrix_on_tagmsg(int ptr, int len) {
    auto ev = payload(ptr, len);
    auto reaction = ev["tags"]["+draft/react"].str;
    auto badword = configOr("badword", "darn");
    if (!badword.length || !reaction.contains(badword)) return ALLOW;
    setReason(cat("watch your language, ", ev["source"].str));
    return BLOCK;
}

/// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
export int ferrix_on_bot_status(int ptr, int len) {
    auto ev = payload(ptr, len);
    auto nick = ev["nick"].str;
    kvSet("bot", ev["connected"].toBool ? cat(nick, " up") : cat(nick, " down: ", ev["reason"].str("?")));
    return ALLOW;
}
