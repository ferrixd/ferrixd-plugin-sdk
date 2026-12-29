/*
 * ferrix.h — C/C++ SDK for ferrixd WASM plugins (ABI 6).
 *
 * Single header, no libc required (freestanding wasm32). In exactly ONE
 * source file of your plugin write
 *
 *     #define FERRIX_IMPLEMENTATION
 *     #include "ferrix.h"
 *
 * which defines the `alloc` export (a reusable payload buffer of
 * FERRIX_PAYLOAD_CAP bytes, default 64 KiB; define it before the include to
 * change it — e.g. 1 MiB for plugins that receive large HTTP responses).
 *
 * Build:
 *     clang --target=wasm32 -O2 -nostdlib -mbulk-memory \
 *           -Wl,--no-entry -Wl,--export-dynamic -o plugin.wasm plugin.c
 *
 * Hooks are ordinary functions exported under their ABI name:
 *
 *     FERRIX_HOOK(ferrix_on_join) {          // (int32_t ptr, int32_t len)
 *         ferrix_str ev = ferrix_payload(ptr, len);
 *         ...
 *         return FERRIX_ALLOW;
 *     }
 *
 * Strings passed TO the host are NUL-terminated C strings (the `_n`
 * variants of the raw imports take explicit lengths). Strings read FROM
 * payloads are `ferrix_str` views (pointer + length, not NUL-terminated);
 * `ferrix_json_string` decodes one into a NUL-terminated buffer.
 *
 * Licensed under MIT OR Apache-2.0, like the rest of ferrixd-plugin-sdk.
 */
#ifndef FERRIX_H
#define FERRIX_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FERRIX_ABI 6
#define FERRIX_ALLOW 0
#define FERRIX_BLOCK 1

#define FERRIX_DEBUG 0
#define FERRIX_INFO 1
#define FERRIX_WARN 2
#define FERRIX_ERROR 3

#ifndef FERRIX_PAYLOAD_CAP
#define FERRIX_PAYLOAD_CAP (64 * 1024)
#endif

#define FERRIX_EXPORT(name) __attribute__((export_name(#name)))
#define FERRIX_IMPORT(name) __attribute__((import_module("ferrix"), import_name(#name)))

/* Define a hook export: FERRIX_HOOK(ferrix_on_join) { ... return FERRIX_ALLOW; } */
#define FERRIX_HOOK(name) FERRIX_EXPORT(name) int32_t name(int32_t ptr, int32_t len)

/* ------------------------------------------------------------ raw imports */

