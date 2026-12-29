// ferrix.hpp — C++ conveniences over ferrix.h (C++17, freestanding:
// no exceptions, no RTTI, no standard library needed).
//
//     #define FERRIX_IMPLEMENTATION
//     #include "ferrix.hpp"
//
//     FERRIX_HOOK(ferrix_on_join) {
//         ferrix::Json ev = ferrix::Json::payload(ptr, len);
//         ferrix::Text<64> nick = ev["nick"].string<64>();
//         ...
//     }
//
// Build: clang++ --target=wasm32 -std=c++17 -O2 -nostdlib -fno-exceptions -fno-rtti
//        -mbulk-memory -Wl,--no-entry -Wl,--export-dynamic -o plugin.wasm plugin.cpp
#ifndef FERRIX_HPP
#define FERRIX_HPP

#include "ferrix.h"

namespace ferrix {

enum class Verdict : int32_t { Allow = FERRIX_ALLOW, Block = FERRIX_BLOCK };
enum class Level : int32_t { Debug = FERRIX_DEBUG, Info = FERRIX_INFO, Warn = FERRIX_WARN, Error = FERRIX_ERROR };

// A borrowed byte string.
struct Str {
    const char *ptr = "";
    int32_t len = 0;

    constexpr Str() = default;
    constexpr Str(const char *p, int32_t n) : ptr(p), len(n) {}
    Str(const char *c) : ptr(c), len(ferrix_strlen(c)) {}  // NOLINT: implicit on purpose
    Str(ferrix_str s) : ptr(s.ptr), len(s.len) {}           // NOLINT
    operator ferrix_str() const { return ferrix_str{ptr, len}; }

    bool empty() const { return len == 0; }
    bool operator==(Str o) const {
        if (len != o.len) return false;
        for (int32_t i = 0; i < len; i++) if (ptr[i] != o.ptr[i]) return false;
        return true;
    }
    bool operator!=(Str o) const { return !(*this == o); }
    bool iequals(Str o) const { return ferrix_str_ieq(*this, o); }
    bool starts_with(Str p) const { return len >= p.len && Str(ptr, p.len) == p; }
    bool contains(Str needle) const { return ferrix_str_find(*this, needle) >= 0; }
    Str substr(int32_t from) const { return from >= len ? Str(ptr + len, 0) : Str(ptr + from, len - from); }
};

// A fixed-capacity, NUL-terminated string (stack storage, no heap).
template <int32_t N>
struct Text {
    char data[N] = {0};
    int32_t len = 0;

    Text() = default;
    Text(Str s) { append(s); }  // NOLINT

    const char *c_str() const { return data; }
    Str str() const { return Str(data, len); }
    operator Str() const { return str(); }  // NOLINT
    bool overflow() const { return len >= N - 1; }

    Text &append(Str s) {
        ferrix_buf b{data, len, N, false};
        ferrix_buf_putstr(&b, s);
        len = b.len;
        return *this;
    }
    Text &append(char c) {
        ferrix_buf b{data, len, N, false};
        ferrix_buf_putc(&b, c);
        len = b.len;
        return *this;
    }
    Text &append(int64_t v) {
        ferrix_buf b{data, len, N, false};
        ferrix_buf_puti(&b, v);
        len = b.len;
        return *this;
    }
    // `s` as a JSON string with its quotes, for the texts of `bot_workflow`.
    Text &json_string(Str s) {
        ferrix_buf b{data, len, N, false};
        ferrix_buf_json_string(&b, s);
        len = b.len;
        return *this;
    }
    Text &append(int v) { return append(static_cast<int64_t>(v)); }
    Text &append(const char *s) { return append(Str(s)); }
    template <typename T>
    Text &operator<<(T v) { return append(v); }
};

// A zero-copy view of a JSON value.
struct Json {
    Str raw;

    static Json payload(int32_t ptr, int32_t len) { return Json{ferrix_payload(ptr, len)}; }
    static Json of(Str text) { return Json{text}; }

    bool present() const { return raw.len > 0; }
    bool is_null() const { return ferrix_json_is_null(raw); }
    bool is_string() const { return ferrix_json_is_string(raw); }
    Json operator[](const char *key) const { return Json{ferrix_json_get(raw, key)}; }
    Json operator[](int32_t index) const { return Json{ferrix_json_at(raw, index)}; }
    int32_t size() const { return ferrix_json_count(raw); }
    int64_t as_int(int64_t fallback = 0) const { return ferrix_json_int(raw, fallback); }
    bool as_bool(bool fallback = false) const { return ferrix_json_bool(raw, fallback); }

