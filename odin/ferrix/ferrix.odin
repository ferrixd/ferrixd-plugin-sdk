// Odin SDK for ferrixd WASM plugins (ABI 6).
//
//	import fx "ferrix:ferrix"
//
//	@(export, link_name="ferrix_on_join")
//	on_join :: proc "c" (ptr, length: i32) -> i32 {
//		context = fx.begin()        // per-call arena as context.allocator
//		ev := fx.payload(ptr, length)
//		fx.log(fx.cat("join: ", fx.str(fx.get(ev, "nick"))))
//		return fx.ALLOW
//	}
//
// Build: odin build <dir> -target:freestanding_wasm32 -no-entry-point -o:speed
//        -collection:ferrix=<sdk>/odin -out:plugin.wasm
//
// The package exports `alloc` for you. Strings it returns live in the
// per-call arena, reset by the next `begin()`.
package ferrix

import "base:runtime"
import "core:mem"
import "core:strconv"

ABI :: 6
ALLOW :: i32(0)
BLOCK :: i32(1)

Level :: enum i32 {
	Debug = 0,
	Info  = 1,
	Warn  = 2,
	Error = 3,
}

foreign import ferrix "ferrix"

@(default_calling_convention = "c")
foreign ferrix {
	@(link_name="log") raw_log :: proc(p: [^]u8, n: i32) ---
	@(link_name="log_at") raw_log_at :: proc(level: i32, p: [^]u8, n: i32) ---
	@(link_name="set_text") raw_set_text :: proc(p: [^]u8, n: i32) ---
	@(link_name="set_reason") raw_set_reason :: proc(p: [^]u8, n: i32) ---
	@(link_name="kv_set") raw_kv_set :: proc(k: [^]u8, kl: i32, v: [^]u8, vl: i32) -> i32 ---
	@(link_name="kv_get") raw_kv_get :: proc(k: [^]u8, kl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="now_ms") raw_now_ms :: proc() -> i64 ---
	@(link_name="channel_members") raw_channel_members :: proc(c: [^]u8, cl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="user_info") raw_user_info :: proc(n: [^]u8, nl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="user_channels") raw_user_channels :: proc(n: [^]u8, nl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="channel_info") raw_channel_info :: proc(c: [^]u8, cl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="server_info") raw_server_info :: proc(o: [^]u8, cap: i32) -> i32 ---
	@(link_name="config_get") raw_config_get :: proc(k: [^]u8, kl: i32, o: [^]u8, cap: i32) -> i32 ---
	@(link_name="random_bytes") raw_random_bytes :: proc(o: [^]u8, n: i32) -> i32 ---
	@(link_name="send_notice") raw_send_notice :: proc(t: [^]u8, tl: i32, p: [^]u8, l: i32) -> i32 ---
	@(link_name="send_message") raw_send_message :: proc(t: [^]u8, tl: i32, p: [^]u8, l: i32) -> i32 ---
	@(link_name="kick") raw_kick :: proc(c: [^]u8, cl: i32, n: [^]u8, nl: i32, r: [^]u8, rl: i32) -> i32 ---
	@(link_name="set_mode") raw_set_mode :: proc(c: [^]u8, cl: i32, m: [^]u8, ml: i32) -> i32 ---
	@(link_name="set_topic") raw_set_topic :: proc(c: [^]u8, cl: i32, t: [^]u8, tl: i32) -> i32 ---
	@(link_name="kline") raw_kline :: proc(m: [^]u8, ml: i32, r: [^]u8, rl: i32) -> i32 ---
	@(link_name="gline") raw_gline :: proc(m: [^]u8, ml: i32, r: [^]u8, rl: i32) -> i32 ---
	@(link_name="connect") raw_connect :: proc(n: [^]u8, nl: i32) -> i32 ---
	@(link_name="squit") raw_squit :: proc(s: [^]u8, sl: i32, r: [^]u8, rl: i32) -> i32 ---
	@(link_name="http_request") raw_http_request :: proc(p: [^]u8, l: i32) -> i32 ---
	@(link_name="bot_join") raw_bot_join :: proc(c: [^]u8, cl: i32) -> i32 ---
	@(link_name="bot_part") raw_bot_part :: proc(c: [^]u8, cl: i32, r: [^]u8, rl: i32) -> i32 ---
	@(link_name="bot_say") raw_bot_say :: proc(p: [^]u8, l: i32) -> i32 ---
	@(link_name="bot_commands") raw_bot_commands :: proc(p: [^]u8, l: i32) -> i32 ---
	@(link_name="bot_workflow") raw_bot_workflow :: proc(p: [^]u8, l: i32) -> i32 ---
}

