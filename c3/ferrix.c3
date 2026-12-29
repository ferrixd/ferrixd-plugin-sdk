// C3 SDK for ferrixd WASM plugins (ABI 6). Works without the C3 standard
// library and without libc (`--use-stdlib=no --link-libc=no`).
//
//   import ferrix;
//   fn int on_join(int ptr, int len) @export("ferrix_on_join")
//   {
//       ferrix::begin();
//       Json ev = ferrix::payload(ptr, len);
//       ferrix::log(ferrix::cat("join: ", ev.get("nick").str()));
//       return ferrix::ALLOW;
//   }
//
// Build: c3c compile --target wasm32 --no-entry --use-stdlib=no --link-libc=no
//        -O3 -o plugin plugin.c3 <sdk>/c3/ferrix.c3
//
// The module exports `alloc`. Strings it returns live in a per-call arena,
// reset by `begin()`.
module ferrix;

const int ABI = 6;
const int ALLOW = 0;
const int BLOCK = 1;

enum Level : int
{
	DEBUG,
	INFO,
	WARN,
	ERROR
}

// The raw `ferrix` imports, exactly as ferrixd declares them.
extern fn void raw_log(char* p, int n) @wasm("ferrix", "log");
extern fn void raw_log_at(int level, char* p, int n) @wasm("ferrix", "log_at");
extern fn void raw_set_text(char* p, int n) @wasm("ferrix", "set_text");
extern fn void raw_set_reason(char* p, int n) @wasm("ferrix", "set_reason");
extern fn int raw_kv_set(char* k, int kl, char* v, int vl) @wasm("ferrix", "kv_set");
extern fn int raw_kv_get(char* k, int kl, char* o, int cap) @wasm("ferrix", "kv_get");
extern fn long raw_now_ms() @wasm("ferrix", "now_ms");
extern fn int raw_channel_members(char* c, int cl, char* o, int cap) @wasm("ferrix", "channel_members");
extern fn int raw_user_info(char* n, int nl, char* o, int cap) @wasm("ferrix", "user_info");
extern fn int raw_user_channels(char* n, int nl, char* o, int cap) @wasm("ferrix", "user_channels");
extern fn int raw_channel_info(char* c, int cl, char* o, int cap) @wasm("ferrix", "channel_info");
extern fn int raw_server_info(char* o, int cap) @wasm("ferrix", "server_info");
extern fn int raw_config_get(char* k, int kl, char* o, int cap) @wasm("ferrix", "config_get");
extern fn int raw_random_bytes(char* o, int n) @wasm("ferrix", "random_bytes");
extern fn int raw_send_notice(char* t, int tl, char* p, int l) @wasm("ferrix", "send_notice");
extern fn int raw_send_message(char* t, int tl, char* p, int l) @wasm("ferrix", "send_message");
extern fn int raw_kick(char* c, int cl, char* n, int nl, char* r, int rl) @wasm("ferrix", "kick");
extern fn int raw_set_mode(char* c, int cl, char* m, int ml) @wasm("ferrix", "set_mode");
extern fn int raw_set_topic(char* c, int cl, char* t, int tl) @wasm("ferrix", "set_topic");
extern fn int raw_kline(char* m, int ml, char* r, int rl) @wasm("ferrix", "kline");
extern fn int raw_gline(char* m, int ml, char* r, int rl) @wasm("ferrix", "gline");
extern fn int raw_connect(char* n, int nl) @wasm("ferrix", "connect");
extern fn int raw_squit(char* s, int sl, char* r, int rl) @wasm("ferrix", "squit");
extern fn int raw_http_request(char* p, int l) @wasm("ferrix", "http_request");
extern fn int raw_bot_join(char* c, int cl) @wasm("ferrix", "bot_join");
extern fn int raw_bot_part(char* c, int cl, char* r, int rl) @wasm("ferrix", "bot_part");
extern fn int raw_bot_say(char* p, int l) @wasm("ferrix", "bot_say");
extern fn int raw_bot_commands(char* p, int l) @wasm("ferrix", "bot_commands");
extern fn int raw_bot_workflow(char* p, int l) @wasm("ferrix", "bot_workflow");

// ------------------------------------------------------------------ memory

const int PAYLOAD_CAP = 64 * 1024;
const int ARENA_CAP = 256 * 1024;

char[PAYLOAD_CAP] payload_buf @private;
char[ARENA_CAP] arena_buf @private;
usz arena_top @private;

// The host never frees what `alloc` returns: one fixed buffer, reused.
fn int alloc(int n) @export("alloc")
{
	if (n < 0 || n > PAYLOAD_CAP) return 0x7fffffff;
	return (int)(iptr)&payload_buf[0];
}