    // Decoded string value ("" when not a string).
    template <int32_t N>
    Text<N> string() const {
        Text<N> t;
        int32_t n = ferrix_json_string(raw, t.data, N);
        t.len = n < 0 ? 0 : n;
        return t;
    }
};

// Host-query result: JSON text in a fixed buffer (empty when not found).
template <int32_t N>
struct Answer {
    char data[N];
    int32_t len = -1;
    bool found() const { return len >= 0 && len < N; }
    Json json() const { return Json{found() ? Str(data, len) : Str()}; }
};

inline void log(Str text, Level level = Level::Info) { ferrix_raw_log_at(static_cast<int32_t>(level), text.ptr, text.len); }
inline void set_text(Str text) { ferrix_raw_set_text(text.ptr, text.len); }
inline void set_reason(Str text) { ferrix_raw_set_reason(text.ptr, text.len); }
inline int64_t now_ms() { return ferrix_raw_now_ms(); }

template <int32_t N = 512>
inline Text<N> config(Str key, Str fallback = Str()) {
    Text<N> t;
    int32_t n = ferrix_raw_config_get(key.ptr, key.len, t.data, N - 1);
    if (n < 0 || n >= N) return Text<N>(fallback);
    t.len = n;
    t.data[n] = 0;
    return t;
}

template <int32_t N = 512>
inline Answer<N> kv_get(Str key) {
    Answer<N> a;
    a.len = ferrix_raw_kv_get(key.ptr, key.len, a.data, N);
    return a;
}
inline bool kv_set(Str key, Str value) { return ferrix_raw_kv_set(key.ptr, key.len, value.ptr, value.len) == 0; }

template <int32_t N = 1024>
inline Answer<N> user_info(Str nick) {
    Answer<N> a;
    a.len = ferrix_raw_user_info(nick.ptr, nick.len, a.data, N);
    return a;
}
template <int32_t N = 1024>
inline Answer<N> channel_info(Str channel) {
    Answer<N> a;
    a.len = ferrix_raw_channel_info(channel.ptr, channel.len, a.data, N);
    return a;
}
template <int32_t N = 16384>
inline Answer<N> channel_members(Str channel) {
    Answer<N> a;
    a.len = ferrix_raw_channel_members(channel.ptr, channel.len, a.data, N);
    return a;
}
template <int32_t N = 16384>
inline Answer<N> user_channels(Str nick) {
    Answer<N> a;
    a.len = ferrix_raw_user_channels(nick.ptr, nick.len, a.data, N);
    return a;
}
template <int32_t N = 1024>
inline Answer<N> server_info() {
    Answer<N> a;
    a.len = ferrix_raw_server_info(a.data, N);
    return a;
}

inline bool random_bytes(void *out, int32_t n) { return ferrix_random_bytes(out, n); }
inline bool send_notice(Str target, Str text) { return ferrix_raw_send_notice(target.ptr, target.len, text.ptr, text.len) == 0; }
inline bool send_message(Str target, Str text) { return ferrix_raw_send_message(target.ptr, target.len, text.ptr, text.len) == 0; }
inline bool kick(Str channel, Str nick, Str reason = Str()) {
    return ferrix_raw_kick(channel.ptr, channel.len, nick.ptr, nick.len, reason.ptr, reason.len) == 0;
}
inline bool set_mode(Str channel, Str modes) { return ferrix_raw_set_mode(channel.ptr, channel.len, modes.ptr, modes.len) == 0; }
inline bool set_topic(Str channel, Str topic) { return ferrix_raw_set_topic(channel.ptr, channel.len, topic.ptr, topic.len) == 0; }
inline bool kline(Str mask, Str reason) { return ferrix_raw_kline(mask.ptr, mask.len, reason.ptr, reason.len) == 0; }
inline bool gline(Str mask, Str reason) { return ferrix_raw_gline(mask.ptr, mask.len, reason.ptr, reason.len) == 0; }
inline bool connect(Str server) { return ferrix_raw_connect(server.ptr, server.len) == 0; }
inline bool squit(Str server, Str reason) { return ferrix_raw_squit(server.ptr, server.len, reason.ptr, reason.len) == 0; }
inline bool bot_join(Str channel) { return ferrix_raw_bot_join(channel.ptr, channel.len) == 0; }
inline bool bot_part(Str channel, Str reason = Str()) { return ferrix_raw_bot_part(channel.ptr, channel.len, reason.ptr, reason.len) == 0; }
// reply_to: a msgid, or an empty Str for none.
inline bool bot_say(Str target, Str text, Str reply_to = Str(), bool notice = false) {
    Text<256> msgid(reply_to);
    return ferrix_bot_say(target, text, reply_to.empty() ? nullptr : msgid.c_str(), notice);
}

// ABI 6 (ferrixd 1.17). ferrix_bot_message and the JSON texts are described
// in ferrix.h.
inline bool bot_reply(const ferrix_bot_message &message) { return ferrix_bot_reply(&message); }
inline bool bot_commands(Str json) { return ferrix_raw_bot_commands(json.ptr, json.len) == 0; }
inline bool bot_workflow(Str json) { return ferrix_raw_bot_workflow(json.ptr, json.len) == 0; }

}  // namespace ferrix

#endif  // FERRIX_HPP
