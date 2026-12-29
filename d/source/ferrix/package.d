/++
 D SDK for ferrixd WASM plugins (ABI 6), for LDC in `-betterC` mode (no GC,
 no druntime, no libc, no WASI).

 ---
 import ferrix;
 mixin FerrixAlloc;   // exactly once per plugin

 export extern (C) int ferrix_on_join(int ptr, int len) {
     auto ev = payload(ptr, len);
     log(cat("join: ", ev["nick"].str));
     return ALLOW;
 }
 ---

 Build: `ldc2 -mtriple=wasm32-unknown-unknown-wasm -betterC -O -release
 -mattr=+bulk-memory -L--no-entry -L--export-dynamic -I<sdk>/d/source plugin.d <sdk>/d/source/ferrix/*.d`

 Strings produced by the SDK (decoded JSON, `cat`, query answers) live in a
 per-call arena that is reset when the next hook starts: copy anything you
 keep across calls into your own storage or the KV store.
+/
module ferrix;

public import ferrix.raw;

nothrow @nogc:

enum int ABI = 6;
enum int ALLOW = 0;
enum int BLOCK = 1;

enum Level : int { debug_ = 0, info = 1, warn = 2, error = 3 }

/// Payload buffer size (raise with -version or edit; oversized payloads fail open).
enum size_t PAYLOAD_CAP = 64 * 1024;
/// Per-call scratch arena.
enum size_t ARENA_CAP = 256 * 1024;

__gshared ubyte[PAYLOAD_CAP] payloadBuf;
__gshared ubyte[ARENA_CAP] arenaBuf;
__gshared size_t arenaTop;
__gshared int lastPayloadPtr = -1;

/// Defines the `alloc` export. Mix in exactly once.
mixin template FerrixAlloc() {
    export extern (C) int alloc(int len) nothrow @nogc {
        return ferrix.ferrixAlloc(len);
    }
}

int ferrixAlloc(int len) {
    arenaTop = 0; // a new hook call is about to start
    if (len < 0 || len > PAYLOAD_CAP) return 0x7fffffff;
    return cast(int) cast(size_t) payloadBuf.ptr;
}

/// Allocate `n` bytes from the per-call arena (null when exhausted).
char[] scratch(size_t n) {
    if (arenaTop + n > ARENA_CAP) return null;
    auto s = cast(char[]) arenaBuf[arenaTop .. arenaTop + n];
    arenaTop += n;
    return s;
}

/// Shrink the most recent `scratch` allocation to `used` bytes.
private void giveBack(char[] buf, size_t used) {
    if (buf.ptr + buf.length == cast(char*) arenaBuf.ptr + arenaTop) arenaTop -= buf.length - used;
}

/// The raw payload of the current hook call.
const(char)[] payloadText(int ptr, int len) {
    if (len <= 0) return null;
    return (cast(const(char)*) cast(size_t) ptr)[0 .. len];
}

/// The payload as JSON.
Json payload(int ptr, int len) {
    return Json(payloadText(ptr, len));
}

// ------------------------------------------------------------------ text

private size_t intLen(long v) {
    size_t n = v < 0 ? 2 : 1;
    ulong u = v < 0 ? -cast(ulong) v : cast(ulong) v;
    while (u >= 10) { u /= 10; n++; }
    return n;
}

private size_t putInt(char[] dst, long v) {
    char[24] tmp;
    size_t n = 0;
    ulong u = v < 0 ? -cast(ulong) v : cast(ulong) v;
    do { tmp[n++] = cast(char)('0' + u % 10); u /= 10; } while (u);
    size_t i = 0;
    if (v < 0) dst[i++] = '-';
    while (n) dst[i++] = tmp[--n];
    return i;
}

/// Concatenate strings, characters and integers into the arena.
const(char)[] cat(Args...)(Args args) {
    size_t total = 0;
    foreach (a; args) {
        static if (is(typeof(a) : const(char)[])) total += a.length;
        else static if (is(typeof(a) == char)) total += 1;
        else static if (is(typeof(a) : long)) total += intLen(a);
        else static assert(0, "cat: unsupported argument type " ~ typeof(a).stringof);
    }
    auto buf = scratch(total);
    if (buf is null) return null;
    size_t i = 0;
    foreach (a; args) {
        static if (is(typeof(a) : const(char)[])) { buf[i .. i + a.length] = a[]; i += a.length; }
        else static if (is(typeof(a) == char)) buf[i++] = a;
        else i += putInt(buf[i .. $], a);
    }
    return buf[0 .. i];
}