// ------------------------------------------------------------------ memory

PAYLOAD_CAP :: #config(FERRIX_PAYLOAD_CAP, 64 * 1024)
ARENA_CAP :: #config(FERRIX_ARENA_CAP, 512 * 1024)

@(private) payload_buf: [PAYLOAD_CAP]u8
@(private) arena_buf: [ARENA_CAP]u8
@(private) arena: mem.Arena

// The host never frees what `alloc` returns: one fixed buffer, reused.
@(export, link_name = "alloc")
alloc :: proc "c" (n: i32) -> i32 {
	if n < 0 || int(n) > PAYLOAD_CAP {
		return 0x7fffffff
	}
	return i32(uintptr(&payload_buf[0]))
}

// Start a hook call: resets the per-call arena and returns a context that
// allocates from it (`context = fx.begin()`).
begin :: proc "contextless" () -> runtime.Context {
	ctx := runtime.default_context()
	context = ctx
	mem.arena_init(&arena, arena_buf[:])
	ctx.allocator = mem.arena_allocator(&arena)
	ctx.temp_allocator = ctx.allocator
	return ctx
}

// The raw payload text of the current hook call.
payload_text :: proc "contextless" (ptr, length: i32) -> string {
	if length <= 0 {
		return ""
	}
	return string(([^]u8)(uintptr(ptr))[:length])
}

// The payload as a JSON view.
payload :: proc "contextless" (ptr, length: i32) -> Json {
	return Json(payload_text(ptr, length))
}

// ------------------------------------------------------------------ text

// Concatenate strings into the arena.
cat :: proc(parts: ..string) -> string {
	n := 0
	for p in parts {
		n += len(p)
	}
	buf := make([]u8, n)
	i := 0
	for p in parts {
		copy(buf[i:], p)
		i += len(p)
	}
	return string(buf)
}

// An integer as decimal text (in the arena).
itoa :: proc(v: i64) -> string {
	buf := make([]u8, 24)
	return strconv.write_int(buf, v, 10)
}

index_of :: proc "contextless" (hay, needle: string) -> int {
	if len(needle) == 0 {
		return 0
	}
	for i := 0; i + len(needle) <= len(hay); i += 1 {
		if hay[i] == needle[0] && hay[i:i + len(needle)] == needle {
			return i
		}
	}
	return -1
}

contains :: proc "contextless" (hay, needle: string) -> bool {
	return index_of(hay, needle) >= 0
}

starts_with :: proc "contextless" (s, prefix: string) -> bool {
	return len(s) >= len(prefix) && s[:len(prefix)] == prefix
}

to_upper_ascii :: proc(s: string) -> string {
	buf := make([]u8, len(s))
	for i in 0 ..< len(s) {
		c := s[i]
		buf[i] = c - 32 if c >= 'a' && c <= 'z' else c
	}
	return string(buf)
}

equal_fold_ascii :: proc "contextless" (a, b: string) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		x, y := a[i], b[i]
		if x >= 'A' && x <= 'Z' { x += 32 }
		if y >= 'A' && y <= 'Z' { y += 32 }
		if x != y {
			return false
		}
	}
	return true
}

// ------------------------------------------------------------------- JSON

// A zero-copy view of one JSON value; an absent value is "".
Json :: distinct string

