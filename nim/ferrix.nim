## Nim SDK for ferrixd WASM plugins (ABI 6).
##
## .. code-block:: nim
##   import ferrix
##
##   proc onJoin(ev: Json): Verdict =
##     log("join: " & ev["nick"].str)
##     Allow
##   exportHook("ferrix_on_join", onJoin)
##
## Build with the switches in `ferrix_wasm.nims` (Nim → C → wasm32 via
## `zig cc`, no libc, no WASI). The module exports `alloc` for you.

import std/strutils

const abi* = 6
## Largest payload `alloc` accepts; bigger ones fail open.
const maxPayload* = 2 * 1024 * 1024

type
  Verdict* = enum
    Allow = 0, Block = 1
  Level* = enum
    lvDebug = 0, lvInfo = 1, lvWarn = 2, lvError = 3

# ------------------------------------------------------------ raw imports

{.push cdecl.}
proc rawLog*(p: pointer, n: int32) {.importc: "ferrix_nim_log", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"log\"))) $# $#$#".}
proc rawLogAt*(level: int32, p: pointer, n: int32) {.importc: "ferrix_nim_log_at", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"log_at\"))) $# $#$#".}
proc rawSetText*(p: pointer, n: int32) {.importc: "ferrix_nim_set_text", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"set_text\"))) $# $#$#".}
proc rawSetReason*(p: pointer, n: int32) {.importc: "ferrix_nim_set_reason", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"set_reason\"))) $# $#$#".}
proc rawKvSet*(k: pointer, kl: int32, v: pointer, vl: int32): int32 {.importc: "ferrix_nim_kv_set", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"kv_set\"))) $# $#$#".}
proc rawKvGet*(k: pointer, kl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_kv_get", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"kv_get\"))) $# $#$#".}
proc rawNowMs*(): int64 {.importc: "ferrix_nim_now_ms", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"now_ms\"))) $# $#$#".}
proc rawChannelMembers*(c: pointer, cl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_channel_members", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"channel_members\"))) $# $#$#".}
proc rawUserInfo*(n: pointer, nl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_user_info", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"user_info\"))) $# $#$#".}
proc rawUserChannels*(n: pointer, nl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_user_channels", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"user_channels\"))) $# $#$#".}
proc rawChannelInfo*(c: pointer, cl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_channel_info", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"channel_info\"))) $# $#$#".}
proc rawServerInfo*(o: pointer, cap: int32): int32 {.importc: "ferrix_nim_server_info", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"server_info\"))) $# $#$#".}
proc rawConfigGet*(k: pointer, kl: int32, o: pointer, cap: int32): int32 {.importc: "ferrix_nim_config_get", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"config_get\"))) $# $#$#".}
proc rawRandomBytes*(o: pointer, n: int32): int32 {.importc: "ferrix_nim_random_bytes", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"random_bytes\"))) $# $#$#".}
proc rawSendNotice*(t: pointer, tl: int32, p: pointer, l: int32): int32 {.importc: "ferrix_nim_send_notice", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"send_notice\"))) $# $#$#".}
proc rawSendMessage*(t: pointer, tl: int32, p: pointer, l: int32): int32 {.importc: "ferrix_nim_send_message", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"send_message\"))) $# $#$#".}
proc rawKick*(c: pointer, cl: int32, n: pointer, nl: int32, r: pointer, rl: int32): int32 {.importc: "ferrix_nim_kick", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"kick\"))) $# $#$#".}
proc rawSetMode*(c: pointer, cl: int32, m: pointer, ml: int32): int32 {.importc: "ferrix_nim_set_mode", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"set_mode\"))) $# $#$#".}
proc rawSetTopic*(c: pointer, cl: int32, t: pointer, tl: int32): int32 {.importc: "ferrix_nim_set_topic", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"set_topic\"))) $# $#$#".}
proc rawKline*(m: pointer, ml: int32, r: pointer, rl: int32): int32 {.importc: "ferrix_nim_kline", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"kline\"))) $# $#$#".}
proc rawGline*(m: pointer, ml: int32, r: pointer, rl: int32): int32 {.importc: "ferrix_nim_gline", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"gline\"))) $# $#$#".}
proc rawConnect*(n: pointer, nl: int32): int32 {.importc: "ferrix_nim_connect", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"connect\"))) $# $#$#".}
proc rawSquit*(s: pointer, sl: int32, r: pointer, rl: int32): int32 {.importc: "ferrix_nim_squit", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"squit\"))) $# $#$#".}
proc rawHttpRequest*(p: pointer, l: int32): int32 {.importc: "ferrix_nim_http_request", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"http_request\"))) $# $#$#".}
proc rawBotJoin*(c: pointer, cl: int32): int32 {.importc: "ferrix_nim_bot_join", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"bot_join\"))) $# $#$#".}
proc rawBotPart*(c: pointer, cl: int32, r: pointer, rl: int32): int32 {.importc: "ferrix_nim_bot_part", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"bot_part\"))) $# $#$#".}
proc rawBotSay*(p: pointer, l: int32): int32 {.importc: "ferrix_nim_bot_say", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"bot_say\"))) $# $#$#".}
proc rawBotCommands*(p: pointer, l: int32): int32 {.importc: "ferrix_nim_bot_commands", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"bot_commands\"))) $# $#$#".}
proc rawBotWorkflow*(p: pointer, l: int32): int32 {.importc: "ferrix_nim_bot_workflow", codegenDecl: "__attribute__((import_module(\"ferrix\"), import_name(\"bot_workflow\"))) $# $#$#".}
{.pop.}