bool startsWith(const(char)[] s, const(char)[] prefix) {
    return s.length >= prefix.length && s[0 .. prefix.length] == prefix;
}

ptrdiff_t indexOf(const(char)[] hay, const(char)[] needle) {
    if (needle.length == 0) return 0;
    for (size_t i = 0; i + needle.length <= hay.length; i++)
        if (hay[i] == needle[0] && hay[i .. i + needle.length] == needle) return i;
    return -1;
}

bool contains(const(char)[] hay, const(char)[] needle) { return indexOf(hay, needle) >= 0; }

char asciiLower(char c) { return (c >= 'A' && c <= 'Z') ? cast(char)(c + 32) : c; }
char asciiUpper(char c) { return (c >= 'a' && c <= 'z') ? cast(char)(c - 32) : c; }

/// ASCII-only upper-casing into the arena.
const(char)[] toUpperAscii(const(char)[] s) {
    auto buf = scratch(s.length);
    if (buf is null) return null;
    foreach (i, c; s) buf[i] = asciiUpper(c);
    return buf;
}

bool equalsIgnoreCase(const(char)[] a, const(char)[] b) {
    if (a.length != b.length) return false;
    foreach (i; 0 .. a.length) if (asciiLower(a[i]) != asciiLower(b[i])) return false;
    return true;
}

// ------------------------------------------------------------------ JSON

private bool isWs(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }

private size_t skipWs(const(char)[] s, size_t i) {
    while (i < s.length && isWs(s[i])) i++;
    return i;
}

pragma(inline, false) private ptrdiff_t skipString(const(char)[] s, size_t i) {
    for (i++; i < s.length; i++) {
        if (s[i] == '"') return i + 1;
        if (s[i] == '\\') i++;
    }
    return -1;
}

private ptrdiff_t skipValue(const(char)[] s, size_t i) {
    i = skipWs(s, i);
    if (i >= s.length) return -1;
    size_t depth = 0;
    while (true) {
        if (i >= s.length) return -1;
        const c = s[i];
        if (c == '"') {
            const e = skipString(s, i);
            if (e < 0) return -1;
            i = e;
        } else if (c == '{' || c == '[') {
            depth++;
            i++;
        } else if (c == '}' || c == ']') {
            if (depth == 0) return -1;
            depth--;
            i++;
        } else if (depth > 0 && (c == ',' || c == ':' || isWs(c))) {
            i++;
        } else {
            const from = i;
            while (i < s.length && s[i] != ',' && s[i] != '}' && s[i] != ']' && !isWs(s[i])) i++;
            if (i == from) return -1;
        }
        if (depth == 0) return i;
    }
}

/// A zero-copy view of a JSON value; an absent value is empty.
struct Json {
    const(char)[] raw;

nothrow @nogc:
    bool present() const { return raw.length > 0; }
    bool isNull() const { return raw == "null"; }
    bool isString() const { return raw.length >= 2 && raw[0] == '"'; }

    /// Field of an object.
    Json opIndex(const(char)[] key) const {
        const s = raw;
        size_t i = skipWs(s, 0);
        if (i >= s.length || s[i] != '{') return Json.init;
        i = skipWs(s, i + 1);
        while (i < s.length && s[i] == '"') {
            const kend = skipString(s, i);
            if (kend < 0) break;
            const match = s[i + 1 .. kend - 1] == key;
            i = skipWs(s, kend);
            if (i >= s.length || s[i] != ':') break;
            const vstart = skipWs(s, i + 1);
            const vend = skipValue(s, vstart);
            if (vend < 0) break;
            if (match) return Json(s[vstart .. vend]);
            i = skipWs(s, vend);
            if (i >= s.length || s[i] != ',') break;
            i = skipWs(s, i + 1);
        }
        return Json.init;
    }

    /// Element of an array.
    Json opIndex(size_t index) const {
        const s = raw;
        size_t i = skipWs(s, 0);
        if (i >= s.length || s[i] != '[') return Json.init;
        i = skipWs(s, i + 1);
        if (i < s.length && s[i] == ']') return Json.init;
        for (size_t k = 0; i < s.length; k++) {
            const end = skipValue(s, i);
            if (end < 0) break;
            if (k == index) return Json(s[i .. end]);
            i = skipWs(s, end);
            if (i >= s.length || s[i] != ',') break;
            i = skipWs(s, i + 1);
        }
        return Json.init;
    }