@(private)
is_ws :: #force_inline proc "contextless" (c: u8) -> bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

@(private)
skip_ws :: proc "contextless" (s: string, i: int) -> int {
	i := i
	for i < len(s) && is_ws(s[i]) {
		i += 1
	}
	return i
}

@(private)
skip_string :: proc "contextless" (s: string, i: int) -> int {
	for j := i + 1; j < len(s); j += 1 {
		switch s[j] {
		case '"':
			return j + 1
		case '\\':
			j += 1
		}
	}
	return -1
}

@(private)
skip_value :: proc "contextless" (s: string, start: int) -> int {
	i := skip_ws(s, start)
	if i >= len(s) {
		return -1
	}
	depth := 0
	for {
		if i >= len(s) {
			return -1
		}
		c := s[i]
		if c == '"' {
			i = skip_string(s, i)
			if i < 0 {
				return -1
			}
		} else if c == '{' || c == '[' {
			depth += 1
			i += 1
		} else if c == '}' || c == ']' {
			if depth == 0 {
				return -1
			}
			depth -= 1
			i += 1
		} else if depth > 0 && (c == ',' || c == ':' || is_ws(c)) {
			i += 1
		} else {
			from := i
			for i < len(s) && s[i] != ',' && s[i] != '}' && s[i] != ']' && !is_ws(s[i]) {
				i += 1
			}
			if i == from {
				return -1
			}
		}
		if depth == 0 {
			return i
		}
	}
}

// Field `key` of an object.
get :: proc "contextless" (j: Json, key: string) -> Json {
	s := string(j)
	i := skip_ws(s, 0)
	if i >= len(s) || s[i] != '{' {
		return ""
	}
	i = skip_ws(s, i + 1)
	for i < len(s) && s[i] == '"' {
		kend := skip_string(s, i)
		if kend < 0 {
			return ""
		}
		match := s[i + 1:kend - 1] == key
		i = skip_ws(s, kend)
		if i >= len(s) || s[i] != ':' {
			return ""
		}
		vstart := skip_ws(s, i + 1)
		vend := skip_value(s, vstart)
		if vend < 0 {
			return ""
		}
		if match {
			return Json(s[vstart:vend])
		}
		i = skip_ws(s, vend)
		if i >= len(s) || s[i] != ',' {
			return ""
		}
		i = skip_ws(s, i + 1)
	}
	return ""
}

// Element `index` of an array.
at :: proc "contextless" (j: Json, index: int) -> Json {
	s := string(j)
	i := skip_ws(s, 0)
	if i >= len(s) || s[i] != '[' {
		return ""
	}
	i = skip_ws(s, i + 1)
	if i < len(s) && s[i] == ']' {
		return ""
	}
	for k := 0; i < len(s); k += 1 {
		end := skip_value(s, i)
		if end < 0 {
			return ""
		}
		if k == index {
			return Json(s[i:end])
		}
		i = skip_ws(s, end)
		if i >= len(s) || s[i] != ',' {
			return ""
		}
		i = skip_ws(s, i + 1)
	}
	return ""
}

// Number of array elements.
count :: proc "contextless" (j: Json) -> int {
	n := 0
	for len(at(j, n)) > 0 {
		n += 1
	}
	return n
}

present :: proc "contextless" (j: Json) -> bool { return len(j) > 0 }
is_null :: proc "contextless" (j: Json) -> bool { return j == "null" }
is_string :: proc "contextless" (j: Json) -> bool { return len(j) >= 2 && j[0] == '"' }

to_int :: proc "contextless" (j: Json, fallback: i64 = 0) -> i64 {
	s := string(j)
	i := 0
	neg := false
	if len(s) > 0 && s[0] == '-' {
		neg = true
		i = 1
	}
	if i >= len(s) || s[i] < '0' || s[i] > '9' {
		return fallback
	}
	v: i64 = 0
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		v = v * 10 + i64(s[i] - '0')
		i += 1
	}
	return -v if neg else v
}

