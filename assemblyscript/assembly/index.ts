// AssemblyScript SDK for ferrixd WASM plugins (ABI 6).
//
// In your entry file:
//
//   import * as fx from "ferrixd-plugin/assembly";
//   export { alloc } from "ferrixd-plugin/assembly";
//
//   export function ferrix_on_join(ptr: i32, len: i32): i32 {
//     const ev = fx.payload(ptr, len);
//     fx.log("join: " + ev.get("nick").str());
//     return fx.ALLOW;
//   }
//
// Compile with `asc assembly/index.ts --outFile plugin.wasm -O3 --use abort=`
// (`--use abort=` turns failed assertions into traps instead of importing
// `env.abort`, which ferrixd does not provide).

import * as raw from "./raw";
export { raw };

export const ABI: i32 = 6;
export const ALLOW: i32 = 0;
export const BLOCK: i32 = 1;

export const DEBUG: i32 = 0;
export const INFO: i32 = 1;
export const WARN: i32 = 2;
export const ERROR: i32 = 3;

/** Largest payload `alloc` accepts; bigger ones fail open. */
export const MAX_PAYLOAD: i32 = 2 << 20;

// One unmanaged buffer (invisible to the GC), grown to the largest payload
// seen: the host never frees what `alloc` returns.
let payloadPtr: usize = 0;
let payloadCap: i32 = 0;

export function alloc(len: i32): i32 {
  if (len < 0 || len > MAX_PAYLOAD) return 0x7fffffff;
  if (len > payloadCap || payloadPtr == 0) {
    let cap = 4096;
    while (cap < len) cap <<= 1;
    if (payloadPtr != 0) heap.free(payloadPtr);
    payloadPtr = heap.alloc(<usize>cap);
    payloadCap = cap;
  }
  return <i32>payloadPtr;
}

/** The payload as text (UTF-8 decoded). */
export function payloadText(ptr: i32, len: i32): string {
  if (len <= 0) return "";
  return String.UTF8.decodeUnsafe(<usize>ptr, <usize>len);
}

/** The payload as a JSON view. */
export function payload(ptr: i32, len: i32): Json {
  return Json.of(payloadText(ptr, len));
}

// ------------------------------------------------------------------- JSON

@inline function isWs(c: i32): bool {
  return c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d;
}

function skipWs(s: string, i: i32): i32 {
  const n = s.length;
  while (i < n && isWs(s.charCodeAt(i))) i++;
  return i;
}

// Hot loop: read UTF-16 units directly (no bounds checks; `i < n` holds).
function skipString(s: string, i: i32): i32 {
  const base = changetype<usize>(s);
  const n = s.length;
  for (i++; i < n; i++) {
    const c = load<u16>(base + (<usize>i << 1));
    if (c == 0x22) return i + 1;
    if (c == 0x5c) i++;
  }
  return -1;
}

function skipValue(s: string, i: i32): i32 {
  const n = s.length;
  i = skipWs(s, i);
  if (i >= n) return -1;
  let depth = 0;
  while (true) {
    if (i >= n) return -1;
    const c = s.charCodeAt(i);
    if (c == 0x22) {
      i = skipString(s, i);
      if (i < 0) return -1;
    } else if (c == 0x7b || c == 0x5b) {
      depth++;
      i++;
    } else if (c == 0x7d || c == 0x5d) {
      if (depth == 0) return -1;
      depth--;
      i++;
    } else if (depth > 0 && (c == 0x2c || c == 0x3a || isWs(c))) {
      i++;
    } else {
      const from = i;
      while (i < n) {
        const d = s.charCodeAt(i);
        if (d == 0x2c || d == 0x7d || d == 0x5d || isWs(d)) break;
        i++;
      }
      if (i == from) return -1;
    }
    if (depth == 0) return i;
  }
  return -1;
}

/** A view of a JSON value; an absent value has `raw == ""`. */
export class Json {
  constructor(public raw: string) {}

  static of(text: string): Json {
    return new Json(text);
  }

  get present(): bool { return this.raw.length > 0; }
  get isNull(): bool { return this.raw == "null"; }
  get isString(): bool { return this.raw.length >= 2 && this.raw.charCodeAt(0) == 0x22; }