    /// Number of array elements.
    size_t length() const {
        size_t n = 0;
        while (this[n].present) n++;
        return n;
    }

    long toInt(long fallback = 0) const {
        size_t i = 0;
        bool neg = false;
        if (raw.length && raw[0] == '-') { neg = true; i = 1; }
        if (i >= raw.length || raw[i] < '0' || raw[i] > '9') return fallback;
        long v = 0;
        while (i < raw.length && raw[i] >= '0' && raw[i] <= '9') v = v * 10 + (raw[i++] - '0');
        return neg ? -v : v;
    }

    bool toBool(bool fallback = false) const {
        if (raw == "true") return true;
        if (raw == "false") return false;
        return fallback;
    }

    /// Decoded string value, or `fallback` when not a string.
    const(char)[] str(const(char)[] fallback = "") const {
        if (!isString) return fallback;
        auto body = raw[1 .. $ - 1];
        foreach (c; body) if (c == '\\') return decode(body);
        return body;
    }
}

private int hex4(const(char)[] s, size_t i) {
    if (i + 4 > s.length) return -1;
    int v = 0;
    foreach (k; 0 .. 4) {
        const c = s[i + k];
        v <<= 4;
        if (c >= '0' && c <= '9') v |= c - '0';
        else if (c >= 'a' && c <= 'f') v |= c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') v |= c - 'A' + 10;
        else return -1;
    }
    return v;
}

pragma(inline, false) private const(char)[] decode(const(char)[] body) {
    auto out_ = scratch(body.length);
    if (out_ is null) return null;
    size_t n = 0;
    for (size_t i = 0; i < body.length; i++) {
        char c = body[i];
        if (c != '\\') { out_[n++] = c; continue; }
        if (++i >= body.length) break;
        switch (body[i]) {
        case 'n': out_[n++] = '\n'; break;
        case 'r': out_[n++] = '\r'; break;
        case 't': out_[n++] = '\t'; break;
        case 'b': out_[n++] = 8; break;
        case 'f': out_[n++] = 12; break;
        case 'u':
            int cp = hex4(body, i + 1);
            if (cp < 0) cp = 0xFFFD; else i += 4;
            if (cp >= 0xD800 && cp < 0xDC00 && i + 6 < body.length && body[i + 1] == '\\' && body[i + 2] == 'u') {
                const lo = hex4(body, i + 3);
                if (lo >= 0xDC00 && lo < 0xE000) {
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    i += 6;
                }
            }
            if (cp >= 0xD800 && cp < 0xE000) cp = 0xFFFD;
            // a \uXXXX escape (6 bytes) never encodes to more than 3 bytes,
            // a surrogate pair (12 bytes) to 4: the output always fits.
            if (cp < 0x80) out_[n++] = cast(char) cp;
            else if (cp < 0x800) {
                out_[n++] = cast(char)(0xC0 | (cp >> 6));
                out_[n++] = cast(char)(0x80 | (cp & 0x3F));
            } else if (cp < 0x10000) {
                out_[n++] = cast(char)(0xE0 | (cp >> 12));
                out_[n++] = cast(char)(0x80 | ((cp >> 6) & 0x3F));
                out_[n++] = cast(char)(0x80 | (cp & 0x3F));
            } else {
                out_[n++] = cast(char)(0xF0 | (cp >> 18));
                out_[n++] = cast(char)(0x80 | ((cp >> 12) & 0x3F));
                out_[n++] = cast(char)(0x80 | ((cp >> 6) & 0x3F));
                out_[n++] = cast(char)(0x80 | (cp & 0x3F));
            }
            break;
        default: out_[n++] = body[i];
        }
    }
    giveBack(out_, n);
    return out_[0 .. n];
}

/// `s` as a quoted JSON string, in the arena.
const(char)[] quote(const(char)[] s) {
    static immutable hex = "0123456789abcdef";
    auto out_ = scratch(s.length * 6 + 2);
    if (out_ is null) return null;
    size_t n = 0;
    out_[n++] = '"';
    foreach (c; s) {
        switch (c) {
        case '"': out_[n++] = '\\'; out_[n++] = '"'; break;
        case '\\': out_[n++] = '\\'; out_[n++] = '\\'; break;
        case '\n': out_[n++] = '\\'; out_[n++] = 'n'; break;
        case '\r': out_[n++] = '\\'; out_[n++] = 'r'; break;
        case '\t': out_[n++] = '\\'; out_[n++] = 't'; break;
        default:
            if (c < 0x20) {
                out_[n .. n + 4] = "\\u00";
                n += 4;
                out_[n++] = hex[c >> 4];
                out_[n++] = hex[c & 15];
            } else out_[n++] = c;
        }
    }
    out_[n++] = '"';
    giveBack(out_, n);
    return out_[0 .. n];
}

