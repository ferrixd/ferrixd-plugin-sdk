//! Rust SDK for [ferrixd](https://github.com/ferrixd/ferrixd) WASM plugins (ABI 6).
//!
//! ```no_run
//! use ferrixd_plugin::{self as fx, Json, Verdict};
//!
//! fx::hook!(ferrix_on_message_v2, |ev: &Json| {
//!     if ev.str("text").contains("spam") {
//!         fx::set_reason("no spam, please");
//!         return Verdict::Block;
//!     }
//!     Verdict::Allow
//! });
//! ```
//!
//! Build with `cargo build --release --target wasm32-unknown-unknown` and a
//! `crate-type = ["cdylib"]` library. The crate exports `alloc` for you.
//!
//! Every host function is wrapped here with Rust types; outside wasm32 the
//! host functions are no-op stand-ins so plugin logic can be unit-tested with
//! plain `cargo test` (or run the `.wasm` under `ferrix-mockhost`).

pub mod json;

use std::cell::RefCell;

pub use json::Json;

/// ABI level this SDK targets.
pub const ABI: u32 = 6;

/// Largest payload `alloc` accepts (bytes). The host never frees what `alloc`
/// returns, so the SDK keeps **one** buffer, grown to the largest payload seen
/// and reused for every call. Bigger payloads get an unwritable pointer and
/// the event fails open.
pub const MAX_PAYLOAD: usize = 2 * 1024 * 1024;

/// Return value of a veto hook.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    /// Let the event through (also what a trap or a missing export does).
    Allow,
    /// Block it (`FAIL … *_BLOCKED`); give a reason with [`set_reason`].
    Block,
}

impl From<Verdict> for i32 {
    fn from(v: Verdict) -> i32 {
        match v {
            Verdict::Allow => 0,
            Verdict::Block => 1,
        }
    }
}

impl From<()> for Verdict {
    fn from((): ()) -> Verdict {
        Verdict::Allow
    }
}

impl From<bool> for Verdict {
    /// `true` blocks.
    fn from(block: bool) -> Verdict {
        if block {
            Verdict::Block
        } else {
            Verdict::Allow
        }
    }
}

/// Log severity for [`log_at`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum Level {
    Debug = 0,
    Info = 1,
    Warn = 2,
    Error = 3,
}

// ------------------------------------------------------------------ raw ABI