# ---------------------------------------------------------------- memory

proc NimMain() {.importc, cdecl.}

var initialized = false
var payloadBuf: ptr UncheckedArray[byte]
var payloadCap = 0

proc ferrixAlloc(n: int32): int32 {.exportc: "ferrix_nim_alloc", cdecl,
    codegenDecl: "__attribute__((export_name(\"alloc\"))) $# $#$#".} =
  ## The host never frees what `alloc` returns: one buffer, grown to the
  ## largest payload seen. `alloc` precedes every hook call, so it also runs
  ## the Nim module initializers once.
  if not initialized:
    initialized = true
    NimMain()
  if n < 0 or n > maxPayload: return 0x7fffffff'i32
  if n.int > payloadCap or payloadBuf == nil:
    var cap = 4096
    while cap < n.int: cap *= 2
    if payloadBuf != nil: dealloc(payloadBuf)
    payloadBuf = cast[ptr UncheckedArray[byte]](alloc(cap))
    payloadCap = cap
  cast[int32](payloadBuf)

proc payloadText*(p, n: int32): string =
  ## The current hook's payload (copied).
  if n <= 0: return ""
  result = newString(n.int)
  copyMem(result[0].addr, cast[pointer](p), n.int)

# ------------------------------------------------------------------ JSON

type Json* = object
  ## A view of one JSON value; an absent value has `raw == ""`.
  raw*: string

proc payload*(p, n: int32): Json = Json(raw: payloadText(p, n))
proc toJson*(text: string): Json = Json(raw: text)

proc isWs(c: char): bool {.inline.} = c in {' ', '\t', '\n', '\r'}

proc skipWs(s: string, i: int): int {.inline.} =
  result = i
  while result < s.len and isWs(s[result]): inc result

proc skipString(s: string, start: int): int {.noinline.} =
  var i = start + 1
  while i < s.len:
    case s[i]
    of '"': return i + 1
    of '\\': i += 2
    else: inc i
  -1

proc skipValue(s: string, start: int): int =
  var i = skipWs(s, start)
  var depth = 0
  if i >= s.len: return -1
  while true:
    if i >= s.len: return -1
    let c = s[i]
    if c == '"':
      i = skipString(s, i)
      if i < 0: return -1
    elif c in {'{', '['}:
      inc depth; inc i
    elif c in {'}', ']'}:
      if depth == 0: return -1
      dec depth; inc i
    elif depth > 0 and (c in {',', ':'} or isWs(c)):
      inc i
    else:
      let frm = i
      while i < s.len and s[i] notin {',', '}', ']'} and not isWs(s[i]): inc i
      if i == frm: return -1
    if depth == 0: return i

proc `[]`*(j: Json, key: string): Json =
  ## Field `key` of an object.
  let s = j.raw
  var i = skipWs(s, 0)
  if i >= s.len or s[i] != '{': return
  i = skipWs(s, i + 1)
  while i < s.len and s[i] == '"':
    let kend = skipString(s, i)
    if kend < 0: return
    let match = kend - i - 2 == key.len and s.continuesWith(key, i + 1)
    i = skipWs(s, kend)
    if i >= s.len or s[i] != ':': return
    let vstart = skipWs(s, i + 1)
    let vend = skipValue(s, vstart)
    if vend < 0: return
    if match: return Json(raw: s[vstart ..< vend])
    i = skipWs(s, vend)
    if i >= s.len or s[i] != ',': return
    i = skipWs(s, i + 1)