// Start a hook call: resets the per-call arena.
fn void begin()
{
	arena_top = 0;
}

// `n` bytes from the per-call arena (an empty slice when exhausted).
fn char[] scratch(usz n)
{
	if (arena_top + n > ARENA_CAP) return arena_buf[0:0];
	char[] s = arena_buf[arena_top:n];
	arena_top += n;
	return s;
}

fn void give_back(char[] buf, usz used) @private
{
	if (&buf[0] + buf.len == &arena_buf[0] + arena_top) arena_top -= buf.len - used;
}

// The raw payload text of the current hook call.
fn String payload_text(int ptr, int len)
{
	if (len <= 0) return "";
	return (String)((char*)(iptr)ptr)[0:len];
}

fn Json payload(int ptr, int len)
{
	return { payload_text(ptr, len) };
}

// -------------------------------------------------------------------- text

fn bool eq(String a, String b)
{
	if (a.len != b.len) return false;
	for (usz i = 0; i < a.len; i++) if (a[i] != b[i]) return false;
	return true;
}

fn bool eq_fold_ascii(String a, String b)
{
	if (a.len != b.len) return false;
	for (usz i = 0; i < a.len; i++)
	{
		char x = a[i];
		char y = b[i];
		if (x >= 'A' && x <= 'Z') x += 32;
		if (y >= 'A' && y <= 'Z') y += 32;
		if (x != y) return false;
	}
	return true;
}

fn bool starts_with(String s, String prefix)
{
	return s.len >= prefix.len && eq(s[0:prefix.len], prefix);
}

fn isz index_of(String hay, String needle)
{
	if (needle.len == 0) return 0;
	for (usz i = 0; i + needle.len <= hay.len; i++)
	{
		if (hay[i] == needle[0] && eq(hay[i:needle.len], needle)) return (isz)i;
	}
	return -1;
}

fn bool contains(String hay, String needle) => index_of(hay, needle) >= 0;

fn String to_upper_ascii(String s)
{
	char[] out = scratch(s.len);
	if (out.len < s.len) return "";
	for (usz i = 0; i < s.len; i++)
	{
		char c = s[i];
		out[i] = (c >= 'a' && c <= 'z') ? c - 32 : c;
	}
	return (String)out;
}

// Concatenate strings into the arena.
fn String cat(String... parts)
{
	usz total = 0;
	foreach (p : parts) total += p.len;
	char[] out = scratch(total);
	if (out.len < total) return "";
	usz i = 0;
	foreach (p : parts)
	{
		for (usz k = 0; k < p.len; k++) out[i + k] = p[k];
		i += p.len;
	}
	return (String)out;
}

// An integer as decimal text (in the arena).
fn String itoa(long v)
{
	char[24] tmp;
	usz n = 0;
	ulong u = v < 0 ? (ulong)0 - (ulong)v : (ulong)v;
	do
	{
		tmp[n++] = (char)('0' + u % 10);
		u /= 10;
	} while (u);
	char[] out = scratch(n + (v < 0 ? 1 : 0));
	if (out.len == 0) return "";
	usz i = 0;
	if (v < 0) out[i++] = '-';
	while (n) out[i++] = tmp[--n];
	return (String)out;
}

// -------------------------------------------------------------------- JSON

// A zero-copy view of one JSON value; an absent value is empty.
struct Json
{
	String raw;
}

fn bool is_ws(char c) @private @inline => c == ' ' || c == '\t' || c == '\n' || c == '\r';

fn usz skip_ws(String s, usz i) @private
{
	while (i < s.len && is_ws(s[i])) i++;
	return i;
}

fn isz skip_string(String s, usz i) @private @noinline
{
	for (i++; i < s.len; i++)
	{
		if (s[i] == '"') return (isz)i + 1;
		if (s[i] == '\\') i++;
	}
	return -1;
}

fn isz skip_value(String s, usz start) @private
{
	usz i = skip_ws(s, start);
	if (i >= s.len) return -1;
	usz depth = 0;
	while (true)
	{
		if (i >= s.len) return -1;
		char c = s[i];
		if (c == '"')
		{
			isz e = skip_string(s, i);
			if (e < 0) return -1;
			i = (usz)e;
		}
		else if (c == '{' || c == '[')
		{
			depth++;
			i++;
		}
		else if (c == '}' || c == ']')
		{
			if (depth == 0) return -1;
			depth--;
			i++;
		}
		else if (depth > 0 && (c == ',' || c == ':' || is_ws(c)))
		{
			i++;
		}
		else
		{
			usz from = i;
			while (i < s.len && s[i] != ',' && s[i] != '}' && s[i] != ']' && !is_ws(s[i])) i++;
			if (i == from) return -1;
		}
		if (depth == 0) return (isz)i;
	}
}