FERRIX_IMPORT(log) void ferrix_raw_log(const char *ptr, int32_t len);
FERRIX_IMPORT(log_at) void ferrix_raw_log_at(int32_t level, const char *ptr, int32_t len);
FERRIX_IMPORT(set_text) void ferrix_raw_set_text(const char *ptr, int32_t len);
FERRIX_IMPORT(set_reason) void ferrix_raw_set_reason(const char *ptr, int32_t len);
FERRIX_IMPORT(kv_set) int32_t ferrix_raw_kv_set(const char *k, int32_t kl, const void *v, int32_t vl);
FERRIX_IMPORT(kv_get) int32_t ferrix_raw_kv_get(const char *k, int32_t kl, void *out, int32_t cap);
FERRIX_IMPORT(now_ms) int64_t ferrix_raw_now_ms(void);
FERRIX_IMPORT(channel_members) int32_t ferrix_raw_channel_members(const char *c, int32_t cl, char *out, int32_t cap);
FERRIX_IMPORT(user_info) int32_t ferrix_raw_user_info(const char *n, int32_t nl, char *out, int32_t cap);
FERRIX_IMPORT(user_channels) int32_t ferrix_raw_user_channels(const char *n, int32_t nl, char *out, int32_t cap);
FERRIX_IMPORT(channel_info) int32_t ferrix_raw_channel_info(const char *c, int32_t cl, char *out, int32_t cap);
FERRIX_IMPORT(server_info) int32_t ferrix_raw_server_info(char *out, int32_t cap);
FERRIX_IMPORT(config_get) int32_t ferrix_raw_config_get(const char *k, int32_t kl, char *out, int32_t cap);
FERRIX_IMPORT(random_bytes) int32_t ferrix_raw_random_bytes(void *out, int32_t len);
FERRIX_IMPORT(send_notice) int32_t ferrix_raw_send_notice(const char *t, int32_t tl, const char *p, int32_t l);
FERRIX_IMPORT(send_message) int32_t ferrix_raw_send_message(const char *t, int32_t tl, const char *p, int32_t l);
FERRIX_IMPORT(kick) int32_t ferrix_raw_kick(const char *c, int32_t cl, const char *n, int32_t nl, const char *r, int32_t rl);
FERRIX_IMPORT(set_mode) int32_t ferrix_raw_set_mode(const char *c, int32_t cl, const char *m, int32_t ml);
FERRIX_IMPORT(set_topic) int32_t ferrix_raw_set_topic(const char *c, int32_t cl, const char *t, int32_t tl);
FERRIX_IMPORT(kline) int32_t ferrix_raw_kline(const char *m, int32_t ml, const char *r, int32_t rl);
FERRIX_IMPORT(gline) int32_t ferrix_raw_gline(const char *m, int32_t ml, const char *r, int32_t rl);
FERRIX_IMPORT(connect) int32_t ferrix_raw_connect(const char *n, int32_t nl);
FERRIX_IMPORT(squit) int32_t ferrix_raw_squit(const char *s, int32_t sl, const char *r, int32_t rl);
FERRIX_IMPORT(http_request) int32_t ferrix_raw_http_request(const char *p, int32_t l);
FERRIX_IMPORT(bot_join) int32_t ferrix_raw_bot_join(const char *c, int32_t cl);
FERRIX_IMPORT(bot_part) int32_t ferrix_raw_bot_part(const char *c, int32_t cl, const char *r, int32_t rl);
FERRIX_IMPORT(bot_say) int32_t ferrix_raw_bot_say(const char *p, int32_t l);
FERRIX_IMPORT(bot_commands) int32_t ferrix_raw_bot_commands(const char *p, int32_t l);
FERRIX_IMPORT(bot_workflow) int32_t ferrix_raw_bot_workflow(const char *p, int32_t l);

/* ------------------------------------------------------- small utilities */

/* A borrowed byte string (not NUL-terminated). */
typedef struct ferrix_str {
    const char *ptr;
    int32_t len;
} ferrix_str;

static inline int32_t ferrix_strlen(const char *s) {
    int32_t n = 0;
    if (s) while (s[n]) n++;
    return n;
}

static inline ferrix_str ferrix_cstr(const char *s) {
    ferrix_str r = { s, ferrix_strlen(s) };
    return r;
}

static inline bool ferrix_str_eq(ferrix_str a, const char *b) {
    int32_t n = ferrix_strlen(b);
    if (a.len != n) return false;
    for (int32_t i = 0; i < n; i++) if (a.ptr[i] != b[i]) return false;
    return true;
}