to_bool :: proc "contextless" (j: Json, fallback := false) -> bool {
	if j == "true" { return true }
	if j == "false" { return false }
	return fallback
}

@(private)
hex4 :: proc "contextless" (s: string, i: int) -> int {
	if i + 4 > len(s) {
		return -1
	}
	v := 0
	for k in 0 ..< 4 {
		c := s[i + k]
		v <<= 4
		switch c {
		case '0' ..= '9': v |= int(c - '0')
		case 'a' ..= 'f': v |= int(c - 'a' + 10)
		case 'A' ..= 'F': v |= int(c - 'A' + 10)
		case: return -1
		}
	}
	return v
}

@(private)
decode :: proc(body: string) -> string {
	out := make([]u8, len(body))
	n := 0
	for i := 0; i < len(body); i += 1 {
		c := body[i]
		if c != '\\' {
			out[n] = c
			n += 1
			continue
		}
		i += 1
		if i >= len(body) {
			break
		}
		switch body[i] {
		case 'n': out[n] = '\n'; n += 1
		case 'r': out[n] = '\r'; n += 1
		case 't': out[n] = '\t'; n += 1
		case 'b': out[n] = 8; n += 1
		case 'f': out[n] = 12; n += 1
		case 'u':
			cp := hex4(body, i + 1)
			if cp < 0 {
				cp = 0xFFFD
			} else {
				i += 4
			}
			if cp >= 0xD800 && cp < 0xDC00 && i + 6 < len(body) && body[i + 1] == '\\' && body[i + 2] == 'u' {
				lo := hex4(body, i + 3)
				if lo >= 0xDC00 && lo < 0xE000 {
					cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
					i += 6
				}
			}
			if cp >= 0xD800 && cp < 0xE000 {
				cp = 0xFFFD
			}
			// an escape is never shorter than its UTF-8 encoding: it fits
			switch {
			case cp < 0x80:
				out[n] = u8(cp); n += 1
			case cp < 0x800:
				out[n] = u8(0xC0 | (cp >> 6)); out[n + 1] = u8(0x80 | (cp & 0x3F)); n += 2
			case cp < 0x10000:
				out[n] = u8(0xE0 | (cp >> 12)); out[n + 1] = u8(0x80 | ((cp >> 6) & 0x3F))
				out[n + 2] = u8(0x80 | (cp & 0x3F)); n += 3
			case:
				out[n] = u8(0xF0 | (cp >> 18)); out[n + 1] = u8(0x80 | ((cp >> 12) & 0x3F))
				out[n + 2] = u8(0x80 | ((cp >> 6) & 0x3F)); out[n + 3] = u8(0x80 | (cp & 0x3F)); n += 4
			}
		case:
			out[n] = body[i]
			n += 1
		}
	}
	return string(out[:n])
}

// Decoded string value, or `fallback` when not a string.
str :: proc(j: Json, fallback := "") -> string {
	if !is_string(j) {
		return fallback
	}
	body := string(j[1:len(j) - 1])
	for i in 0 ..< len(body) {
		if body[i] == '\\' {
			return decode(body)
		}
	}
	return body
}

// `s` as a quoted JSON string (in the arena).
quote :: proc(s: string) -> string {
	hex := "0123456789abcdef"
	out := make([]u8, len(s) * 6 + 2)
	n := 0
	out[n] = '"'; n += 1
	for i in 0 ..< len(s) {
		c := s[i]
		switch c {
		case '"': out[n] = '\\'; out[n + 1] = '"'; n += 2
		case '\\': out[n] = '\\'; out[n + 1] = '\\'; n += 2
		case '\n': out[n] = '\\'; out[n + 1] = 'n'; n += 2
		case '\r': out[n] = '\\'; out[n + 1] = 'r'; n += 2
		case '\t': out[n] = '\\'; out[n + 1] = 't'; n += 2
		case:
			if c < 0x20 {
				out[n] = '\\'; out[n + 1] = 'u'; out[n + 2] = '0'; out[n + 3] = '0'
				out[n + 4] = hex[c >> 4]; out[n + 5] = hex[c & 15]; n += 6
			} else {
				out[n] = c; n += 1
			}
		}
	}
	out[n] = '"'; n += 1
	return string(out[:n])
}