fn bool Json.present(self) => self.raw.len > 0;
fn bool Json.is_null(self) => eq(self.raw, "null");
fn bool Json.is_string(self) => self.raw.len >= 2 && self.raw[0] == '"';

// Field `key` of an object.
fn Json Json.get(self, String key)
{
	String s = self.raw;
	usz i = skip_ws(s, 0);
	if (i >= s.len || s[i] != '{') return { "" };
	i = skip_ws(s, i + 1);
	while (i < s.len && s[i] == '"')
	{
		isz kend = skip_string(s, i);
		if (kend < 0) break;
		bool match = eq(s[i + 1:(usz)kend - i - 2], key);
		i = skip_ws(s, (usz)kend);
		if (i >= s.len || s[i] != ':') break;
		usz vstart = skip_ws(s, i + 1);
		isz vend = skip_value(s, vstart);
		if (vend < 0) break;
		if (match) return { s[vstart:(usz)vend - vstart] };
		i = skip_ws(s, (usz)vend);
		if (i >= s.len || s[i] != ',') break;
		i = skip_ws(s, i + 1);
	}
	return { "" };
}

// Element `index` of an array.
fn Json Json.at(self, usz index)
{
	String s = self.raw;
	usz i = skip_ws(s, 0);
	if (i >= s.len || s[i] != '[') return { "" };
	i = skip_ws(s, i + 1);
	if (i < s.len && s[i] == ']') return { "" };
	for (usz k = 0; i < s.len; k++)
	{
		isz end = skip_value(s, i);
		if (end < 0) break;
		if (k == index) return { s[i:(usz)end - i] };
		i = skip_ws(s, (usz)end);
		if (i >= s.len || s[i] != ',') break;
		i = skip_ws(s, i + 1);
	}
	return { "" };
}

// Number of array elements.
fn usz Json.count(self)
{
	usz n = 0;
	while (self.at(n).present()) n++;
	return n;
}

fn long Json.to_int(self, long fallback = 0)
{
	String s = self.raw;
	usz i = 0;
	bool neg = false;
	if (s.len > 0 && s[0] == '-')
	{
		neg = true;
		i = 1;
	}
	if (i >= s.len || s[i] < '0' || s[i] > '9') return fallback;
	long v = 0;
	while (i < s.len && s[i] >= '0' && s[i] <= '9') v = v * 10 + (long)(s[i++] - '0');
	return neg ? -v : v;
}

fn bool Json.to_bool(self, bool fallback = false)
{
	if (eq(self.raw, "true")) return true;
	if (eq(self.raw, "false")) return false;
	return fallback;
}

fn int hex4(String s, usz i) @private
{
	if (i + 4 > s.len) return -1;
	int v = 0;
	for (usz k = 0; k < 4; k++)
	{
		char c = s[i + k];
		v <<= 4;
		switch
		{
			case c >= '0' && c <= '9': v |= c - '0';
			case c >= 'a' && c <= 'f': v |= c - 'a' + 10;
			case c >= 'A' && c <= 'F': v |= c - 'A' + 10;
			default: return -1;
		}
	}
	return v;
}

fn String decode(String body) @private @noinline
{
	char[] out = scratch(body.len);
	if (out.len < body.len) return "";
	usz n = 0;
	for (usz i = 0; i < body.len; i++)
	{
		char c = body[i];
		if (c != '\\')
		{
			out[n++] = c;
			continue;
		}
		if (++i >= body.len) break;
		switch (body[i])
		{
			case 'n': out[n++] = '\n';
			case 'r': out[n++] = '\r';
			case 't': out[n++] = '\t';
			case 'b': out[n++] = 8;
			case 'f': out[n++] = 12;
			case 'u':
				int cp = hex4(body, i + 1);
				if (cp < 0)
				{
					cp = 0xFFFD;
				}
				else
				{
					i += 4;
				}
				if (cp >= 0xD800 && cp < 0xDC00 && i + 6 < body.len && body[i + 1] == '\\' && body[i + 2] == 'u')
				{
					int lo = hex4(body, i + 3);
					if (lo >= 0xDC00 && lo < 0xE000)
					{
						cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
						i += 6;
					}
				}
				if (cp >= 0xD800 && cp < 0xE000) cp = 0xFFFD;
				// an escape is never shorter than its UTF-8 encoding: it fits
				if (cp < 0x80)
				{
					out[n++] = (char)cp;
				}
				else if (cp < 0x800)
				{
					out[n++] = (char)(0xC0 | (cp >> 6));
					out[n++] = (char)(0x80 | (cp & 0x3F));
				}
				else if (cp < 0x10000)
				{
					out[n++] = (char)(0xE0 | (cp >> 12));
					out[n++] = (char)(0x80 | ((cp >> 6) & 0x3F));
					out[n++] = (char)(0x80 | (cp & 0x3F));
				}
				else
				{
					out[n++] = (char)(0xF0 | (cp >> 18));
					out[n++] = (char)(0x80 | ((cp >> 12) & 0x3F));
					out[n++] = (char)(0x80 | ((cp >> 6) & 0x3F));
					out[n++] = (char)(0x80 | (cp & 0x3F));
				}
			default: out[n++] = body[i];
		}
	}
	give_back(out, n);
	return (String)out[0:n];
}

