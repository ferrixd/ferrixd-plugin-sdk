//! Zig SDK for ferrixd WASM plugins (ABI 6).
//!
//!     const fx = @import("ferrix");
//!     comptime { fx.exportHook("ferrix_on_join", onJoin); }
//!     fn onJoin(ev: fx.Json) fx.Verdict { ... return .allow; }
//!
//! Build: zig build-exe -target wasm32-freestanding -fno-entry -rdynamic -O ReleaseSmall
//!        --dep ferrix -Mroot=plugin.zig -Mferrix=ferrix.zig
//!
//! Every hook call gets a fresh arena (`fx.arena()`), reset when the next
//! hook starts; the payload buffer is reused and only ever grows to the
//! largest payload seen (the host never frees what `alloc` returns).
const std = @import("std");

pub const abi = 6;
/// Largest payload `alloc` accepts; bigger ones fail open.
pub const max_payload = 2 * 1024 * 1024;

pub const Verdict = enum(i32) { allow = 0, block = 1 };
pub const Level = enum(i32) { debug = 0, info = 1, warn = 2, err = 3 };

// ------------------------------------------------------------- raw imports

pub const raw = struct {
    pub extern "ferrix" fn log(ptr: [*]const u8, len: i32) void;
    pub extern "ferrix" fn log_at(level: i32, ptr: [*]const u8, len: i32) void;
    pub extern "ferrix" fn set_text(ptr: [*]const u8, len: i32) void;
    pub extern "ferrix" fn set_reason(ptr: [*]const u8, len: i32) void;
    pub extern "ferrix" fn kv_set(k: [*]const u8, kl: i32, v: [*]const u8, vl: i32) i32;
    pub extern "ferrix" fn kv_get(k: [*]const u8, kl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn now_ms() i64;
    pub extern "ferrix" fn channel_members(c: [*]const u8, cl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn user_info(n: [*]const u8, nl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn user_channels(n: [*]const u8, nl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn channel_info(c: [*]const u8, cl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn server_info(out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn config_get(k: [*]const u8, kl: i32, out: [*]u8, cap: i32) i32;
    pub extern "ferrix" fn random_bytes(out: [*]u8, len: i32) i32;
    pub extern "ferrix" fn send_notice(t: [*]const u8, tl: i32, p: [*]const u8, l: i32) i32;
    pub extern "ferrix" fn send_message(t: [*]const u8, tl: i32, p: [*]const u8, l: i32) i32;
    pub extern "ferrix" fn kick(c: [*]const u8, cl: i32, n: [*]const u8, nl: i32, r: [*]const u8, rl: i32) i32;
    pub extern "ferrix" fn set_mode(c: [*]const u8, cl: i32, m: [*]const u8, ml: i32) i32;
    pub extern "ferrix" fn set_topic(c: [*]const u8, cl: i32, t: [*]const u8, tl: i32) i32;
    pub extern "ferrix" fn kline(m: [*]const u8, ml: i32, r: [*]const u8, rl: i32) i32;
    pub extern "ferrix" fn gline(m: [*]const u8, ml: i32, r: [*]const u8, rl: i32) i32;
    pub extern "ferrix" fn connect(n: [*]const u8, nl: i32) i32;
    pub extern "ferrix" fn squit(s: [*]const u8, sl: i32, r: [*]const u8, rl: i32) i32;
    pub extern "ferrix" fn http_request(p: [*]const u8, l: i32) i32;
    pub extern "ferrix" fn bot_join(c: [*]const u8, cl: i32) i32;
    pub extern "ferrix" fn bot_part(c: [*]const u8, cl: i32, r: [*]const u8, rl: i32) i32;
    pub extern "ferrix" fn bot_say(p: [*]const u8, l: i32) i32;
    pub extern "ferrix" fn bot_commands(p: [*]const u8, l: i32) i32;
    pub extern "ferrix" fn bot_workflow(p: [*]const u8, l: i32) i32;
};

fn len32(s: []const u8) i32 {
    return @intCast(@min(s.len, std.math.maxInt(i32)));
}

// ---------------------------------------------------------------- memory

const builtin = @import("builtin");
const page = if (builtin.cpu.arch.isWasm()) std.heap.wasm_allocator else std.heap.page_allocator;
var payload_buf: []u8 = &.{};
var arena_state = std.heap.ArenaAllocator.init(page);

/// Per-call scratch allocator (reset at the start of every hook).
pub fn arena() std.mem.Allocator {
    return arena_state.allocator();
}

export fn alloc(len: i32) i32 {
    if (len < 0 or len > max_payload) return std.math.maxInt(i32);
    const n: usize = @intCast(@max(len, 1));
    if (payload_buf.len < n) {
        const size = @max(std.math.ceilPowerOfTwo(usize, n) catch n, 4096);
        if (payload_buf.len > 0) page.free(payload_buf);
        payload_buf = page.alloc(u8, size) catch {
            payload_buf = &.{};
            return std.math.maxInt(i32);
        };
    }
    return @intCast(@intFromPtr(payload_buf.ptr));
}

/// The current hook's payload bytes.
pub fn payload(ptr: i32, len: i32) []const u8 {
    if (len <= 0) return &.{};
    const p: [*]const u8 = @ptrFromInt(@as(usize, @intCast(ptr)));
    return p[0..@intCast(len)];
}

/// Export `handler` as hook `name`. The handler takes a `Json` payload and
/// returns `Verdict` or `void` (allow).
pub fn exportHook(comptime name: []const u8, comptime handler: anytype) void {
    const H = struct {
        fn call(ptr: i32, len: i32) callconv(.c) i32 {
            _ = arena_state.reset(.retain_capacity);
            return verdict(handler(Json{ .raw = payload(ptr, len) }));
        }
    };
    @export(&H.call, .{ .name = name });
}

/// Like `exportHook`, but the handler receives the raw payload bytes (for
/// the v1 `ferrix_on_message`, whose payload is the bare text).
pub fn exportRawHook(comptime name: []const u8, comptime handler: anytype) void {
    const H = struct {
        fn call(ptr: i32, len: i32) callconv(.c) i32 {
            _ = arena_state.reset(.retain_capacity);
            return verdict(handler(payload(ptr, len)));
        }
    };
    @export(&H.call, .{ .name = name });
}

inline fn verdict(result: anytype) i32 {
    return if (@TypeOf(result) == Verdict) @intFromEnum(result) else 0;
}

// ------------------------------------------------------------------ JSON

fn isWs(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

fn skipWs(s: []const u8, i: usize) usize {
    var j = i;
    while (j < s.len and isWs(s[j])) j += 1;
    return j;
}

noinline fn skipString(s: []const u8, start: usize) ?usize {
    var i = start + 1;
    while (i < s.len) : (i += 1) {
        switch (s[i]) {
            '"' => return i + 1,
            '\\' => i += 1,
            else => {},
        }
    }
    return null;
}

fn skipValue(s: []const u8, start: usize) ?usize {
    var i = skipWs(s, start);
    var depth: usize = 0;
    if (i >= s.len) return null;
    while (true) {
        if (i >= s.len) return null;
        const c = s[i];
        if (c == '"') {
            i = skipString(s, i) orelse return null;
        } else if (c == '{' or c == '[') {
            depth += 1;
            i += 1;
        } else if (c == '}' or c == ']') {
            if (depth == 0) return null;
            depth -= 1;
            i += 1;
        } else if (depth > 0 and (c == ',' or c == ':' or isWs(c))) {
            i += 1;
        } else {
            const from = i;
            while (i < s.len and s[i] != ',' and s[i] != '}' and s[i] != ']' and !isWs(s[i])) i += 1;
            if (i == from) return null;
        }
        if (depth == 0) return i;
    }
}

/// A zero-copy view of a JSON value. Missing values have `raw.len == 0`.
pub const Json = struct {
    raw: []const u8,

    pub fn of(text: []const u8) Json {
        return .{ .raw = text };
    }

    pub fn present(self: Json) bool {
        return self.raw.len > 0;
    }
    pub fn isNull(self: Json) bool {
        return std.mem.eql(u8, self.raw, "null");
    }
    pub fn isString(self: Json) bool {
        return self.raw.len >= 2 and self.raw[0] == '"';
    }

    /// Field of an object.
    pub fn get(self: Json, key: []const u8) Json {
        const s = self.raw;
        var i = skipWs(s, 0);
        if (i >= s.len or s[i] != '{') return .{ .raw = &.{} };
        i = skipWs(s, i + 1);
        while (i < s.len and s[i] == '"') {
            const kend = skipString(s, i) orelse break;
            const k = s[i + 1 .. kend - 1];
            i = skipWs(s, kend);
            if (i >= s.len or s[i] != ':') break;
            const vstart = skipWs(s, i + 1);
            const vend = skipValue(s, vstart) orelse break;
            if (std.mem.eql(u8, k, key)) return .{ .raw = s[vstart..vend] };
            i = skipWs(s, vend);
            if (i >= s.len or s[i] != ',') break;
            i = skipWs(s, i + 1);
        }
        return .{ .raw = &.{} };
    }

    /// Element of an array.
    pub fn at(self: Json, index: usize) Json {
        const s = self.raw;
        var i = skipWs(s, 0);
        if (i >= s.len or s[i] != '[') return .{ .raw = &.{} };
        i = skipWs(s, i + 1);
        if (i < s.len and s[i] == ']') return .{ .raw = &.{} };
        var n: usize = 0;
        while (i < s.len) : (n += 1) {
            const end = skipValue(s, i) orelse break;
            if (n == index) return .{ .raw = s[i..end] };
            i = skipWs(s, end);
            if (i >= s.len or s[i] != ',') break;
            i = skipWs(s, i + 1);
        }
        return .{ .raw = &.{} };
    }

    /// Number of array elements.
    pub fn count(self: Json) usize {
        var n: usize = 0;
        while (self.at(n).present()) n += 1;
        return n;
    }

    pub fn int(self: Json) ?i64 {
        var end: usize = 0;
        while (end < self.raw.len and (self.raw[end] == '-' or std.ascii.isDigit(self.raw[end]))) end += 1;
        return std.fmt.parseInt(i64, self.raw[0..end], 10) catch null;
    }

    pub fn boolean(self: Json) ?bool {
        if (std.mem.eql(u8, self.raw, "true")) return true;
        if (std.mem.eql(u8, self.raw, "false")) return false;
        return null;
    }

    /// Decoded string value; `null` when not a string. Plain strings are
    /// returned without copying; escaped ones are decoded into the arena.
    pub fn string(self: Json) ?[]const u8 {
        if (!self.isString()) return null;
        const body = self.raw[1 .. self.raw.len - 1];
        if (std.mem.indexOfScalar(u8, body, '\\') == null) return body;
        return decode(body) catch null;
    }

    /// String value or `fallback`.
    pub fn str(self: Json, fallback: []const u8) []const u8 {
        return self.string() orelse fallback;
    }
};

fn hex4(s: []const u8) ?u21 {
    if (s.len < 4) return null;
    return std.fmt.parseInt(u21, s[0..4], 16) catch null;
}

noinline fn decode(body: []const u8) ![]const u8 {
    var out = try std.ArrayList(u8).initCapacity(arena(), body.len);
    var i: usize = 0;
    while (i < body.len) : (i += 1) {
        const c = body[i];
        if (c != '\\') {
            out.appendAssumeCapacity(c);
            continue;
        }
        i += 1;
        if (i >= body.len) break;
        const e = body[i];
        const simple: ?u8 = switch (e) {
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'b' => 8,
            'f' => 12,
            'u' => null,
            else => e,
        };
        if (simple) |b| {
            out.appendAssumeCapacity(b);
            continue;
        }
        var cp: u21 = hex4(body[i + 1 ..]) orelse 0xFFFD;
        if (cp != 0xFFFD or body.len >= i + 5) i += 4;
        if (cp >= 0xD800 and cp < 0xDC00 and i + 6 < body.len and body[i + 1] == '\\' and body[i + 2] == 'u') {
            if (hex4(body[i + 3 ..])) |lo| {
                if (lo >= 0xDC00 and lo < 0xE000) {
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    i += 6;
                }
            }
        }
        if (cp >= 0xD800 and cp < 0xE000) cp = 0xFFFD;
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &buf) catch 0;
        try out.appendSlice(arena(), buf[0..n]);
    }
    return out.items;
}

/// Append `s` to `out` as a quoted JSON string.
pub fn writeJsonString(out: *std.ArrayList(u8), s: []const u8) !void {
    const a = arena();
    try out.append(a, '"');
    for (s) |c| {
        switch (c) {
            '"' => try out.appendSlice(a, "\\\""),
            '\\' => try out.appendSlice(a, "\\\\"),
            '\n' => try out.appendSlice(a, "\\n"),
            '\r' => try out.appendSlice(a, "\\r"),
            '\t' => try out.appendSlice(a, "\\t"),
            0...8, 11, 12, 14...31 => {
                const hex = "0123456789abcdef";
                try out.appendSlice(a, &[_]u8{ '\\', 'u', '0', '0', hex[c >> 4], hex[c & 15] });
            },
            else => try out.append(a, c),
        }
    }
    try out.append(a, '"');
}

/// Byte offset of `needle` in `haystack`. A plain loop: `std.mem.indexOf`
/// builds a skip table per call, which costs far more fuel under wasmi than
/// it saves on IRC-sized text.
pub fn indexOf(haystack: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0) return 0;
    if (needle.len > haystack.len) return null;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (haystack[i] == needle[0] and std.mem.eql(u8, haystack[i .. i + needle.len], needle)) return i;
    }
    return null;
}

pub fn contains(haystack: []const u8, needle: []const u8) bool {
    return indexOf(haystack, needle) != null;
}

/// Format into the per-call arena.
pub fn fmt(comptime f: []const u8, args: anytype) []const u8 {
    return std.fmt.allocPrint(arena(), f, args) catch "";
}

// -------------------------------------------------------- host functions

pub fn log(text: []const u8) void {
    raw.log(text.ptr, len32(text));
}
pub fn logAt(level: Level, text: []const u8) void {
    raw.log_at(@intFromEnum(level), text.ptr, len32(text));
}
pub fn setText(text: []const u8) void {
    raw.set_text(text.ptr, len32(text));
}
pub fn setReason(text: []const u8) void {
    raw.set_reason(text.ptr, len32(text));
}
pub fn nowMs() i64 {
    return raw.now_ms();
}

const QueryFn = *const fn (ctx: []const u8, out: [*]u8, cap: i32) i32;

fn query(ctx: []const u8, comptime f: fn ([*]const u8, i32, [*]u8, i32) callconv(.c) i32) ?[]const u8 {
    var cap: usize = 1024;
    var tries: usize = 0;
    while (tries < 3) : (tries += 1) {
        const buf = arena().alloc(u8, cap) catch return null;
        const n = f(ctx.ptr, len32(ctx), buf.ptr, @intCast(cap));
        if (n < 0) return null;
        const needed: usize = @intCast(n);
        if (needed <= cap) return buf[0..needed];
        cap = needed;
    }
    return null;
}

/// Operator setting from `[plugins.config.<plugin>]`.
pub fn config(key: []const u8) ?[]const u8 {
    return query(key, raw.config_get);
}
pub fn configOr(key: []const u8, fallback: []const u8) []const u8 {
    return config(key) orelse fallback;
}
pub fn kvGet(key: []const u8) ?[]const u8 {
    return query(key, raw.kv_get);
}
/// Store a value (empty deletes); false when a bound was exceeded.
pub fn kvSet(key: []const u8, value: []const u8) bool {
    return raw.kv_set(key.ptr, len32(key), value.ptr, len32(value)) == 0;
}
pub fn userInfo(nick: []const u8) ?Json {
    return if (query(nick, raw.user_info)) |t| Json.of(t) else null;
}
pub fn userChannels(nick: []const u8) ?Json {
    return if (query(nick, raw.user_channels)) |t| Json.of(t) else null;
}
pub fn channelInfo(channel: []const u8) ?Json {
    return if (query(channel, raw.channel_info)) |t| Json.of(t) else null;
}
pub fn channelMembers(channel: []const u8) ?Json {
    return if (query(channel, raw.channel_members)) |t| Json.of(t) else null;
}
pub fn serverInfo() ?Json {
    var cap: usize = 1024;
    const buf = arena().alloc(u8, cap) catch return null;
    const n = raw.server_info(buf.ptr, @intCast(cap));
    if (n < 0) return null;
    if (@as(usize, @intCast(n)) <= cap) return Json.of(buf[0..@intCast(n)]);
    cap = @intCast(n);
    const big = arena().alloc(u8, cap) catch return null;
    const m = raw.server_info(big.ptr, @intCast(cap));
    if (m < 0 or @as(usize, @intCast(m)) > cap) return null;
    return Json.of(big[0..@intCast(m)]);
}
/// Fill `out` (≤ 256 bytes) from the host CSPRNG.
pub fn randomBytes(out: []u8) bool {
    return raw.random_bytes(out.ptr, len32(out)) == len32(out);
}

// Actions: true when queued, false when refused.
pub fn sendNotice(target: []const u8, text: []const u8) bool {
    return raw.send_notice(target.ptr, len32(target), text.ptr, len32(text)) == 0;
}
pub fn sendMessage(target: []const u8, text: []const u8) bool {
    return raw.send_message(target.ptr, len32(target), text.ptr, len32(text)) == 0;
}
pub fn kick(channel: []const u8, nick: []const u8, reason: []const u8) bool {
    return raw.kick(channel.ptr, len32(channel), nick.ptr, len32(nick), reason.ptr, len32(reason)) == 0;
}
pub fn setMode(channel: []const u8, modes: []const u8) bool {
    return raw.set_mode(channel.ptr, len32(channel), modes.ptr, len32(modes)) == 0;
}
pub fn setTopic(channel: []const u8, topic: []const u8) bool {
    return raw.set_topic(channel.ptr, len32(channel), topic.ptr, len32(topic)) == 0;
}
pub fn kline(mask: []const u8, reason: []const u8) bool {
    return raw.kline(mask.ptr, len32(mask), reason.ptr, len32(reason)) == 0;
}
pub fn gline(mask: []const u8, reason: []const u8) bool {
    return raw.gline(mask.ptr, len32(mask), reason.ptr, len32(reason)) == 0;
}
pub fn connect(server: []const u8) bool {
    return raw.connect(server.ptr, len32(server)) == 0;
}
pub fn squit(server: []const u8, reason: []const u8) bool {
    return raw.squit(server.ptr, len32(server), reason.ptr, len32(reason)) == 0;
}
pub fn botJoin(channel: []const u8) bool {
    return raw.bot_join(channel.ptr, len32(channel)) == 0;
}
pub fn botPart(channel: []const u8, reason: []const u8) bool {
    return raw.bot_part(channel.ptr, len32(channel), reason.ptr, len32(reason)) == 0;
}

pub const BotSay = struct {
    target: []const u8,
    text: []const u8,
    reply_to: ?[]const u8 = null,
    notice: bool = false,
    /// The channel a private answer is about (ABI 6; older servers ignore it).
    channel_context: ?[]const u8 = null,
    /// The workflow this answer ends (ABI 6; older servers ignore it).
    workflow: ?[]const u8 = null,
    /// The workflow did not work out.
    failed: bool = false,
};

/// Let the plugin's bot speak.
pub fn botSay(msg: BotSay) bool {
    var out: std.ArrayList(u8) = .empty;
    const a = arena();
    out.appendSlice(a, "{\"target\":") catch return false;
    writeJsonString(&out, msg.target) catch return false;
    out.appendSlice(a, ",\"text\":") catch return false;
    writeJsonString(&out, msg.text) catch return false;
    if (msg.reply_to) |r| {
        out.appendSlice(a, ",\"reply_to\":") catch return false;
        writeJsonString(&out, r) catch return false;
    }
    if (msg.channel_context) |c| {
        out.appendSlice(a, ",\"channel_context\":") catch return false;
        writeJsonString(&out, c) catch return false;
    }
    if (msg.workflow) |w| {
        out.appendSlice(a, ",\"workflow\":") catch return false;
        writeJsonString(&out, w) catch return false;
        if (msg.failed) out.appendSlice(a, ",\"failed\":true") catch return false;
    }
    out.appendSlice(a, if (msg.notice) ",\"notice\":true}" else ",\"notice\":false}") catch return false;
    return raw.bot_say(out.items.ptr, len32(out.items)) == 0;
}

/// Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`,
/// at most 24 KiB. Replaces the list before; best called in `ferrix_on_load`.
/// Calls arrive in `ferrix_on_bot_command`. A plugin that calls this does not
/// load on servers before ferrixd 1.17.
pub fn botCommands(json: []const u8) bool {
    return raw.bot_commands(json.ptr, len32(json)) == 0;
}

/// Report what the bot is doing (ABI 6): the JSON text of a workflow or a
/// step, at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
/// `ferrix_on_bot_action`. A plugin that calls this does not load on servers
/// before ferrixd 1.17.
pub fn botWorkflow(json: []const u8) bool {
    return raw.bot_workflow(json.ptr, len32(json)) == 0;
}

/// `s` as a JSON string with its quotes, for the texts above (per-call arena).
pub fn quote(s: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    writeJsonString(&out, s) catch return "\"\"";
    return out.items;
}

pub const HttpError = error{ NotGranted, Refused, Busy };

pub const HttpRequest = struct {
    method: []const u8 = "GET",
    url: []const u8,
    /// Header name/value pairs.
    headers: []const [2][]const u8 = &.{},
    body: []const u8 = "",
};

/// Queue an HTTP request; the answer arrives in `ferrix_on_http_response`.
pub fn httpRequest(req: HttpRequest) HttpError!i32 {
    var out: std.ArrayList(u8) = .empty;
    const a = arena();
    out.appendSlice(a, "{\"method\":") catch return error.Refused;
    writeJsonString(&out, req.method) catch return error.Refused;
    out.appendSlice(a, ",\"url\":") catch return error.Refused;
    writeJsonString(&out, req.url) catch return error.Refused;
    out.appendSlice(a, ",\"headers\":{") catch return error.Refused;
    for (req.headers, 0..) |h, i| {
        if (i > 0) out.append(a, ',') catch return error.Refused;
        writeJsonString(&out, h[0]) catch return error.Refused;
        out.append(a, ':') catch return error.Refused;
        writeJsonString(&out, h[1]) catch return error.Refused;
    }
    out.appendSlice(a, "},\"body\":") catch return error.Refused;
    writeJsonString(&out, req.body) catch return error.Refused;
    out.append(a, '}') catch return error.Refused;
    const id = raw.http_request(out.items.ptr, len32(out.items));
    return switch (id) {
        -1 => error.NotGranted,
        -3 => error.Busy,
        else => if (id > 0) id else error.Refused,
    };
}

test "json" {
    const j = Json.of("{ \"x\": {\"text\": 1}, \"text\" : \"a\\\"b\", \"n\": null, \"arr\": [\"p\", 2] }");
    try std.testing.expectEqualStrings("p", j.get("arr").at(0).string().?);
    try std.testing.expect(j.get("n").isNull());
    try std.testing.expectEqual(@as(usize, 2), j.get("arr").count());
}