// --------------------------------------------------------------- host API

@(private)
sp :: #force_inline proc "contextless" (s: string) -> ([^]u8, i32) {
	return raw_data(s), i32(len(s))
}

log :: proc "contextless" (text: string) { p, n := sp(text); raw_log(p, n) }
log_at :: proc "contextless" (level: Level, text: string) { p, n := sp(text); raw_log_at(i32(level), p, n) }
// Replace the current message's text (message hooks; then return ALLOW).
set_text :: proc "contextless" (text: string) { p, n := sp(text); raw_set_text(p, n) }
// The FAIL reason when this hook blocks.
set_reason :: proc "contextless" (text: string) { p, n := sp(text); raw_set_reason(p, n) }
now_ms :: proc "contextless" () -> i64 { return raw_now_ms() }

@(private)
Query :: enum { Config, Kv, User_Info, User_Channels, Channel_Info, Channel_Members, Server_Info }

// ferrixd's "returns the needed length, writes when it fits" contract.
@(private)
query :: proc(which: Query, arg: string) -> (string, bool) {
	a, al := sp(arg)
	cap := 1024
	for _ in 0 ..< 3 {
		buf := make([]u8, cap)
		o := raw_data(buf)
		c := i32(cap)
		n: i32
		switch which {
		case .Config: n = raw_config_get(a, al, o, c)
		case .Kv: n = raw_kv_get(a, al, o, c)
		case .User_Info: n = raw_user_info(a, al, o, c)
		case .User_Channels: n = raw_user_channels(a, al, o, c)
		case .Channel_Info: n = raw_channel_info(a, al, o, c)
		case .Channel_Members: n = raw_channel_members(a, al, o, c)
		case .Server_Info: n = raw_server_info(o, c)
		}
		if n < 0 {
			return "", false
		}
		if int(n) <= cap {
			return string(buf[:n]), true
		}
		cap = int(n)
	}
	return "", false
}

// A setting from `[plugins.config.<plugin>]`.
config :: proc(key: string) -> (string, bool) { return query(.Config, key) }

config_or :: proc(key, fallback: string) -> string {
	v, ok := query(.Config, key)
	return v if ok else fallback
}

kv_get :: proc(key: string) -> (string, bool) { return query(.Kv, key) }

// Store a value (empty deletes); false when a bound was exceeded.
kv_set :: proc "contextless" (key, value: string) -> bool {
	k, kl := sp(key)
	v, vl := sp(value)
	return raw_kv_set(k, kl, v, vl) == 0
}

user_info :: proc(nick: string) -> (Json, bool) { s, ok := query(.User_Info, nick); return Json(s), ok }
user_channels :: proc(nick: string) -> (Json, bool) { s, ok := query(.User_Channels, nick); return Json(s), ok }
channel_info :: proc(channel: string) -> (Json, bool) { s, ok := query(.Channel_Info, channel); return Json(s), ok }
channel_members :: proc(channel: string) -> (Json, bool) { s, ok := query(.Channel_Members, channel); return Json(s), ok }
server_info :: proc() -> (Json, bool) { s, ok := query(.Server_Info, ""); return Json(s), ok }

// Fill `buf` (≤ 256 bytes) from the host CSPRNG.
random_bytes :: proc "contextless" (buf: []u8) -> bool {
	return raw_random_bytes(raw_data(buf), i32(len(buf))) == i32(len(buf))
}

// Actions: true when queued, false when refused.