/// The raw `ferrix` imports, exactly as ferrixd declares them.
#[cfg(target_arch = "wasm32")]
pub mod raw {
    #[link(wasm_import_module = "ferrix")]
    unsafe extern "C" {
        pub fn log(ptr: *const u8, len: i32);
        pub fn log_at(level: i32, ptr: *const u8, len: i32);
        pub fn set_text(ptr: *const u8, len: i32);
        pub fn set_reason(ptr: *const u8, len: i32);
        pub fn kv_set(kptr: *const u8, klen: i32, vptr: *const u8, vlen: i32) -> i32;
        pub fn kv_get(kptr: *const u8, klen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn now_ms() -> i64;
        pub fn channel_members(cptr: *const u8, clen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn user_info(nptr: *const u8, nlen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn user_channels(nptr: *const u8, nlen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn channel_info(cptr: *const u8, clen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn server_info(out: *mut u8, cap: i32) -> i32;
        pub fn config_get(kptr: *const u8, klen: i32, out: *mut u8, cap: i32) -> i32;
        pub fn random_bytes(out: *mut u8, len: i32) -> i32;
        pub fn send_notice(tptr: *const u8, tlen: i32, ptr: *const u8, len: i32) -> i32;
        pub fn send_message(tptr: *const u8, tlen: i32, ptr: *const u8, len: i32) -> i32;
        pub fn kick(
            cptr: *const u8,
            clen: i32,
            nptr: *const u8,
            nlen: i32,
            rptr: *const u8,
            rlen: i32,
        ) -> i32;
        pub fn set_mode(cptr: *const u8, clen: i32, mptr: *const u8, mlen: i32) -> i32;
        pub fn set_topic(cptr: *const u8, clen: i32, tptr: *const u8, tlen: i32) -> i32;
        pub fn kline(mptr: *const u8, mlen: i32, rptr: *const u8, rlen: i32) -> i32;
        pub fn gline(mptr: *const u8, mlen: i32, rptr: *const u8, rlen: i32) -> i32;
        pub fn connect(nptr: *const u8, nlen: i32) -> i32;
        pub fn squit(sptr: *const u8, slen: i32, rptr: *const u8, rlen: i32) -> i32;
        pub fn http_request(ptr: *const u8, len: i32) -> i32;
        pub fn bot_join(cptr: *const u8, clen: i32) -> i32;
        pub fn bot_part(cptr: *const u8, clen: i32, rptr: *const u8, rlen: i32) -> i32;
        pub fn bot_say(ptr: *const u8, len: i32) -> i32;
        pub fn bot_commands(ptr: *const u8, len: i32) -> i32;
        pub fn bot_workflow(ptr: *const u8, len: i32) -> i32;
    }
}

/// Stand-ins for native builds (unit tests): queries find nothing, actions
/// are accepted and dropped, the clock is at 0.
#[cfg(not(target_arch = "wasm32"))]
#[allow(clippy::missing_safety_doc, unused_variables)]
pub mod raw {
    pub unsafe fn log(ptr: *const u8, len: i32) {}
    pub unsafe fn log_at(level: i32, ptr: *const u8, len: i32) {}
    pub unsafe fn set_text(ptr: *const u8, len: i32) {}
    pub unsafe fn set_reason(ptr: *const u8, len: i32) {}
    pub unsafe fn kv_set(kptr: *const u8, klen: i32, vptr: *const u8, vlen: i32) -> i32 {
        0
    }
    pub unsafe fn kv_get(kptr: *const u8, klen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn now_ms() -> i64 {
        0
    }
    pub unsafe fn channel_members(cptr: *const u8, clen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn user_info(nptr: *const u8, nlen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn user_channels(nptr: *const u8, nlen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn channel_info(cptr: *const u8, clen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn server_info(out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn config_get(kptr: *const u8, klen: i32, out: *mut u8, cap: i32) -> i32 {
        -1
    }
    pub unsafe fn random_bytes(out: *mut u8, len: i32) -> i32 {
        -1
    }
    pub unsafe fn send_notice(tptr: *const u8, tlen: i32, ptr: *const u8, len: i32) -> i32 {
        0
    }
    pub unsafe fn send_message(tptr: *const u8, tlen: i32, ptr: *const u8, len: i32) -> i32 {
        0
    }
    pub unsafe fn kick(
        cptr: *const u8,
        clen: i32,
        nptr: *const u8,
        nlen: i32,
        rptr: *const u8,
        rlen: i32,
    ) -> i32 {
        0
    }
    pub unsafe fn set_mode(cptr: *const u8, clen: i32, mptr: *const u8, mlen: i32) -> i32 {
        0
    }
    pub unsafe fn set_topic(cptr: *const u8, clen: i32, tptr: *const u8, tlen: i32) -> i32 {
        0
    }
    pub unsafe fn kline(mptr: *const u8, mlen: i32, rptr: *const u8, rlen: i32) -> i32 {
        0
    }
    pub unsafe fn gline(mptr: *const u8, mlen: i32, rptr: *const u8, rlen: i32) -> i32 {
        0
    }
    pub unsafe fn connect(nptr: *const u8, nlen: i32) -> i32 {
        0
    }
    pub unsafe fn squit(sptr: *const u8, slen: i32, rptr: *const u8, rlen: i32) -> i32 {
        0
    }
    pub unsafe fn http_request(ptr: *const u8, len: i32) -> i32 {
        -1
    }
    pub unsafe fn bot_join(cptr: *const u8, clen: i32) -> i32 {
        0
    }
    pub unsafe fn bot_part(cptr: *const u8, clen: i32, rptr: *const u8, rlen: i32) -> i32 {
        0
    }
    pub unsafe fn bot_say(ptr: *const u8, len: i32) -> i32 {
        0
    }
    pub unsafe fn bot_commands(ptr: *const u8, len: i32) -> i32 {
        0
    }
    pub unsafe fn bot_workflow(ptr: *const u8, len: i32) -> i32 {
        0
    }
}

// ------------------------------------------------------------------ payload

thread_local! {
    static PAYLOAD: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

/// The `alloc` export. Hands out the one reusable payload buffer.
#[doc(hidden)]
#[unsafe(no_mangle)]
pub extern "C" fn alloc(len: i32) -> i32 {
    let Ok(len) = usize::try_from(len) else {
        return i32::MAX;
    };
    if len > MAX_PAYLOAD {
        // An address beyond any memory: the host's write fails and the event
        // is allowed (fail-open) — the instance stays healthy.
        return i32::MAX;
    }
    PAYLOAD.with_borrow_mut(|buf| {
        if buf.len() < len.max(1) {
            buf.resize(len.max(1).next_power_of_two().clamp(4096, MAX_PAYLOAD), 0);
        }
        buf.as_mut_ptr() as i32
    })
}

/// The raw payload bytes of the current hook call.
///
/// # Safety
///
/// `ptr`/`len` must be the arguments the host passed to the hook.
#[must_use]
pub unsafe fn payload_bytes<'a>(ptr: i32, len: i32) -> &'a [u8] {
    if len <= 0 {
        return &[];
    }
    // SAFETY: the host wrote exactly `len` bytes at `ptr`, into the buffer
    // `alloc` returned; it stays untouched until the next hook call.
    unsafe { core::slice::from_raw_parts(ptr as usize as *const u8, len as usize) }
}

/// The payload of the current hook call as text (lossy UTF-8).
///
/// # Safety
///
/// As [`payload_bytes`].
#[must_use]
pub unsafe fn payload_text(ptr: i32, len: i32) -> String {
    // SAFETY: forwarded.
    lossy(unsafe { payload_bytes(ptr, len) })
}

/// The payload of the current hook call parsed as JSON (`Json::Null` if malformed).
///
/// # Safety
///
/// As [`payload_bytes`].
#[must_use]
pub unsafe fn payload_json(ptr: i32, len: i32) -> Json {
    // SAFETY: forwarded.
    let bytes = unsafe { payload_bytes(ptr, len) };
    std::str::from_utf8(bytes)
        .ok()
        .and_then(Json::parse)
        .unwrap_or(Json::Null)
}

/// Define a hook export.
///
/// The closure receives the parsed payload (`&Json`; for the v1
/// `ferrix_on_message` hook use [`hook_raw!`]) and returns a [`Verdict`],
/// `bool` (true = block) or `()` (allow).
///
/// ```no_run
/// ferrixd_plugin::hook!(ferrix_on_join, |ev| {
///     ferrixd_plugin::log(&format!("{} joined {}", ev.str("nick"), ev.str("channel")));
/// });
/// ```
#[macro_export]
macro_rules! hook {
    ($name:ident, |$ev:ident $(: &$ty:ty)?| $body:expr) => {
        #[unsafe(no_mangle)]
        pub extern "C" fn $name(ptr: i32, len: i32) -> i32 {
            // SAFETY: called by the host with the payload it just wrote.
            let event = unsafe { $crate::payload_json(ptr, len) };
            let handler = |$ev: &$crate::Json| $body;
            let verdict: $crate::Verdict = ::core::convert::Into::into(handler(&event));
            ::core::convert::Into::into(verdict)
        }
    };
}

/// Define a hook export that receives the raw payload text (for the v1
/// `ferrix_on_message`, whose payload is the bare message text).
#[macro_export]
macro_rules! hook_raw {
    ($name:ident, |$text:ident $(: &str)?| $body:expr) => {
        #[unsafe(no_mangle)]
        pub extern "C" fn $name(ptr: i32, len: i32) -> i32 {
            // SAFETY: called by the host with the payload it just wrote.
            let text = unsafe { $crate::payload_text(ptr, len) };
            let handler = |$text: &str| $body;
            let verdict: $crate::Verdict = ::core::convert::Into::into(handler(&text));
            ::core::convert::Into::into(verdict)
        }
    };
}

// ------------------------------------------------------------------ helpers

fn len(s: &[u8]) -> i32 {
    i32::try_from(s.len()).unwrap_or(i32::MAX)
}

/// Run a "returns the needed length, writes when it fits" query.
fn query(call: impl Fn(*mut u8, i32) -> i32) -> Option<Vec<u8>> {
    let mut buf = vec![0u8; 1024];
    for _ in 0..3 {
        let n = call(buf.as_mut_ptr(), len(&buf));
        if n < 0 {
            return None;
        }
        let n = n as usize;
        if n <= buf.len() {
            buf.truncate(n);
            return Some(buf);
        }
        buf.resize(n, 0);
    }
    None
}

/// `from_utf8_lossy` looks at every character by itself; `from_utf8` does not,
/// and the host only sends valid text.
fn lossy(bytes: &[u8]) -> String {
    match std::str::from_utf8(bytes) {
        Ok(text) => text.to_owned(),
        Err(_) => String::from_utf8_lossy(bytes).into_owned(),
    }
}

fn query_string(call: impl Fn(*mut u8, i32) -> i32) -> Option<String> {
    query(call).map(|b| lossy(&b))
}

fn query_json(call: impl Fn(*mut u8, i32) -> i32) -> Option<Json> {
    query_string(call).and_then(|s| Json::parse(&s))
}

macro_rules! s {
    ($x:expr) => {
        ($x.as_ptr(), len($x.as_bytes()))
    };
}

// ---------------------------------------------------------------- logging

/// Log at `info`.
pub fn log(text: &str) {
    let (p, l) = s!(text);
    // SAFETY: valid buffer for the duration of the call.
    unsafe { raw::log(p, l) }
}

/// Log at a chosen severity.
pub fn log_at(level: Level, text: &str) {
    let (p, l) = s!(text);
    // SAFETY: as above.
    unsafe { raw::log_at(level as i32, p, l) }
}

// ------------------------------------------------------------ event output

/// Replace the current message's text (message hooks only; then allow).
pub fn set_text(text: &str) {
    let (p, l) = s!(text);
    // SAFETY: as above.
    unsafe { raw::set_text(p, l) }
}

/// Reason for the `FAIL` reply when this hook blocks.
pub fn set_reason(text: &str) {
    let (p, l) = s!(text);
    // SAFETY: as above.
    unsafe { raw::set_reason(p, l) }
}

// --------------------------------------------------------------- storage

/// Read a value from the plugin's key-value store.
#[must_use]
pub fn kv_get(key: &str) -> Option<Vec<u8>> {
    let (kp, kl) = s!(key);
    // SAFETY: key and output buffer live for the duration of the call.
    query(|out, cap| unsafe { raw::kv_get(kp, kl, out, cap) })
}

/// Read a value as (lossy) UTF-8.
#[must_use]
pub fn kv_get_string(key: &str) -> Option<String> {
    kv_get(key).map(|b| lossy(&b))
}

/// Store a value (empty deletes). `false` when a bound was exceeded
/// (256 keys, 128-byte keys, 8 KiB values, 64 KiB in total).
pub fn kv_set(key: &str, value: impl AsRef<[u8]>) -> bool {
    let value = value.as_ref();
    let (kp, kl) = s!(key);
    // SAFETY: as above.
    unsafe { raw::kv_set(kp, kl, value.as_ptr(), len(value)) == 0 }
}

/// Delete a key.
pub fn kv_delete(key: &str) -> bool {
    kv_set(key, b"")
}

// --------------------------------------------------------------- queries

/// Wall-clock milliseconds since the Unix epoch.
#[must_use]
pub fn now_ms() -> i64 {
    // SAFETY: no arguments.
    unsafe { raw::now_ms() }
}

/// An operator setting from `[plugins.config.<plugin>]`.
#[must_use]
pub fn config(key: &str) -> Option<String> {
    let (kp, kl) = s!(key);
    // SAFETY: as above.
    query_string(|out, cap| unsafe { raw::config_get(kp, kl, out, cap) })
}

/// An operator setting, or `default` when unset.
#[must_use]
pub fn config_or(key: &str, default: &str) -> String {
    config(key).unwrap_or_else(|| default.to_owned())
}

/// Member nicks of a channel (local and remote, first 512).
#[must_use]
pub fn channel_members(channel: &str) -> Option<Vec<String>> {
    let (cp, cl) = s!(channel);
    // SAFETY: as above.
    query_json(|out, cap| unsafe { raw::channel_members(cp, cl, out, cap) }).map(|j| j.strings())
}

/// `{"nick","user","host","account","away","oper","bot"}` of a local user.
#[must_use]
pub fn user_info(nick: &str) -> Option<Json> {
    let (np, nl) = s!(nick);
    // SAFETY: as above.
    query_json(|out, cap| unsafe { raw::user_info(np, nl, out, cap) })
}

/// Channels a local user is in (first 512).
#[must_use]
pub fn user_channels(nick: &str) -> Option<Vec<String>> {
    let (np, nl) = s!(nick);
    // SAFETY: as above.
    query_json(|out, cap| unsafe { raw::user_channels(np, nl, out, cap) }).map(|j| j.strings())
}

/// `{"name","topic","topic_set_by","topic_set_at","modes","members",…}`.
#[must_use]
pub fn channel_info(channel: &str) -> Option<Json> {
    let (cp, cl) = s!(channel);
    // SAFETY: as above.
    query_json(|out, cap| unsafe { raw::channel_info(cp, cl, out, cap) })
}

/// `{"name","sid","network","version","users",…}`.
#[must_use]
pub fn server_info() -> Option<Json> {
    // SAFETY: output buffer lives for the duration of the call.
    query_json(|out, cap| unsafe { raw::server_info(out, cap) })
}

/// Fill `buf` (at most 256 bytes) from the OS CSPRNG. `false` on failure.
pub fn random_bytes(buf: &mut [u8]) -> bool {
    let n = buf.len().min(256);
    // SAFETY: buffer valid for `n` bytes.
    unsafe { raw::random_bytes(buf.as_mut_ptr(), n as i32) == n as i32 }
}

/// A random `u64` from the host CSPRNG (0 on failure).
#[must_use]
pub fn random_u64() -> u64 {
    let mut b = [0u8; 8];
    random_bytes(&mut b);
    u64::from_le_bytes(b)
}

// --------------------------------------------------------------- actions
// Each returns `true` when the action was queued, `false` when refused (no
// grant, invalid target, or the per-call/per-minute budget is spent).

/// Server NOTICE to a nick or channel (`send_notice`).
pub fn send_notice(target: &str, text: &str) -> bool {
    let ((tp, tl), (p, l)) = (s!(target), s!(text));
    // SAFETY: as above.
    unsafe { raw::send_notice(tp, tl, p, l) == 0 }
}

/// Server PRIVMSG to a nick or channel (`send_message`).
pub fn send_message(target: &str, text: &str) -> bool {
    let ((tp, tl), (p, l)) = (s!(target), s!(text));
    // SAFETY: as above.
    unsafe { raw::send_message(tp, tl, p, l) == 0 }
}

/// Kick a nick from a channel (`kick`); empty reason = `Kicked by <plugin>`.
pub fn kick(channel: &str, nick: &str, reason: &str) -> bool {
    let ((cp, cl), (np, nl), (rp, rl)) = (s!(channel), s!(nick), s!(reason));
    // SAFETY: as above.
    unsafe { raw::kick(cp, cl, np, nl, rp, rl) == 0 }
}

/// Channel mode change such as `"+b nick!*@*"` (`mode`).
pub fn set_mode(channel: &str, modes: &str) -> bool {
    let ((cp, cl), (mp, ml)) = (s!(channel), s!(modes));
    // SAFETY: as above.
    unsafe { raw::set_mode(cp, cl, mp, ml) == 0 }
}

/// Set (or with `""` clear) a channel topic (`topic`).
pub fn set_topic(channel: &str, topic: &str) -> bool {
    let ((cp, cl), (tp, tl)) = (s!(channel), s!(topic));
    // SAFETY: as above.
    unsafe { raw::set_topic(cp, cl, tp, tl) == 0 }
}

/// Local K-Line on a `nick!user@host` glob (`kline`).
pub fn kline(mask: &str, reason: &str) -> bool {
    let ((mp, ml), (rp, rl)) = (s!(mask), s!(reason));
    // SAFETY: as above.
    unsafe { raw::kline(mp, ml, rp, rl) == 0 }
}

/// Network-wide G-Line (`gline`, audited, 10/min).
pub fn gline(mask: &str, reason: &str) -> bool {
    let ((mp, ml), (rp, rl)) = (s!(mask), s!(reason));
    // SAFETY: as above.
    unsafe { raw::gline(mp, ml, rp, rl) == 0 }
}

/// Bring up a configured `[[links]]` peer (`connect`, audited).
pub fn connect(server: &str) -> bool {
    let (p, l) = s!(server);
    // SAFETY: as above.
    unsafe { raw::connect(p, l) == 0 }
}

/// Drop a directly linked server (`squit`, audited).
pub fn squit(server: &str, reason: &str) -> bool {
    let ((sp, sl), (rp, rl)) = (s!(server), s!(reason));
    // SAFETY: as above.
    unsafe { raw::squit(sp, sl, rp, rl) == 0 }
}

/// Why [`http_request`] was refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HttpError {
    /// `-1`: the `http` capability is not granted.
    NotGranted,
    /// `-2`: malformed request or host not allow-listed.
    Refused,
    /// `-3`: too many requests in flight, or the budget is spent.
    Busy,
}

/// An outbound HTTP request (`http`); the answer arrives later in
/// `ferrix_on_http_response` with the returned id.
#[derive(Debug, Clone, Default)]
pub struct HttpRequest<'a> {
    /// `GET` (default), `POST`, `PUT`, `PATCH` or `DELETE`.
    pub method: &'a str,
    pub url: &'a str,
    pub headers: &'a [(&'a str, &'a str)],
    pub body: &'a str,
}

impl HttpRequest<'_> {
    /// Without a [`Json`] in between: a body can be long.
    fn to_json(&self) -> String {
        let method = if self.method.is_empty() {
            "GET"
        } else {
            self.method
        };
        let mut out = String::with_capacity(self.url.len() + self.body.len() + 256);
        out.push_str(r#"{"method":"#);
        json::push_string(&mut out, method);
        out.push_str(r#","url":"#);
        json::push_string(&mut out, self.url);
        out.push_str(r#","headers":{"#);
        for (i, (name, value)) in self.headers.iter().enumerate() {
            if i > 0 {
                out.push(',');
            }
            json::push_string(&mut out, name);
            out.push(':');
            json::push_string(&mut out, value);
        }
        out.push_str(r#"},"body":"#);
        json::push_string(&mut out, self.body);
        out.push('}');
        out
    }
}

/// Queue an HTTP request; returns its id.
///
/// # Errors
///
/// See [`HttpError`].
pub fn http_request(req: &HttpRequest<'_>) -> Result<i32, HttpError> {
    let json = req.to_json();
    // SAFETY: as above.
    match unsafe { raw::http_request(json.as_ptr(), len(json.as_bytes())) } {
        id if id > 0 => Ok(id),
        -1 => Err(HttpError::NotGranted),
        -3 => Err(HttpError::Busy),
        _ => Err(HttpError::Refused),
    }
}

/// Make the plugin's bot join a channel (`bot`).
pub fn bot_join(channel: &str) -> bool {
    let (p, l) = s!(channel);
    // SAFETY: as above.
    unsafe { raw::bot_join(p, l) == 0 }
}

/// Make the plugin's bot leave a channel (`bot`).
pub fn bot_part(channel: &str, reason: &str) -> bool {
    let ((cp, cl), (rp, rl)) = (s!(channel), s!(reason));
    // SAFETY: as above.
    unsafe { raw::bot_part(cp, cl, rp, rl) == 0 }
}

/// What the bot says (`bot_say`). [`BotReply`] can say more: the answer to a
/// command, or the end of a workflow.
#[derive(Debug, Clone, Default)]
pub struct BotSay<'a> {
    pub target: &'a str,
    /// May contain line breaks (split host-side, ≤ 8 lines, ≤ 4000 bytes).
    pub text: &'a str,
    /// A `msgid` to reply to (thread reply).
    pub reply_to: Option<&'a str>,
    /// Send a NOTICE instead of a PRIVMSG.
    pub notice: bool,
}

/// Let the bot speak (`bot`).
pub fn bot_say(msg: &BotSay<'_>) -> bool {
    bot_reply(&BotReply {
        target: msg.target,
        text: msg.text,
        reply_to: msg.reply_to,
        notice: msg.notice,
        ..BotReply::default()
    })
}

/// Like [`BotSay`], with the fields of ABI 6. Servers before ferrixd 1.17
/// ignore those. Build it with [`BotReply::new`] and the methods:
///
/// ```no_run
/// use ferrixd_plugin::{self as fx, BotReply};
///
/// fx::bot_reply(&BotReply::new("#help", "Done.").workflow("w1"));
/// ```
#[derive(Debug, Clone, Default)]
#[non_exhaustive]
pub struct BotReply<'a> {
    pub target: &'a str,
    /// May contain line breaks (split host-side, ≤ 8 lines, ≤ 4000 bytes).
    pub text: &'a str,
    /// A `msgid` to reply to (thread reply).
    pub reply_to: Option<&'a str>,
    /// Send a NOTICE instead of a PRIVMSG.
    pub notice: bool,
    /// The channel a private answer is about.
    pub channel_context: Option<&'a str>,
    /// The workflow this answer ends.
    pub workflow: Option<&'a str>,
    /// The workflow did not work out.
    pub failed: bool,
}

impl<'a> BotReply<'a> {
    #[must_use]
    pub fn new(target: &'a str, text: &'a str) -> Self {
        BotReply {
            target,
            text,
            ..BotReply::default()
        }
    }

    /// Answer the message with this `msgid`, if there is one.
    #[must_use]
    pub fn reply_to(mut self, msgid: impl Into<Option<&'a str>>) -> Self {
        self.reply_to = msgid.into();
        self
    }

    /// Send a NOTICE instead of a PRIVMSG.
    #[must_use]
    pub fn notice(mut self) -> Self {
        self.notice = true;
        self
    }

    /// Name the channel a private answer is about, if there is one.
    #[must_use]
    pub fn channel_context(mut self, channel: impl Into<Option<&'a str>>) -> Self {
        self.channel_context = channel.into();
        self
    }

    /// End this workflow with the answer.
    #[must_use]
    pub fn workflow(mut self, id: &'a str) -> Self {
        self.workflow = Some(id);
        self
    }

    /// End this workflow with the answer, as one that did not work out.
    #[must_use]
    pub fn failed_workflow(mut self, id: &'a str) -> Self {
        self.workflow = Some(id);
        self.failed = true;
        self
    }

    fn to_json(&self) -> String {
        let mut out = String::with_capacity(self.text.len() + 128);
        out.push_str(r#"{"target":"#);
        json::push_string(&mut out, self.target);
        out.push_str(r#","text":"#);
        json::push_string(&mut out, self.text);
        out.push_str(r#","reply_to":"#);
        match self.reply_to {
            Some(id) => json::push_string(&mut out, id),
            None => out.push_str("null"),
        }
        out.push_str(r#","notice":"#);
        out.push_str(if self.notice { "true" } else { "false" });
        if let Some(channel) = self.channel_context {
            out.push_str(r#","channel_context":"#);
            json::push_string(&mut out, channel);
        }
        if let Some(id) = self.workflow {
            out.push_str(r#","workflow":"#);
            json::push_string(&mut out, id);
            out.push_str(r#","failed":"#);
            out.push_str(if self.failed { "true" } else { "false" });
        }
        out.push('}');
        out
    }
}

/// Let the bot answer (`bot`).
pub fn bot_reply(msg: &BotReply<'_>) -> bool {
    let json = msg.to_json();
    // SAFETY: as above.
    unsafe { raw::bot_say(json.as_ptr(), len(json.as_bytes())) == 0 }
}

/// Say which commands the bot has (`bot`, ABI 6): the JSON text
/// `{"commands":[…]}`, at most 24 KiB. Replaces the list before; best called
/// in `ferrix_on_load`. Calls arrive in `ferrix_on_bot_command`. `false` if
/// the list is not valid (the server logs why). A plugin that calls this does
/// not load on servers before ferrixd 1.17.
pub fn bot_commands(json: &str) -> bool {
    let (p, l) = s!(json);
    // SAFETY: as above.
    unsafe { raw::bot_commands(p, l) == 0 }
}

/// Report what the bot is doing (`bot`, ABI 6): the JSON text of a workflow
/// or a step, at most 32 KiB. Everybody in the channel sees it. Decisions
/// arrive in `ferrix_on_bot_action`. End a workflow with
/// [`BotReply::workflow`], or with a last report. A plugin that calls this
/// does not load on servers before ferrixd 1.17.
pub fn bot_workflow(json: &str) -> bool {
    let (p, l) = s!(json);
    // SAFETY: as above.
    unsafe { raw::bot_workflow(p, l) == 0 }
}

/// Shorthand for a plain bot message.
pub fn bot_send(target: &str, text: &str) -> bool {
    bot_say(&BotSay {
        target,
        text,
        ..BotSay::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn alloc_reuses_one_buffer() {
        let a = alloc(10);
        let b = alloc(100);
        assert_eq!(a, b);
        assert_eq!(alloc(-1), i32::MAX);
        assert_eq!(alloc(i32::try_from(MAX_PAYLOAD + 1).unwrap()), i32::MAX);
    }

    #[test]
    fn replies() {
        assert_eq!(
            BotReply::new("bob", "hi").reply_to("m1").to_json(),
            r#"{"target":"bob","text":"hi","reply_to":"m1","notice":false}"#
        );
        assert_eq!(
            BotReply::new("bob", "hi")
                .notice()
                .channel_context("#a")
                .failed_workflow("w")
                .to_json(),
            r##"{"target":"bob","text":"hi","reply_to":null,"notice":true,"channel_context":"#a","workflow":"w","failed":true}"##
        );
    }

    #[test]
    fn requests() {
        let request = HttpRequest {
            url: "https://a/\"",
            headers: &[("A", "1"), ("B", "\\")],
            body: "{\"x\":\n1}",
            ..HttpRequest::default()
        };
        assert_eq!(
            request.to_json(),
            r#"{"method":"GET","url":"https://a/\"","headers":{"A":"1","B":"\\"},"body":"{\"x\":\n1}"}"#
        );
        assert_eq!(
            HttpRequest {
                method: "PUT",
                ..HttpRequest::default()
            }
            .to_json(),
            r#"{"method":"PUT","url":"","headers":{},"body":""}"#
        );
    }

    #[test]
    fn broken_text_is_repaired() {
        assert_eq!(lossy("é".as_bytes()), "é");
        assert_eq!(lossy(b"a\xffb"), "a\u{fffd}b");
    }

    #[test]
    fn verdicts() {
        assert_eq!(i32::from(Verdict::from(true)), 1);
        assert_eq!(i32::from(Verdict::from(())), 0);
    }
}