  /** Field `key` of an object. */
  get(key: string): Json {
    const s = this.raw;
    const n = s.length;
    let i = skipWs(s, 0);
    if (i >= n || s.charCodeAt(i) != 0x7b) return new Json("");
    i = skipWs(s, i + 1);
    while (i < n && s.charCodeAt(i) == 0x22) {
      const kend = skipString(s, i);
      if (kend < 0) break;
      const kmatch = kend - i - 2 == key.length && s.substring(i + 1, kend - 1) == key;
      i = skipWs(s, kend);
      if (i >= n || s.charCodeAt(i) != 0x3a) break;
      const vstart = skipWs(s, i + 1);
      const vend = skipValue(s, vstart);
      if (vend < 0) break;
      if (kmatch) return new Json(s.substring(vstart, vend));
      i = skipWs(s, vend);
      if (i >= n || s.charCodeAt(i) != 0x2c) break;
      i = skipWs(s, i + 1);
    }
    return new Json("");
  }

  /** Element `index` of an array. */
  at(index: i32): Json {
    const s = this.raw;
    const n = s.length;
    let i = skipWs(s, 0);
    if (i >= n || s.charCodeAt(i) != 0x5b) return new Json("");
    i = skipWs(s, i + 1);
    if (i < n && s.charCodeAt(i) == 0x5d) return new Json("");
    for (let k = 0; i < n; k++) {
      const end = skipValue(s, i);
      if (end < 0) break;
      if (k == index) return new Json(s.substring(i, end));
      i = skipWs(s, end);
      if (i >= n || s.charCodeAt(i) != 0x2c) break;
      i = skipWs(s, i + 1);
    }
    return new Json("");
  }

  /** Number of array elements. */
  get length(): i32 {
    let k = 0;
    while (this.at(k).present) k++;
    return k;
  }

  /** Integer value, or `fallback`. */
  int(fallback: i64 = 0): i64 {
    const s = this.raw;
    let i = 0;
    let neg = false;
    if (s.length > 0 && s.charCodeAt(0) == 0x2d) { neg = true; i = 1; }
    if (i >= s.length) return fallback;
    let c = s.charCodeAt(i);
    if (c < 0x30 || c > 0x39) return fallback;
    let v: i64 = 0;
    while (i < s.length) {
      c = s.charCodeAt(i);
      if (c < 0x30 || c > 0x39) break;
      v = v * 10 + <i64>(c - 0x30);
      i++;
    }
    return neg ? -v : v;
  }

  bool(fallback: bool = false): bool {
    if (this.raw == "true") return true;
    if (this.raw == "false") return false;
    return fallback;
  }

  /** Decoded string value, or `fallback` when not a string. */
  str(fallback: string = ""): string {
    if (!this.isString) return fallback;
    const body = this.raw.substring(1, this.raw.length - 1);
    if (!hasBackslash(body)) return body;
    return decode(body);
  }
}

function hasBackslash(s: string): bool {
  const base = changetype<usize>(s);
  const end = base + (<usize>s.length << 1);
  for (let p = base; p < end; p += 2) if (load<u16>(p) == 0x5c) return true;
  return false;
}

function hex4(s: string, i: i32): i32 {
  if (i + 4 > s.length) return -1;
  let v = 0;
  for (let k = 0; k < 4; k++) {
    const c = s.charCodeAt(i + k);
    v <<= 4;
    if (c >= 0x30 && c <= 0x39) v |= c - 0x30;
    else if (c >= 0x61 && c <= 0x66) v |= c - 0x61 + 10;
    else if (c >= 0x41 && c <= 0x46) v |= c - 0x41 + 10;
    else return -1;
  }
  return v;
}

function decode(body: string): string {
  // JSON \uXXXX escapes are UTF-16 code units, exactly AssemblyScript's
  // string representation, so surrogate pairs need no special handling.
  const parts = new Array<string>();
  let start = 0;
  const n = body.length;
  for (let i = 0; i < n; i++) {
    if (body.charCodeAt(i) != 0x5c) continue;
    parts.push(body.substring(start, i));
    i++;
    if (i >= n) { start = n; break; }
    const e = body.charCodeAt(i);
    if (e == 0x6e) parts.push("\n");
    else if (e == 0x72) parts.push("\r");
    else if (e == 0x74) parts.push("\t");
    else if (e == 0x62) parts.push(String.fromCharCode(8));
    else if (e == 0x66) parts.push(String.fromCharCode(12));
    else if (e == 0x75) {
      const cp = hex4(body, i + 1);
      if (cp < 0) {
        parts.push(String.fromCharCode(0xfffd));
      } else {
        parts.push(String.fromCharCode(cp));
        i += 4;
      }
    } else parts.push(String.fromCharCode(e));
    start = i + 1;
  }
  parts.push(body.substring(start));
  return parts.join("");
}