send_notice :: proc "contextless" (target, text: string) -> bool {
	t, tl := sp(target); p, n := sp(text)
	return raw_send_notice(t, tl, p, n) == 0
}
send_message :: proc "contextless" (target, text: string) -> bool {
	t, tl := sp(target); p, n := sp(text)
	return raw_send_message(t, tl, p, n) == 0
}
kick :: proc "contextless" (channel, nick: string, reason := "") -> bool {
	c, cl := sp(channel); k, kl := sp(nick); r, rl := sp(reason)
	return raw_kick(c, cl, k, kl, r, rl) == 0
}
set_mode :: proc "contextless" (channel, modes: string) -> bool {
	c, cl := sp(channel); m, ml := sp(modes)
	return raw_set_mode(c, cl, m, ml) == 0
}
set_topic :: proc "contextless" (channel, topic: string) -> bool {
	c, cl := sp(channel); t, tl := sp(topic)
	return raw_set_topic(c, cl, t, tl) == 0
}
kline :: proc "contextless" (mask, reason: string) -> bool {
	m, ml := sp(mask); r, rl := sp(reason)
	return raw_kline(m, ml, r, rl) == 0
}
gline :: proc "contextless" (mask, reason: string) -> bool {
	m, ml := sp(mask); r, rl := sp(reason)
	return raw_gline(m, ml, r, rl) == 0
}
connect :: proc "contextless" (server: string) -> bool { s, sl := sp(server); return raw_connect(s, sl) == 0 }
squit :: proc "contextless" (server, reason: string) -> bool {
	s, sl := sp(server); r, rl := sp(reason)
	return raw_squit(s, sl, r, rl) == 0
}
bot_join :: proc "contextless" (channel: string) -> bool { c, cl := sp(channel); return raw_bot_join(c, cl) == 0 }
bot_part :: proc "contextless" (channel: string, reason := "") -> bool {
	c, cl := sp(channel); r, rl := sp(reason)
	return raw_bot_part(c, cl, r, rl) == 0
}

// Let the plugin's bot speak. `reply_to` is a msgid ("" for none).
// `channel_context` is the channel a private answer is about, `workflow` the one
// this answer ends, `failed` or not (ABI 6; servers before 1.17 ignore them).
bot_say :: proc(target, text: string, reply_to := "", notice := false, channel_context := "", workflow := "", failed := false) -> bool {
	reply := cat(`,"reply_to":`, quote(reply_to)) if len(reply_to) > 0 else ""
	channel := cat(`,"channel_context":`, quote(channel_context)) if len(channel_context) > 0 else ""
	ends := cat(`,"workflow":`, quote(workflow), `,"failed":true` if failed else "") if len(workflow) > 0 else ""
	js := cat(`{"target":`, quote(target), `,"text":`, quote(text), reply, channel, ends, `,"notice":true}` if notice else `,"notice":false}`)
	p, n := sp(js)
	return raw_bot_say(p, n) == 0
}

// Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`,
// at most 24 KiB. Replaces the list before; best called in `ferrix_on_load`.
// Calls arrive in `ferrix_on_bot_command`. A plugin that calls this does not
// load on servers before ferrixd 1.17.
bot_commands :: proc "contextless" (json: string) -> bool { p, n := sp(json); return raw_bot_commands(p, n) == 0 }

// Report what the bot is doing (ABI 6): the JSON text of a workflow or a
// step, at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
// `ferrix_on_bot_action`. A plugin that calls this does not load on servers
// before ferrixd 1.17.
bot_workflow :: proc "contextless" (json: string) -> bool { p, n := sp(json); return raw_bot_workflow(p, n) == 0 }

// Queue an HTTP request: id (> 0), or -1 not granted, -2 refused, -3 busy.
// `headers` is a JSON object text such as `{"Accept":"application/json"}`.
http_request :: proc(method, url: string, headers := "{}", body := "") -> i32 {
	js := cat(`{"method":`, quote(method if len(method) > 0 else "GET"), `,"url":`, quote(url),
		`,"headers":`, headers, `,"body":`, quote(body), "}")
	p, n := sp(js)
	return raw_http_request(p, n)
}