// -------------------------------------------------------------- host API

private int len32(const(char)[] s) { return cast(int) s.length; }

void log(const(char)[] text) { ferrix_log(text.ptr, len32(text)); }
void logAt(Level level, const(char)[] text) { ferrix_log_at(level, text.ptr, len32(text)); }
/// Replace the current message's text (message hooks; then return ALLOW).
void setText(const(char)[] text) { ferrix_set_text(text.ptr, len32(text)); }
/// The FAIL reason when this hook blocks.
void setReason(const(char)[] text) { ferrix_set_reason(text.ptr, len32(text)); }
long nowMs() { return ferrix_now_ms(); }

/// ferrixd's "returns the needed length, writes when it fits" contract;
/// `found` is false when the host answered -1. Result lives in the arena.
private const(char)[] query(alias call)(const(char)[] arg, out bool found) {
    size_t cap = 1024;
    foreach (_; 0 .. 3) {
        auto buf = scratch(cap);
        if (buf is null) break;
        const n = call(arg.ptr, len32(arg), buf.ptr, cast(int) cap);
        if (n < 0) break;
        if (n <= cap) {
            found = true;
            giveBack(buf, n);
            return buf[0 .. n];
        }
        giveBack(buf, 0);
        cap = n;
    }
    return null;
}

/// A setting from `[plugins.config.<plugin>]`.
const(char)[] config(const(char)[] key, out bool found) {
    return query!((a, al, o, c) => ferrix_config_get(a, al, o, c))(key, found);
}

const(char)[] configOr(const(char)[] key, const(char)[] fallback) {
    bool found;
    auto v = config(key, found);
    return found ? v : fallback;
}

const(char)[] kvGet(const(char)[] key, out bool found) {
    return query!((a, al, o, c) => ferrix_kv_get(a, al, o, c))(key, found);
}

/// Store a value (empty deletes); false when a bound was exceeded.
bool kvSet(const(char)[] key, const(char)[] value) {
    return ferrix_kv_set(key.ptr, len32(key), value.ptr, len32(value)) == 0;
}

Json userInfo(const(char)[] nick, out bool found) {
    return Json(query!((a, al, o, c) => ferrix_user_info(a, al, o, c))(nick, found));
}
Json userChannels(const(char)[] nick, out bool found) {
    return Json(query!((a, al, o, c) => ferrix_user_channels(a, al, o, c))(nick, found));
}
Json channelInfo(const(char)[] channel, out bool found) {
    return Json(query!((a, al, o, c) => ferrix_channel_info(a, al, o, c))(channel, found));
}
Json channelMembers(const(char)[] channel, out bool found) {
    return Json(query!((a, al, o, c) => ferrix_channel_members(a, al, o, c))(channel, found));
}
Json serverInfo(out bool found) {
    return Json(query!((a, al, o, c) => ferrix_server_info(o, c))("", found));
}

/// Fill `buf` (≤ 256 bytes) from the host CSPRNG.
bool randomBytes(ubyte[] buf) {
    return ferrix_random_bytes(buf.ptr, cast(int) buf.length) == buf.length;
}

// Actions: true when queued, false when refused.

bool sendNotice(const(char)[] target, const(char)[] text) {
    return ferrix_send_notice(target.ptr, len32(target), text.ptr, len32(text)) == 0;
}
bool sendMessage(const(char)[] target, const(char)[] text) {
    return ferrix_send_message(target.ptr, len32(target), text.ptr, len32(text)) == 0;
}
bool kick(const(char)[] channel, const(char)[] nick, const(char)[] reason = "") {
    return ferrix_kick(channel.ptr, len32(channel), nick.ptr, len32(nick), reason.ptr, len32(reason)) == 0;
}
bool setMode(const(char)[] channel, const(char)[] modes) {
    return ferrix_set_mode(channel.ptr, len32(channel), modes.ptr, len32(modes)) == 0;
}
bool setTopic(const(char)[] channel, const(char)[] topic) {
    return ferrix_set_topic(channel.ptr, len32(channel), topic.ptr, len32(topic)) == 0;
}
bool kline(const(char)[] mask, const(char)[] reason) {
    return ferrix_kline(mask.ptr, len32(mask), reason.ptr, len32(reason)) == 0;
}
bool gline(const(char)[] mask, const(char)[] reason) {
    return ferrix_gline(mask.ptr, len32(mask), reason.ptr, len32(reason)) == 0;
}
bool connect(const(char)[] server) { return ferrix_connect(server.ptr, len32(server)) == 0; }
bool squit(const(char)[] server, const(char)[] reason) {
    return ferrix_squit(server.ptr, len32(server), reason.ptr, len32(reason)) == 0;
}
bool botJoin(const(char)[] channel) { return ferrix_bot_join(channel.ptr, len32(channel)) == 0; }
bool botPart(const(char)[] channel, const(char)[] reason = "") {
    return ferrix_bot_part(channel.ptr, len32(channel), reason.ptr, len32(reason)) == 0;
}