proc `[]`*(j: Json, index: int): Json =
  ## Element `index` of an array.
  let s = j.raw
  var i = skipWs(s, 0)
  if i >= s.len or s[i] != '[': return
  i = skipWs(s, i + 1)
  if i < s.len and s[i] == ']': return
  var k = 0
  while i < s.len:
    let e = skipValue(s, i)
    if e < 0: return
    if k == index: return Json(raw: s[i ..< e])
    i = skipWs(s, e)
    if i >= s.len or s[i] != ',': return
    i = skipWs(s, i + 1)
    inc k

proc len*(j: Json): int =
  ## Number of array elements.
  while j[result].raw.len > 0: inc result

proc present*(j: Json): bool = j.raw.len > 0
proc isNull*(j: Json): bool = j.raw == "null"
proc isString*(j: Json): bool = j.raw.len >= 2 and j.raw[0] == '"'

proc toInt*(j: Json, default = 0'i64): int64 =
  var i = 0
  var neg = false
  if j.raw.len > 0 and j.raw[0] == '-': neg = true; i = 1
  if i >= j.raw.len or j.raw[i] notin {'0'..'9'}: return default
  while i < j.raw.len and j.raw[i] in {'0'..'9'}:
    result = result * 10 + (ord(j.raw[i]) - ord('0')).int64
    inc i
  if neg: result = -result

proc toBool*(j: Json, default = false): bool =
  if j.raw == "true": true elif j.raw == "false": false else: default

proc hex4(s: string, i: int): int =
  if i + 4 > s.len: return -1
  for k in 0 ..< 4:
    let c = s[i + k]
    result = result shl 4
    case c
    of '0'..'9': result = result or (ord(c) - ord('0'))
    of 'a'..'f': result = result or (ord(c) - ord('a') + 10)
    of 'A'..'F': result = result or (ord(c) - ord('A') + 10)
    else: return -1

proc addUtf8(s: var string, cp: int) =
  if cp < 0x80: s.add chr(cp)
  elif cp < 0x800:
    s.add chr(0xC0 or (cp shr 6)); s.add chr(0x80 or (cp and 0x3F))
  elif cp < 0x10000:
    s.add chr(0xE0 or (cp shr 12)); s.add chr(0x80 or ((cp shr 6) and 0x3F)); s.add chr(0x80 or (cp and 0x3F))
  else:
    s.add chr(0xF0 or (cp shr 18)); s.add chr(0x80 or ((cp shr 12) and 0x3F))
    s.add chr(0x80 or ((cp shr 6) and 0x3F)); s.add chr(0x80 or (cp and 0x3F))

proc decode(body: string): string {.noinline.} =
  result = newStringOfCap(body.len)
  var i = 0
  while i < body.len:
    let c = body[i]
    if c != '\\':
      result.add c
      inc i
      continue
    inc i
    if i >= body.len: break
    case body[i]
    of 'n': result.add '\n'
    of 'r': result.add '\r'
    of 't': result.add '\t'
    of 'b': result.add '\b'
    of 'f': result.add '\f'
    of 'u':
      var cp = hex4(body, i + 1)
      if cp < 0: cp = 0xFFFD
      else: i += 4
      if cp >= 0xD800 and cp < 0xDC00 and i + 6 < body.len and body[i + 1] == '\\' and body[i + 2] == 'u':
        let lo = hex4(body, i + 3)
        if lo >= 0xDC00 and lo < 0xE000:
          cp = 0x10000 + ((cp - 0xD800) shl 10) + (lo - 0xDC00)
          i += 6
      if cp >= 0xD800 and cp < 0xE000: cp = 0xFFFD
      result.addUtf8 cp
    else: result.add body[i]
    inc i

proc str*(j: Json, default = ""): string =
  ## Decoded string value, or `default` when not a string.
  if not j.isString: return default
  let body = j.raw[1 ..< j.raw.len - 1]
  if '\\' notin body: body else: decode(body)

proc quote*(s: string): string =
  ## `s` as a quoted JSON string.
  const hex = "0123456789abcdef"
  result = newStringOfCap(s.len + 2)
  result.add '"'
  for c in s:
    case c
    of '"': result.add "\\\""
    of '\\': result.add "\\\\"
    of '\n': result.add "\\n"
    of '\r': result.add "\\r"
    of '\t': result.add "\\t"
    of '\0'..'\x08', '\x0b', '\x0c', '\x0e'..'\x1f':
      result.add "\\u00"
      result.add hex[ord(c) shr 4]
      result.add hex[ord(c) and 15]
    else: result.add c
  result.add '"'

# ---------------------------------------------------------------- hooks

template exportHook*(name: static string, handler: untyped) =
  ## Export `handler` (proc(ev: Json): Verdict, or returning nothing) as the hook `name`.
  proc hookImpl(p, n: int32): int32 {.gensym, cdecl, exportc: "ferrix_nim_" & name,
      codegenDecl: "__attribute__((export_name(\"" & name & "\"))) $# $#$#".} =
    let ev = payload(p, n)
    when compiles(int32(ord(handler(ev)))):
      int32(ord(handler(ev)))
    else:
      handler(ev)
      0

# -------------------------------------------------------------- host API

template sp(s: string): (pointer, int32) =
  ((if s.len > 0: s[0].unsafeAddr.pointer else: nil), s.len.int32)

proc log*(text: string) =
  let (p, n) = sp(text)
  rawLog(p, n)

proc logAt*(level: Level, text: string) =
  let (p, n) = sp(text)
  rawLogAt(ord(level).int32, p, n)

proc setText*(text: string) =
  ## Replace the current message's text (message hooks; then Allow).
  let (p, n) = sp(text)
  rawSetText(p, n)

proc setReason*(text: string) =
  ## The FAIL reason when this hook blocks.
  let (p, n) = sp(text)
  rawSetReason(p, n)

proc nowMs*(): int64 = rawNowMs()

type QueryFn = proc (o: pointer, cap: int32): int32 {.closure.}

proc runQuery(f: QueryFn): (bool, string) =
  ## ferrixd's "returns the needed length, writes when it fits" contract.
  var cap = 1024
  for tries in 0 ..< 3:
    var buf = newString(cap)
    let n = f(buf[0].addr, cap.int32)
    if n < 0: return (false, "")
    if n.int <= cap:
      buf.setLen(n.int)
      return (true, buf)
    cap = n.int
  (false, "")

template query(callExpr: untyped): (bool, string) =
  runQuery(proc (o {.inject.}: pointer, cap {.inject.}: int32): int32 = callExpr)

proc config*(key: string): (bool, string) =
  ## A setting from `[plugins.config.<plugin>]`: (found, value).
  let (k, kl) = sp(key)
  query(rawConfigGet(k, kl, o, cap))

proc configOr*(key, default: string): string =
  let (found, value) = config(key)
  if found: value else: default

proc kvGet*(key: string): (bool, string) =
  let (k, kl) = sp(key)
  query(rawKvGet(k, kl, o, cap))

proc kvSet*(key, value: string): bool {.discardable.} =
  ## Store a value (empty deletes); false when a bound was exceeded.
  let (k, kl) = sp(key)
  let (v, vl) = sp(value)
  rawKvSet(k, kl, v, vl) == 0

proc jsonResult(r: (bool, string)): (bool, Json) = (r[0], Json(raw: r[1]))

proc userInfo*(nick: string): (bool, Json) =
  let (a, al) = sp(nick)
  jsonResult(query(rawUserInfo(a, al, o, cap)))

proc userChannels*(nick: string): (bool, Json) =
  let (a, al) = sp(nick)
  jsonResult(query(rawUserChannels(a, al, o, cap)))

proc channelInfo*(channel: string): (bool, Json) =
  let (a, al) = sp(channel)
  jsonResult(query(rawChannelInfo(a, al, o, cap)))

proc channelMembers*(channel: string): (bool, Json) =
  let (a, al) = sp(channel)
  jsonResult(query(rawChannelMembers(a, al, o, cap)))

proc serverInfo*(): (bool, Json) =
  jsonResult(query(rawServerInfo(o, cap)))

proc randomBytes*(n: int): seq[byte] =
  ## Up to 256 bytes from the host CSPRNG (empty on failure).
  result = newSeq[byte](n)
  if n == 0 or rawRandomBytes(result[0].addr, n.int32) != n.int32: result.setLen(0)

# Actions return true when queued, false when refused.

proc sendNotice*(target, text: string): bool {.discardable.} =
  let (t, tl) = sp(target)
  let (p, n) = sp(text)
  rawSendNotice(t, tl, p, n) == 0

proc sendMessage*(target, text: string): bool {.discardable.} =
  let (t, tl) = sp(target)
  let (p, n) = sp(text)
  rawSendMessage(t, tl, p, n) == 0

proc kick*(channel, nick: string, reason = ""): bool {.discardable.} =
  let (c, cl) = sp(channel)
  let (n, nl) = sp(nick)
  let (r, rl) = sp(reason)
  rawKick(c, cl, n, nl, r, rl) == 0

proc setMode*(channel, modes: string): bool {.discardable.} =
  let (c, cl) = sp(channel)
  let (m, ml) = sp(modes)
  rawSetMode(c, cl, m, ml) == 0

proc setTopic*(channel, topic: string): bool {.discardable.} =
  let (c, cl) = sp(channel)
  let (t, tl) = sp(topic)
  rawSetTopic(c, cl, t, tl) == 0

proc kline*(mask, reason: string): bool {.discardable.} =
  let (m, ml) = sp(mask)
  let (r, rl) = sp(reason)
  rawKline(m, ml, r, rl) == 0

proc gline*(mask, reason: string): bool {.discardable.} =
  let (m, ml) = sp(mask)
  let (r, rl) = sp(reason)
  rawGline(m, ml, r, rl) == 0

proc connect*(server: string): bool {.discardable.} =
  let (s, sl) = sp(server)
  rawConnect(s, sl) == 0

proc squit*(server, reason: string): bool {.discardable.} =
  let (s, sl) = sp(server)
  let (r, rl) = sp(reason)
  rawSquit(s, sl, r, rl) == 0

proc botJoin*(channel: string): bool {.discardable.} =
  let (c, cl) = sp(channel)
  rawBotJoin(c, cl) == 0

proc botPart*(channel: string, reason = ""): bool {.discardable.} =
  let (c, cl) = sp(channel)
  let (r, rl) = sp(reason)
  rawBotPart(c, cl, r, rl) == 0

proc botSay*(target, text: string, replyTo = "", notice = false,
             channelContext = "", workflow = "", failed = false): bool {.discardable.} =
  ## Let the plugin's bot speak. `replyTo` is a msgid ("" for none).
  ## `channelContext` is the channel a private answer is about, `workflow` the one
  ## this answer ends, `failed` or not (ABI 6; servers before 1.17 ignore them).
  var js = "{\"target\":" & quote(target) & ",\"text\":" & quote(text)
  if replyTo.len > 0: js.add ",\"reply_to\":" & quote(replyTo)
  if channelContext.len > 0: js.add ",\"channel_context\":" & quote(channelContext)
  if workflow.len > 0:
    js.add ",\"workflow\":" & quote(workflow)
    if failed: js.add ",\"failed\":true"
  js.add(if notice: ",\"notice\":true}" else: ",\"notice\":false}")
  let (p, n) = sp(js)
  rawBotSay(p, n) == 0

proc botCommands*(json: string): bool {.discardable.} =
  ## Say which commands the bot has (ABI 6): the JSON text `{"commands":[...]}`,
  ## at most 24 KiB. Replaces the list before; best called in `ferrix_on_load`.
  ## Calls arrive in `ferrix_on_bot_command`. A plugin that calls this does not
  ## load on servers before ferrixd 1.17.
  let (p, n) = sp(json)
  rawBotCommands(p, n) == 0

proc botWorkflow*(json: string): bool {.discardable.} =
  ## Report what the bot is doing (ABI 6): the JSON text of a workflow or a
  ## step, at most 32 KiB. Everybody in the channel sees it. Decisions arrive in
  ## `ferrix_on_bot_action`. A plugin that calls this does not load on servers
  ## before ferrixd 1.17.
  let (p, n) = sp(json)
  rawBotWorkflow(p, n) == 0

proc httpRequest*(meth, url: string, headers: openArray[(string, string)] = [], body = ""): int32 =
  ## Queue an HTTP request: id (> 0), or -1 not granted, -2 refused, -3 busy.
  var js = "{\"method\":" & quote(if meth.len > 0: meth else: "GET") & ",\"url\":" & quote(url) & ",\"headers\":{"
  for i, (k, v) in headers:
    if i > 0: js.add ','
    js.add quote(k) & ":" & quote(v)
  js.add "},\"body\":" & quote(body) & "}"
  let (p, n) = sp(js)
  rawHttpRequest(p, n)