// Decoded string value, or `fallback` when not a string.
fn String Json.str(self, String fallback = "")
{
	if (!self.is_string()) return fallback;
	String body = self.raw[1:self.raw.len - 2];
	foreach (c : body) if (c == '\\') return decode(body);
	return body;
}

// `s` as a quoted JSON string (in the arena).
fn String quote(String s)
{
	String hex = "0123456789abcdef";
	char[] out = scratch(s.len * 6 + 2);
	if (out.len == 0) return "";
	usz n = 0;
	out[n++] = '"';
	foreach (c : s)
	{
		switch (c)
		{
			case '"': out[n++] = '\\'; out[n++] = '"';
			case '\\': out[n++] = '\\'; out[n++] = '\\';
			case '\n': out[n++] = '\\'; out[n++] = 'n';
			case '\r': out[n++] = '\\'; out[n++] = 'r';
			case '\t': out[n++] = '\\'; out[n++] = 't';
			default:
				if (c < 0x20)
				{
					out[n++] = '\\';
					out[n++] = 'u';
					out[n++] = '0';
					out[n++] = '0';
					out[n++] = hex[c >> 4];
					out[n++] = hex[c & 15];
				}
				else
				{
					out[n++] = c;
				}
		}
	}
	out[n++] = '"';
	give_back(out, n);
	return (String)out[0:n];
}

// ---------------------------------------------------------------- host API

fn void log(String text) => raw_log(text.ptr, (int)text.len);
fn void log_at(Level level, String text) => raw_log_at((int)level.ordinal, text.ptr, (int)text.len);
// Replace the current message's text (message hooks; then return ALLOW).
fn void set_text(String text) => raw_set_text(text.ptr, (int)text.len);
// The FAIL reason when this hook blocks.
fn void set_reason(String text) => raw_set_reason(text.ptr, (int)text.len);
fn long now_ms() => raw_now_ms();

enum Query @private
{
	CONFIG,
	KV,
	USER_INFO,
	USER_CHANNELS,
	CHANNEL_INFO,
	CHANNEL_MEMBERS,
	SERVER_INFO
}

// ferrixd's "returns the needed length, writes when it fits" contract.
fn bool query(Query which, String arg, String* result) @private
{
	usz cap = 1024;
	for (int tries = 0; tries < 3; tries++)
	{
		char[] buf = scratch(cap);
		if (buf.len < cap) return false;
		char* o = &buf[0];
		int c = (int)cap;
		int a_len = (int)arg.len;
		int n;
		switch (which)
		{
			case CONFIG: n = raw_config_get(arg.ptr, a_len, o, c);
			case KV: n = raw_kv_get(arg.ptr, a_len, o, c);
			case USER_INFO: n = raw_user_info(arg.ptr, a_len, o, c);
			case USER_CHANNELS: n = raw_user_channels(arg.ptr, a_len, o, c);
			case CHANNEL_INFO: n = raw_channel_info(arg.ptr, a_len, o, c);
			case CHANNEL_MEMBERS: n = raw_channel_members(arg.ptr, a_len, o, c);
			case SERVER_INFO: n = raw_server_info(o, c);
		}
		if (n < 0)
		{
			give_back(buf, 0);
			return false;
		}
		if ((usz)n <= cap)
		{
			give_back(buf, (usz)n);
			*result = (String)buf[0:(usz)n];
			return true;
		}
		give_back(buf, 0);
		cap = (usz)n;
	}
	return false;
}

// A setting from `[plugins.config.<plugin>]`; false when unset.
fn bool config(String key, String* value) => query(CONFIG, key, value);

fn String config_or(String key, String fallback)
{
	String v;
	return query(CONFIG, key, &v) ? v : fallback;
}

fn bool kv_get(String key, String* value) => query(KV, key, value);