static inline char ferrix_ascii_lower(char c) { return (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c; }
static inline char ferrix_ascii_upper(char c) { return (c >= 'a' && c <= 'z') ? (char)(c - 32) : c; }

static inline bool ferrix_str_ieq(ferrix_str a, ferrix_str b) {
    if (a.len != b.len) return false;
    for (int32_t i = 0; i < a.len; i++)
        if (ferrix_ascii_lower(a.ptr[i]) != ferrix_ascii_lower(b.ptr[i])) return false;
    return true;
}

static inline bool ferrix_str_starts_with(ferrix_str s, const char *prefix) {
    int32_t n = ferrix_strlen(prefix);
    if (s.len < n) return false;
    for (int32_t i = 0; i < n; i++) if (s.ptr[i] != prefix[i]) return false;
    return true;
}

/* Byte offset of `needle` in `hay`, or -1. An empty needle is found at 0. */
static inline int32_t ferrix_str_find(ferrix_str hay, ferrix_str needle) {
    for (int32_t i = 0; i + needle.len <= hay.len; i++) {
        int32_t j = 0;
        while (j < needle.len && hay.ptr[i + j] == needle.ptr[j]) j++;
        if (j == needle.len) return i;
    }
    return -1;
}

/* A fixed-capacity, always NUL-terminated string builder. Writes past the
 * capacity are dropped and set `overflow`. */
typedef struct ferrix_buf {
    char *data;
    int32_t len, cap;
    bool overflow;
} ferrix_buf;

static inline ferrix_buf ferrix_buf_init(char *storage, int32_t cap) {
    ferrix_buf b = { storage, 0, cap, false };
    if (cap > 0) storage[0] = 0;
    return b;
}

static inline void ferrix_buf_putc(ferrix_buf *b, char c) {
    if (b->len + 1 < b->cap) {
        b->data[b->len++] = c;
        b->data[b->len] = 0;
    } else {
        b->overflow = true;
    }
}

static inline void ferrix_buf_putn(ferrix_buf *b, const char *s, int32_t n) {
    for (int32_t i = 0; i < n; i++) ferrix_buf_putc(b, s[i]);
}

static inline void ferrix_buf_puts(ferrix_buf *b, const char *s) { ferrix_buf_putn(b, s, ferrix_strlen(s)); }
static inline void ferrix_buf_putstr(ferrix_buf *b, ferrix_str s) { ferrix_buf_putn(b, s.ptr, s.len); }

static inline void ferrix_buf_puti(ferrix_buf *b, int64_t v) {
    char tmp[24];
    int n = 0;
    uint64_t u = v < 0 ? (uint64_t)0 - (uint64_t)v : (uint64_t)v;
    do { tmp[n++] = (char)('0' + u % 10); u /= 10; } while (u);
    if (v < 0) ferrix_buf_putc(b, '-');
    while (n) ferrix_buf_putc(b, tmp[--n]);
}

/* Append `s` as a quoted JSON string. */
static inline void ferrix_buf_json_string(ferrix_buf *b, ferrix_str s) {
    static const char hex[] = "0123456789abcdef";
    ferrix_buf_putc(b, '"');
    for (int32_t i = 0; i < s.len; i++) {
        unsigned char c = (unsigned char)s.ptr[i];
        switch (c) {
        case '"': ferrix_buf_puts(b, "\\\""); break;
        case '\\': ferrix_buf_puts(b, "\\\\"); break;
        case '\n': ferrix_buf_puts(b, "\\n"); break;
        case '\r': ferrix_buf_puts(b, "\\r"); break;
        case '\t': ferrix_buf_puts(b, "\\t"); break;
        default:
            if (c < 0x20) {
                ferrix_buf_puts(b, "\\u00");
                ferrix_buf_putc(b, hex[c >> 4]);
                ferrix_buf_putc(b, hex[c & 15]);
            } else {
                ferrix_buf_putc(b, (char)c);
            }
        }
    }
    ferrix_buf_putc(b, '"');
}

/* ------------------------------------------------------------------- JSON
 * Zero-copy reader: values are `ferrix_str` spans into the source text.
 * An absent value has len == 0. Malformed input never reads out of bounds. */

static inline int32_t ferrix__ws(ferrix_str s, int32_t i) {
    while (i < s.len && (s.ptr[i] == ' ' || s.ptr[i] == '\t' || s.ptr[i] == '\n' || s.ptr[i] == '\r')) i++;
    return i;
}

/* End index (after the closing quote) of the string starting at s.ptr[i] == '"', or -1. */
static __attribute__((noinline)) int32_t ferrix__skip_string(ferrix_str s, int32_t i) {
    const char *p = s.ptr;
    int32_t n = s.len;
    for (i++; i < n; i++) {
        char c = p[i];
        if (c == '"') return i + 1;
        if (c == '\\') i++;
    }
    return -1;
}

/* End index of the value starting at i (after whitespace), or -1. */
static inline int32_t ferrix__skip(ferrix_str s, int32_t i) {
    int32_t depth = 0;
    i = ferrix__ws(s, i);
    if (i >= s.len) return -1;
    do {
        if (i >= s.len) return -1;
        char c = s.ptr[i];
        if (c == '"') {
            i = ferrix__skip_string(s, i);
            if (i < 0) return -1;
        } else if (c == '{' || c == '[') {
            depth++;
            i++;
        } else if (c == '}' || c == ']') {
            if (--depth < 0) return -1;
            i++;
        } else if (depth > 0 && (c == ',' || c == ':' || c == ' ' || c == '\t' || c == '\n' || c == '\r')) {
            i++;
        } else {
            int32_t start = i;
            while (i < s.len && s.ptr[i] != ',' && s.ptr[i] != '}' && s.ptr[i] != ']' &&
                   s.ptr[i] != ' ' && s.ptr[i] != '\t' && s.ptr[i] != '\n' && s.ptr[i] != '\r') i++;
            if (i == start) return -1;
        }
    } while (depth > 0);
    return i;
}

static inline ferrix_str ferrix__span(ferrix_str s, int32_t from, int32_t to) {
    ferrix_str r = { s.ptr + from, to - from };
    return r;
}

/* The value of `key` in a JSON object (len 0 when absent or not an object). */
static inline ferrix_str ferrix_json_get(ferrix_str obj, const char *key) {
    ferrix_str none = { obj.ptr, 0 };
    int32_t klen = ferrix_strlen(key);
    int32_t i = ferrix__ws(obj, 0);
    if (i >= obj.len || obj.ptr[i] != '{') return none;
    i = ferrix__ws(obj, i + 1);
    if (i < obj.len && obj.ptr[i] == '}') return none;
    while (i < obj.len && obj.ptr[i] == '"') {
        int32_t kstart = i + 1;
        int32_t kend = ferrix__skip(obj, i);
        if (kend < 0) return none;
        bool match = (kend - 1 - kstart) == klen;
        for (int32_t j = 0; match && j < klen; j++) match = obj.ptr[kstart + j] == key[j];
        i = ferrix__ws(obj, kend);
        if (i >= obj.len || obj.ptr[i] != ':') return none;
        int32_t vstart = ferrix__ws(obj, i + 1);
        int32_t vend = ferrix__skip(obj, vstart);
        if (vend < 0) return none;
        if (match) return ferrix__span(obj, vstart, vend);
        i = ferrix__ws(obj, vend);
        if (i >= obj.len || obj.ptr[i] != ',') return none;
        i = ferrix__ws(obj, i + 1);
    }
    return none;
}

/* Element `index` of a JSON array (len 0 when out of range). */
static inline ferrix_str ferrix_json_at(ferrix_str arr, int32_t index) {
    ferrix_str none = { arr.ptr, 0 };
    int32_t i = ferrix__ws(arr, 0);
    if (i >= arr.len || arr.ptr[i] != '[') return none;
    i = ferrix__ws(arr, i + 1);
    if (i < arr.len && arr.ptr[i] == ']') return none;
    for (int32_t n = 0; i < arr.len; n++) {
        int32_t end = ferrix__skip(arr, i);
        if (end < 0) return none;
        if (n == index) return ferrix__span(arr, i, end);
        i = ferrix__ws(arr, end);
        if (i >= arr.len || arr.ptr[i] != ',') return none;
        i = ferrix__ws(arr, i + 1);
    }
    return none;
}

/* Number of elements of a JSON array (0 for anything else). */
static inline int32_t ferrix_json_count(ferrix_str arr) {
    int32_t n = 0;
    while (ferrix_json_at(arr, n).len > 0) n++;
    return n;
}

static inline bool ferrix_json_is_null(ferrix_str v) { return ferrix_str_eq(v, "null"); }
static inline bool ferrix_json_is_string(ferrix_str v) { return v.len >= 2 && v.ptr[0] == '"'; }

/* true/false; `fallback` for anything else. */
static inline bool ferrix_json_bool(ferrix_str v, bool fallback) {
    if (ferrix_str_eq(v, "true")) return true;
    if (ferrix_str_eq(v, "false")) return false;
    return fallback;
}

/* An integer value (fractions truncated); `fallback` when not a number. */
static inline int64_t ferrix_json_int(ferrix_str v, int64_t fallback) {
    int32_t i = 0;
    bool neg = false;
    int64_t r = 0;
    if (v.len > 0 && v.ptr[0] == '-') { neg = true; i = 1; }
    if (i >= v.len || v.ptr[i] < '0' || v.ptr[i] > '9') return fallback;
    while (i < v.len && v.ptr[i] >= '0' && v.ptr[i] <= '9') r = r * 10 + (v.ptr[i++] - '0');
    return neg ? -r : r;
}

static inline int32_t ferrix__hex4(const char *p, uint32_t *out) {
    uint32_t v = 0;
    for (int k = 0; k < 4; k++) {
        char c = p[k];
        v <<= 4;
        if (c >= '0' && c <= '9') v |= (uint32_t)(c - '0');
        else if (c >= 'a' && c <= 'f') v |= (uint32_t)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') v |= (uint32_t)(c - 'A' + 10);
        else return 0;
    }
    *out = v;
    return 1;
}

/* The rare path of ferrix_json_string: one escape sequence starting at
 * v.ptr[*i] == '\\'. Kept out of line on purpose: wasmi charges fuel per
 * structured block up front, so a big branch inside the hot loop would be
 * paid for on every plain character. Returns false when out is full. */
static __attribute__((noinline)) bool ferrix__unescape(ferrix_str v, int32_t *pi, char *out, int32_t *pn, int32_t max) {
    int32_t i = *pi + 1, end = v.len - 1, n = *pn;
    char enc[4];
    int k = 0;
    if (i >= end) { *pi = end; return true; }
    char c = v.ptr[i];
    if (c == 'n') c = '\n';
    else if (c == 'r') c = '\r';
    else if (c == 't') c = '\t';
    else if (c == 'b') c = '\b';
    else if (c == 'f') c = '\f';
    if (c != 'u') {
        enc[k++] = c; /* \" \\ \/ and the escapes above */
    } else {
        uint32_t cp = 0xFFFD, lo;
        if (i + 4 < end + 1 && ferrix__hex4(v.ptr + i + 1, &cp)) {
            i += 4;
            if (cp >= 0xD800 && cp < 0xDC00 && i + 6 < end + 1 && v.ptr[i + 1] == '\\' && v.ptr[i + 2] == 'u' &&
                ferrix__hex4(v.ptr + i + 3, &lo) && lo >= 0xDC00 && lo < 0xE000) {
                cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                i += 6;
            } else if (cp >= 0xD800 && cp < 0xE000) {
                cp = 0xFFFD;
            }
        }
        if (cp < 0x80) {
            enc[k++] = (char)cp;
        } else if (cp < 0x800) {
            enc[k++] = (char)(0xC0 | (cp >> 6));
            enc[k++] = (char)(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            enc[k++] = (char)(0xE0 | (cp >> 12));
            enc[k++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            enc[k++] = (char)(0x80 | (cp & 0x3F));
        } else {
            enc[k++] = (char)(0xF0 | (cp >> 18));
            enc[k++] = (char)(0x80 | ((cp >> 12) & 0x3F));
            enc[k++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            enc[k++] = (char)(0x80 | (cp & 0x3F));
        }
    }
    if (n + k > max) return false; /* never split a character */
    for (int j = 0; j < k; j++) out[n++] = enc[j];
    *pi = i;
    *pn = n;
    return true;
}

/* Decode a JSON string value into `out` (UTF-8, NUL-terminated, truncated to
 * cap-1 bytes). Returns the decoded length, or -1 when `v` is not a string
 * (absent, null, number, …) — `out` is then "". */
static inline int32_t ferrix_json_string(ferrix_str v, char *out, int32_t cap) {
    int32_t n = 0, max = cap - 1;
    if (cap <= 0) return -1;
    out[0] = 0;
    if (!ferrix_json_is_string(v)) return -1;
    int32_t end = v.len - 1;
    for (int32_t i = 1; i < end && n < max; i++) {
        char c = v.ptr[i];
        if (c != '\\') out[n++] = c;
        else if (!ferrix__unescape(v, &i, out, &n, max)) break;
    }
    out[n] = 0;
    return n;
}

/* Shorthand: decode the string field `key` of `obj` into `out`. */
static inline int32_t ferrix_json_get_string(ferrix_str obj, const char *key, char *out, int32_t cap) {
    return ferrix_json_string(ferrix_json_get(obj, key), out, cap);
}

/* ------------------------------------------------------------ the payload */

/* The current hook's payload. */
static inline ferrix_str ferrix_payload(int32_t ptr, int32_t len) {
    ferrix_str s = { (const char *)(uintptr_t)ptr, len < 0 ? 0 : len };
    return s;
}

/* ------------------------------------------------------- host functions */

static inline void ferrix_log(const char *text) { ferrix_raw_log(text, ferrix_strlen(text)); }
static inline void ferrix_log_at(int32_t level, const char *text) { ferrix_raw_log_at(level, text, ferrix_strlen(text)); }
static inline void ferrix_set_text(const char *text) { ferrix_raw_set_text(text, ferrix_strlen(text)); }
static inline void ferrix_set_reason(const char *text) { ferrix_raw_set_reason(text, ferrix_strlen(text)); }
static inline int64_t ferrix_now_ms(void) { return ferrix_raw_now_ms(); }

/* Queries: write into `out` (NUL-terminated when it fits) and return the
 * full length — call again with a bigger buffer when it is >= cap — or -1
 * when there is no such key/user/channel. */
#define FERRIX__QUERY(call)                                   \
    int32_t n = (call);                                       \
    if (cap > 0) out[(n >= 0 && n < cap) ? n : 0] = 0;        \
    return n;

static inline int32_t ferrix_config(const char *key, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_config_get(key, ferrix_strlen(key), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_kv_get(const char *key, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_kv_get(key, ferrix_strlen(key), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_user_info(const char *nick, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_user_info(nick, ferrix_strlen(nick), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_user_channels(const char *nick, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_user_channels(nick, ferrix_strlen(nick), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_channel_info(const char *channel, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_channel_info(channel, ferrix_strlen(channel), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_channel_members(const char *channel, char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_channel_members(channel, ferrix_strlen(channel), out, cap > 0 ? cap - 1 : 0))
}
static inline int32_t ferrix_server_info(char *out, int32_t cap) {
    FERRIX__QUERY(ferrix_raw_server_info(out, cap > 0 ? cap - 1 : 0))
}

/* An operator setting, or `fallback` copied into `out` when unset/too long. */
static inline const char *ferrix_config_or(const char *key, const char *fallback, char *out, int32_t cap) {
    int32_t n = ferrix_config(key, out, cap);
    if (n < 0 || n >= cap) {
        ferrix_buf b = ferrix_buf_init(out, cap);
        ferrix_buf_puts(&b, fallback);
    }
    return out;
}

/* Store a value (an empty one deletes). false when a bound was exceeded. */
static inline bool ferrix_kv_set(const char *key, const void *value, int32_t len) {
    return ferrix_raw_kv_set(key, ferrix_strlen(key), value, len) == 0;
}
static inline bool ferrix_kv_set_str(const char *key, const char *value) {
    return ferrix_kv_set(key, value, ferrix_strlen(value));
}

/* Fill `out` with up to 256 random bytes from the host CSPRNG. */
static inline bool ferrix_random_bytes(void *out, int32_t len) {
    return ferrix_raw_random_bytes(out, len) == len;
}

/* Actions: true when queued, false when refused (no grant, bad target, budget). */
static inline bool ferrix_send_notice(const char *target, const char *text) {
    return ferrix_raw_send_notice(target, ferrix_strlen(target), text, ferrix_strlen(text)) == 0;
}
static inline bool ferrix_send_message(const char *target, const char *text) {
    return ferrix_raw_send_message(target, ferrix_strlen(target), text, ferrix_strlen(text)) == 0;
}
static inline bool ferrix_kick(const char *channel, const char *nick, const char *reason) {
    return ferrix_raw_kick(channel, ferrix_strlen(channel), nick, ferrix_strlen(nick), reason, ferrix_strlen(reason)) == 0;
}
static inline bool ferrix_set_mode(const char *channel, const char *modes) {
    return ferrix_raw_set_mode(channel, ferrix_strlen(channel), modes, ferrix_strlen(modes)) == 0;
}
static inline bool ferrix_set_topic(const char *channel, const char *topic) {
    return ferrix_raw_set_topic(channel, ferrix_strlen(channel), topic, ferrix_strlen(topic)) == 0;
}
static inline bool ferrix_kline(const char *mask, const char *reason) {
    return ferrix_raw_kline(mask, ferrix_strlen(mask), reason, ferrix_strlen(reason)) == 0;
}
static inline bool ferrix_gline(const char *mask, const char *reason) {
    return ferrix_raw_gline(mask, ferrix_strlen(mask), reason, ferrix_strlen(reason)) == 0;
}
static inline bool ferrix_connect(const char *server) {
    return ferrix_raw_connect(server, ferrix_strlen(server)) == 0;
}
static inline bool ferrix_squit(const char *server, const char *reason) {
    return ferrix_raw_squit(server, ferrix_strlen(server), reason, ferrix_strlen(reason)) == 0;
}
static inline bool ferrix_bot_join(const char *channel) {
    return ferrix_raw_bot_join(channel, ferrix_strlen(channel)) == 0;
}
static inline bool ferrix_bot_part(const char *channel, const char *reason) {
    return ferrix_raw_bot_part(channel, ferrix_strlen(channel), reason, ferrix_strlen(reason)) == 0;
}

/* What ferrix_bot_reply sends. Set all of it to zero first; what stays NULL
 * is left out. The last three fields are of ABI 6: servers before ferrixd 1.17
 * ignore them. */
typedef struct ferrix_bot_message {
    ferrix_str target;
    ferrix_str text;
    const char *reply_to;        /* a msgid */
    bool notice;
    const char *channel_context; /* the channel a private answer is about */
    const char *workflow;        /* the workflow this answer ends */
    bool failed;                 /* ... and it did not work out */
} ferrix_bot_message;

/* Let the plugin's bot answer a command or end a workflow. */
static inline bool ferrix_bot_reply(const ferrix_bot_message *m) {
    static char json[16 * 1024 + 512];
    ferrix_buf b = ferrix_buf_init(json, (int32_t)sizeof json);
    ferrix_buf_puts(&b, "{\"target\":");
    ferrix_buf_json_string(&b, m->target);
    ferrix_buf_puts(&b, ",\"text\":");
    ferrix_buf_json_string(&b, m->text);
    if (m->reply_to) {
        ferrix_buf_puts(&b, ",\"reply_to\":");
        ferrix_buf_json_string(&b, ferrix_cstr(m->reply_to));
    }
    if (m->channel_context) {
        ferrix_buf_puts(&b, ",\"channel_context\":");
        ferrix_buf_json_string(&b, ferrix_cstr(m->channel_context));
    }
    if (m->workflow) {
        ferrix_buf_puts(&b, ",\"workflow\":");
        ferrix_buf_json_string(&b, ferrix_cstr(m->workflow));
        if (m->failed) ferrix_buf_puts(&b, ",\"failed\":true");
    }
    ferrix_buf_puts(&b, m->notice ? ",\"notice\":true}" : ",\"notice\":false}");
    if (b.overflow) return false;
    return ferrix_raw_bot_say(b.data, b.len) == 0;
}

/* Let the plugin's bot speak. `reply_to` (a msgid) may be NULL. */
static inline bool ferrix_bot_say(ferrix_str target, ferrix_str text, const char *reply_to, bool notice) {
    ferrix_bot_message m = { target, text, reply_to, notice, 0, 0, false };
    return ferrix_bot_reply(&m);
}

/* Say which commands the bot has (ABI 6): the JSON text {"commands":[...]}, at
 * most 24 KiB. Replaces the list before; best called in ferrix_on_load. Calls
 * arrive in ferrix_on_bot_command. A plugin that calls this does not load on
 * servers before ferrixd 1.17. */
static inline bool ferrix_bot_commands(const char *json) {
    return ferrix_raw_bot_commands(json, ferrix_strlen(json)) == 0;
}

/* Report what the bot is doing (ABI 6): the JSON text of a workflow or a step,
 * at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
 * ferrix_on_bot_action. A plugin that calls this does not load on servers
 * before ferrixd 1.17. */
static inline bool ferrix_bot_workflow(const char *json) {
    return ferrix_raw_bot_workflow(json, ferrix_strlen(json)) == 0;
}

/* Queue an HTTP request. `headers_json` is a JSON object text or NULL; body
 * may be NULL. Returns the request id (> 0) or -1 not granted, -2 refused,
 * -3 busy. */
static inline int32_t ferrix_http_request(const char *method, const char *url, const char *headers_json, const char *body) {
    static char json[64 * 1024];
    ferrix_buf b = ferrix_buf_init(json, (int32_t)sizeof json);
    ferrix_buf_puts(&b, "{\"method\":");
    ferrix_buf_json_string(&b, ferrix_cstr(method ? method : "GET"));
    ferrix_buf_puts(&b, ",\"url\":");
    ferrix_buf_json_string(&b, ferrix_cstr(url));
    ferrix_buf_puts(&b, ",\"headers\":");
    ferrix_buf_puts(&b, headers_json ? headers_json : "{}");
    ferrix_buf_puts(&b, ",\"body\":");
    ferrix_buf_json_string(&b, ferrix_cstr(body ? body : ""));
    ferrix_buf_putc(&b, '}');
    if (b.overflow) return -2;
    return ferrix_raw_http_request(b.data, b.len);
}

/* ----------------------------------------------------- the alloc export */

#ifdef FERRIX_IMPLEMENTATION
static unsigned char ferrix__payload[FERRIX_PAYLOAD_CAP] __attribute__((aligned(16)));

/* The host never frees what alloc returns, so there is exactly one buffer.
 * Oversized payloads get an unwritable address: the event fails open. */
FERRIX_EXPORT(alloc) int32_t ferrix_alloc(int32_t len) {
    if (len < 0 || len > FERRIX_PAYLOAD_CAP) return 0x7fffffff;
    return (int32_t)(uintptr_t)ferrix__payload;
}

/* clang may emit calls to these for struct copies and array initializers. */
__attribute__((weak, no_builtin)) void *memcpy(void *dst, const void *src, size_t n) {
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    while (n--) *d++ = *s++;
    return dst;
}
__attribute__((weak, no_builtin)) void *memmove(void *dst, const void *src, size_t n) {
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    if (d < s) while (n--) *d++ = *s++;
    else while (n--) d[n] = s[n];
    return dst;
}
__attribute__((weak, no_builtin)) void *memset(void *dst, int c, size_t n) {
    unsigned char *d = (unsigned char *)dst;
    while (n--) *d++ = (unsigned char)c;
    return dst;
}
__attribute__((weak, no_builtin)) int memcmp(const void *a, const void *b, size_t n) {
    const unsigned char *x = (const unsigned char *)a, *y = (const unsigned char *)b;
    for (; n; n--, x++, y++) if (*x != *y) return *x - *y;
    return 0;
}
#endif /* FERRIX_IMPLEMENTATION */

#ifdef __cplusplus
}
#endif

#endif /* FERRIX_H */