/** `s` as a quoted JSON string. */
export function quote(s: string): string {
  const hex = "0123456789abcdef";
  const parts = new Array<string>();
  parts.push('"');
  let start = 0;
  const n = s.length;
  for (let i = 0; i < n; i++) {
    const c = s.charCodeAt(i);
    if (c >= 0x20 && c != 0x22 && c != 0x5c) continue;
    parts.push(s.substring(start, i));
    if (c == 0x22) parts.push("\\\"");
    else if (c == 0x5c) parts.push("\\\\");
    else if (c == 0x0a) parts.push("\\n");
    else if (c == 0x0d) parts.push("\\r");
    else if (c == 0x09) parts.push("\\t");
    else parts.push("\\u00" + hex.charAt(c >> 4) + hex.charAt(c & 15));
    start = i + 1;
  }
  parts.push(s.substring(start));
  parts.push('"');
  return parts.join("");
}

// --------------------------------------------------------------- host API

class Bytes {
  constructor(public buf: ArrayBuffer) {}
  get ptr(): usize { return changetype<usize>(this.buf); }
  get len(): i32 { return this.buf.byteLength; }
}

@inline function utf8(s: string): Bytes {
  return new Bytes(String.UTF8.encode(s));
}

export function log(text: string): void {
  const b = utf8(text);
  raw.log(b.ptr, b.len);
}

export function logAt(level: i32, text: string): void {
  const b = utf8(text);
  raw.log_at(level, b.ptr, b.len);
}

/** Replace the current message's text (message hooks; then return ALLOW). */
export function setText(text: string): void {
  const b = utf8(text);
  raw.set_text(b.ptr, b.len);
}

/** The FAIL reason when this hook blocks. */
export function setReason(text: string): void {
  const b = utf8(text);
  raw.set_reason(b.ptr, b.len);
}

export function nowMs(): i64 {
  return raw.now_ms();
}

// A query with ferrixd's "returns the needed length, writes when it fits" contract.
// `which`: 0 config, 1 kv, 2 user_info, 3 user_channels, 4 channel_info, 5 channel_members, 6 server_info
function query(which: i32, arg: string): string | null {
  const a = utf8(arg);
  let cap = 1024;
  for (let tries = 0; tries < 3; tries++) {
    const out = new ArrayBuffer(cap);
    const o = changetype<usize>(out);
    let n: i32;
    switch (which) {
      case 0: n = raw.config_get(a.ptr, a.len, o, cap); break;
      case 1: n = raw.kv_get(a.ptr, a.len, o, cap); break;
      case 2: n = raw.user_info(a.ptr, a.len, o, cap); break;
      case 3: n = raw.user_channels(a.ptr, a.len, o, cap); break;
      case 4: n = raw.channel_info(a.ptr, a.len, o, cap); break;
      case 5: n = raw.channel_members(a.ptr, a.len, o, cap); break;
      default: n = raw.server_info(o, cap);
    }
    if (n < 0) return null;
    if (n <= cap) return String.UTF8.decodeUnsafe(o, <usize>n);
    cap = n;
  }
  return null;
}

/** A setting from `[plugins.config.<plugin>]`, or null. */
export function config(key: string): string | null { return query(0, key); }

export function configOr(key: string, fallback: string): string {
  const v = query(0, key);
  return v === null ? fallback : v;
}

export function kvGet(key: string): string | null { return query(1, key); }

/** Store a value (empty deletes); false when a bound was exceeded. */
export function kvSet(key: string, value: string): bool {
  const k = utf8(key);
  const v = utf8(value);
  return raw.kv_set(k.ptr, k.len, v.ptr, v.len) == 0;
}

function jsonOrNull(s: string | null): Json | null {
  return s === null ? null : Json.of(s);
}

export function userInfo(nick: string): Json | null { return jsonOrNull(query(2, nick)); }
export function userChannels(nick: string): Json | null { return jsonOrNull(query(3, nick)); }
export function channelInfo(channel: string): Json | null { return jsonOrNull(query(4, channel)); }
export function channelMembers(channel: string): Json | null { return jsonOrNull(query(5, channel)); }
export function serverInfo(): Json | null { return jsonOrNull(query(6, "")); }

/** Up to 256 bytes from the host CSPRNG (empty on failure). */
export function randomBytes(n: i32): Uint8Array {
  const out = new Uint8Array(n);
  if (raw.random_bytes(out.dataStart, n) != n) return new Uint8Array(0);
  return out;
}

// Actions return true when queued, false when refused.

export function sendNotice(target: string, text: string): bool {
  const t = utf8(target);
  const m = utf8(text);
  return raw.send_notice(t.ptr, t.len, m.ptr, m.len) == 0;
}

export function sendMessage(target: string, text: string): bool {
  const t = utf8(target);
  const m = utf8(text);
  return raw.send_message(t.ptr, t.len, m.ptr, m.len) == 0;
}