// Store a value (empty deletes); false when a bound was exceeded.
fn bool kv_set(String key, String value) => raw_kv_set(key.ptr, (int)key.len, value.ptr, (int)value.len) == 0;

fn bool user_info(String nick, Json* info) => query(USER_INFO, nick, &info.raw);
fn bool user_channels(String nick, Json* list) => query(USER_CHANNELS, nick, &list.raw);
fn bool channel_info(String channel, Json* info) => query(CHANNEL_INFO, channel, &info.raw);
fn bool channel_members(String channel, Json* list) => query(CHANNEL_MEMBERS, channel, &list.raw);
fn bool server_info(Json* info) => query(SERVER_INFO, "", &info.raw);

// Fill `buf` (at most 256 bytes) from the host CSPRNG.
fn bool random_bytes(char[] buf) => raw_random_bytes(&buf[0], (int)buf.len) == (int)buf.len;

// Actions: true when queued, false when refused.

fn bool send_notice(String target, String text)
	=> raw_send_notice(target.ptr, (int)target.len, text.ptr, (int)text.len) == 0;
fn bool send_message(String target, String text)
	=> raw_send_message(target.ptr, (int)target.len, text.ptr, (int)text.len) == 0;
fn bool kick(String channel, String nick, String reason = "")
	=> raw_kick(channel.ptr, (int)channel.len, nick.ptr, (int)nick.len, reason.ptr, (int)reason.len) == 0;
fn bool set_mode(String channel, String modes)
	=> raw_set_mode(channel.ptr, (int)channel.len, modes.ptr, (int)modes.len) == 0;
fn bool set_topic(String channel, String topic)
	=> raw_set_topic(channel.ptr, (int)channel.len, topic.ptr, (int)topic.len) == 0;
fn bool kline(String mask, String reason)
	=> raw_kline(mask.ptr, (int)mask.len, reason.ptr, (int)reason.len) == 0;
fn bool gline(String mask, String reason)
	=> raw_gline(mask.ptr, (int)mask.len, reason.ptr, (int)reason.len) == 0;
fn bool connect(String server) => raw_connect(server.ptr, (int)server.len) == 0;
fn bool squit(String server, String reason)
	=> raw_squit(server.ptr, (int)server.len, reason.ptr, (int)reason.len) == 0;
fn bool bot_join(String channel) => raw_bot_join(channel.ptr, (int)channel.len) == 0;
fn bool bot_part(String channel, String reason = "")
	=> raw_bot_part(channel.ptr, (int)channel.len, reason.ptr, (int)reason.len) == 0;

// Let the plugin's bot speak. `reply_to` is a msgid ("" for none).
// `channel_context` is the channel a private answer is about, `workflow` the one
// this answer ends, `failed` or not (ABI 6; servers before 1.17 ignore them).
fn bool bot_say(String target, String text, String reply_to = "", bool notice = false,
	String channel_context = "", String workflow = "", bool failed = false)
{
	String reply = reply_to.len > 0 ? cat(`,"reply_to":`, quote(reply_to)) : "";
	String context = channel_context.len > 0 ? cat(`,"channel_context":`, quote(channel_context)) : "";
	String ends = workflow.len > 0 ? cat(`,"workflow":`, quote(workflow), failed ? `,"failed":true` : "") : "";
	String js = cat(`{"target":`, quote(target), `,"text":`, quote(text), reply, context, ends,
		notice ? `,"notice":true}` : `,"notice":false}`);
	return raw_bot_say(js.ptr, (int)js.len) == 0;
}

// Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`,
// at most 24 KiB. Replaces the list before; best called in `ferrix_on_load`.
// Calls arrive in `ferrix_on_bot_command`. A plugin that calls this does not
// load on servers before ferrixd 1.17.
fn bool bot_commands(String json) => raw_bot_commands(json.ptr, (int)json.len) == 0;

// Report what the bot is doing (ABI 6): the JSON text of a workflow or a
// step, at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
// `ferrix_on_bot_action`. A plugin that calls this does not load on servers
// before ferrixd 1.17.
fn bool bot_workflow(String json) => raw_bot_workflow(json.ptr, (int)json.len) == 0;

// Queue an HTTP request: id (> 0), or -1 not granted, -2 refused, -3 busy.
// `headers` is a JSON object text such as `{"Accept":"application/json"}`.
fn int http_request(String method, String url, String headers = "{}", String body = "")
{
	String js = cat(`{"method":`, quote(method.len > 0 ? method : "GET"), `,"url":`, quote(url),
		`,"headers":`, headers, `,"body":`, quote(body), "}");
	return raw_http_request(js.ptr, (int)js.len);
}