/// Let the plugin's bot speak. `replyTo` is a msgid (empty for none).
/// `channelContext` is the channel a private answer is about, `workflow` the one
/// this answer ends, `failed` or not (ABI 6; servers before 1.17 ignore them).
bool botSay(const(char)[] target, const(char)[] text, const(char)[] replyTo = "", bool notice = false,
        const(char)[] channelContext = "", const(char)[] workflow = "", bool failed = false) {
    auto js = cat(`{"target":`, quote(target), `,"text":`, quote(text),
        replyTo.length ? cat(`,"reply_to":`, quote(replyTo)) : "",
        channelContext.length ? cat(`,"channel_context":`, quote(channelContext)) : "",
        workflow.length ? cat(`,"workflow":`, quote(workflow), failed ? `,"failed":true` : "") : "",
        notice ? `,"notice":true}` : `,"notice":false}`);
    if (js is null) return false;
    return ferrix_bot_say(js.ptr, len32(js)) == 0;
}

// These two are templates so that only a plugin that calls them imports the
// host function: every other function here is exported, used or not, and a
// server before ferrixd 1.17 refuses a module with an import it does not know.

/// Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`,
/// at most 24 KiB. Replaces the list before; best called in `ferrix_on_load`.
/// Calls arrive in `ferrix_on_bot_command`. A plugin that calls this does not
/// load on servers before ferrixd 1.17.
bool botCommands()(const(char)[] json) { return ferrix_bot_commands(json.ptr, len32(json)) == 0; }

/// Report what the bot is doing (ABI 6): the JSON text of a workflow or a
/// step, at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
/// `ferrix_on_bot_action`. A plugin that calls this does not load on servers
/// before ferrixd 1.17.
bool botWorkflow()(const(char)[] json) { return ferrix_bot_workflow(json.ptr, len32(json)) == 0; }

/// Queue an HTTP request: id (> 0), or -1 not granted, -2 refused, -3 busy.
/// `headers` is a JSON object text such as `{"Accept":"application/json"}`.
int httpRequest(const(char)[] method, const(char)[] url, const(char)[] headers = "{}", const(char)[] body = "") {
    auto js = cat(`{"method":`, quote(method.length ? method : "GET"), `,"url":`, quote(url),
        `,"headers":`, headers, `,"body":`, quote(body), "}");
    if (js is null) return -2;
    return ferrix_http_request(js.ptr, len32(js));
}

// LLVM may emit calls to these for slice copies and comparisons.
extern (C) {
    pragma(inline, false) void* memcpy(void* dst, const(void)* src, size_t n) {
        auto d = cast(ubyte*) dst;
        auto s = cast(const(ubyte)*) src;
        foreach (i; 0 .. n) d[i] = s[i];
        return dst;
    }
    pragma(inline, false) void* memmove(void* dst, const(void)* src, size_t n) {
        auto d = cast(ubyte*) dst;
        auto s = cast(const(ubyte)*) src;
        if (d < s) foreach (i; 0 .. n) d[i] = s[i];
        else foreach_reverse (i; 0 .. n) d[i] = s[i];
        return dst;
    }
    pragma(inline, false) void* memset(void* dst, int c, size_t n) {
        auto d = cast(ubyte*) dst;
        foreach (i; 0 .. n) d[i] = cast(ubyte) c;
        return dst;
    }
    pragma(inline, false) int memcmp(const(void)* a, const(void)* b, size_t n) {
        auto x = cast(const(ubyte)*) a;
        auto y = cast(const(ubyte)*) b;
        foreach (i; 0 .. n) if (x[i] != y[i]) return x[i] - y[i];
        return 0;
    }
}