export function kick(channel: string, nick: string, reason: string = ""): bool {
  const c = utf8(channel);
  const n = utf8(nick);
  const r = utf8(reason);
  return raw.kick(c.ptr, c.len, n.ptr, n.len, r.ptr, r.len) == 0;
}

export function setMode(channel: string, modes: string): bool {
  const c = utf8(channel);
  const m = utf8(modes);
  return raw.set_mode(c.ptr, c.len, m.ptr, m.len) == 0;
}

export function setTopic(channel: string, topic: string): bool {
  const c = utf8(channel);
  const t = utf8(topic);
  return raw.set_topic(c.ptr, c.len, t.ptr, t.len) == 0;
}

export function kline(mask: string, reason: string): bool {
  const m = utf8(mask);
  const r = utf8(reason);
  return raw.kline(m.ptr, m.len, r.ptr, r.len) == 0;
}

export function gline(mask: string, reason: string): bool {
  const m = utf8(mask);
  const r = utf8(reason);
  return raw.gline(m.ptr, m.len, r.ptr, r.len) == 0;
}

export function connect(server: string): bool {
  const s = utf8(server);
  return raw.connect(s.ptr, s.len) == 0;
}

export function squit(server: string, reason: string): bool {
  const s = utf8(server);
  const r = utf8(reason);
  return raw.squit(s.ptr, s.len, r.ptr, r.len) == 0;
}

export function botJoin(channel: string): bool {
  const c = utf8(channel);
  return raw.bot_join(c.ptr, c.len) == 0;
}

export function botPart(channel: string, reason: string = ""): bool {
  const c = utf8(channel);
  const r = utf8(reason);
  return raw.bot_part(c.ptr, c.len, r.ptr, r.len) == 0;
}

/** Let the plugin's bot speak. `replyTo` is a msgid ("" for none).
 *  `channelContext` is the channel a private answer is about, `workflow` the one
 *  this answer ends, `failed` or not (ABI 6; servers before 1.17 ignore them). */
export function botSay(target: string, text: string, replyTo: string = "", notice: bool = false,
  channelContext: string = "", workflow: string = "", failed: bool = false): bool {
  let js = '{"target":' + quote(target) + ',"text":' + quote(text);
  if (replyTo.length > 0) js += ',"reply_to":' + quote(replyTo);
  if (channelContext.length > 0) js += ',"channel_context":' + quote(channelContext);
  if (workflow.length > 0) {
    js += ',"workflow":' + quote(workflow);
    if (failed) js += ',"failed":true';
  }
  js += notice ? ',"notice":true}' : ',"notice":false}';
  const b = utf8(js);
  return raw.bot_say(b.ptr, b.len) == 0;
}

/** Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`, at
 *  most 24 KiB. Replaces the list before; best called in `ferrix_on_load`. Calls
 *  arrive in `ferrix_on_bot_command`. A plugin that calls this does not load on
 *  servers before ferrixd 1.17. */
export function botCommands(json: string): bool {
  const b = utf8(json);
  return raw.bot_commands(b.ptr, b.len) == 0;
}

/** Report what the bot is doing (ABI 6): the JSON text of a workflow or a step,
 *  at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
 *  `ferrix_on_bot_action`. A plugin that calls this does not load on servers
 *  before ferrixd 1.17. */
export function botWorkflow(json: string): bool {
  const b = utf8(json);
  return raw.bot_workflow(b.ptr, b.len) == 0;
}

/** Queue an HTTP request; returns its id (> 0) or -1 not granted, -2 refused, -3 busy.
 *  `headers` is a JSON object text such as '{"Accept":"application/json"}'. */
export function httpRequest(method: string, url: string, headers: string = "{}", body: string = ""): i32 {
  const js = '{"method":' + quote(method.length > 0 ? method : "GET") + ',"url":' + quote(url) +
    ',"headers":' + headers + ',"body":' + quote(body) + "}";
  const b = utf8(js);
  return raw.http_request(b.ptr, b.len);
}

/** ASCII-only upper-casing (IRC-safe; leaves other characters alone). */
export function asciiUpper(s: string): string {
  const parts = new Array<string>();
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    parts.push(String.fromCharCode(c >= 0x61 && c <= 0x7a ? c - 32 : c));
  }
  return parts.join("");
}

/** ASCII case-insensitive equality (ferrixd's `casemapping = ascii`). */
export function asciiEqualsIgnoreCase(a: string, b: string): bool {
  if (a.length != b.length) return false;
  for (let i = 0; i < a.length; i++) {
    let x = a.charCodeAt(i);
    let y = b.charCodeAt(i);
    if (x >= 0x41 && x <= 0x5a) x += 32;
    if (y >= 0x41 && y <= 0x5a) y += 32;
    if (x != y) return false;
  }
  return true;
}
