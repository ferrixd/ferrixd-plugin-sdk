// Package ferrix is the Go SDK for ferrixd WASM plugins (ABI 6), built with
// TinyGo:
//
//	tinygo build -target=wasm-unknown -no-debug -o plugin.wasm .
//
// The package exports `alloc` for you. Hooks are exported from package main:
//
//	//go:wasmexport ferrix_on_join
//	func onJoin(ptr, length int32) int32 {
//		ev := ferrix.Payload(ptr, length)
//		ferrix.Log("join: " + ev.Get("nick").Str(""))
//		return ferrix.Allow
//	}
//
// Outside TinyGo/wasm the host functions are stand-ins (queries find
// nothing, actions are dropped), so plugin logic can be unit-tested with
// plain `go test`.
package ferrix

import (
	"strconv"
	"unsafe"
)

// ABI is the ferrixd plugin ABI this SDK targets.
const ABI = 6

// Hook return values.
const (
	Allow int32 = 0
	Block int32 = 1
)

// Log levels for LogAt.
const (
	Debug int32 = 0
	Info  int32 = 1
	Warn  int32 = 2
	Error int32 = 3
)

// MaxPayload is the largest payload `alloc` accepts; bigger ones fail open
// (the event is allowed, the hook not called). 64 KiB covers every IRC event;
// raise it in an init() for large HTTP responses (up to 256 KiB of body,
// JSON-escaped). Keep it modest: TinyGo's garbage collector sweeps the whole
// heap, and every byte of heap costs fuel when it runs.
var MaxPayload int32 = 64 << 10

var payloadBuf []byte

// The host never frees what alloc returns, so there is one buffer, grown
// to the largest payload seen and reused for every call.
//
//go:wasmexport alloc
func alloc(n int32) int32 {
	if n < 0 || n > MaxPayload {
		return 0x7fffffff
	}
	if int(n) > len(payloadBuf) || payloadBuf == nil {
		size := 4096
		for size < int(n) {
			size *= 2
		}
		payloadBuf = make([]byte, size)
	}
	return int32(uintptr(unsafe.Pointer(&payloadBuf[0])))
}

// PayloadBytes returns the raw payload of the current hook call. The bytes
// are only valid until the hook returns.
func PayloadBytes(ptr, length int32) []byte {
	if length <= 0 {
		return nil
	}
	return unsafe.Slice((*byte)(unsafe.Add(unsafe.Pointer(nil), int(ptr))), int(length))
}

// PayloadText returns the payload as a string (for the v1 ferrix_on_message).
func PayloadText(ptr, length int32) string {
	return string(PayloadBytes(ptr, length))
}

// Payload returns the payload as a JSON view (copied, safe to keep).
func Payload(ptr, length int32) Json {
	return Json(PayloadText(ptr, length))
}

func sp(s string) (unsafe.Pointer, int32) {
	return unsafe.Pointer(unsafe.StringData(s)), int32(len(s))
}

func bp(b []byte) (unsafe.Pointer, int32) {
	if len(b) == 0 {
		return nil, 0
	}
	return unsafe.Pointer(&b[0]), int32(len(b))
}

// ------------------------------------------------------------------ JSON

// Json is a zero-copy view of a JSON value; an absent value is "".
type Json string

func isWs(c byte) bool { return c == ' ' || c == '\t' || c == '\n' || c == '\r' }

func skipWs(s string, i int) int {
	for i < len(s) && isWs(s[i]) {
		i++
	}
	return i
}

//go:noinline
func skipString(s string, i int) int {
	for i++; i < len(s); i++ {
		switch s[i] {
		case '"':
			return i + 1
		case '\\':
			i++
		}
	}
	return -1
}

func skipValue(s string, i int) int {
	i = skipWs(s, i)
	if i >= len(s) {
		return -1
	}
	depth := 0
	for {
		if i >= len(s) {
			return -1
		}
		c := s[i]
		switch {
		case c == '"':
			if i = skipString(s, i); i < 0 {
				return -1
			}
		case c == '{' || c == '[':
			depth++
			i++
		case c == '}' || c == ']':
			if depth == 0 {
				return -1
			}
			depth--
			i++
		case depth > 0 && (c == ',' || c == ':' || isWs(c)):
			i++
		default:
			from := i
			for i < len(s) && s[i] != ',' && s[i] != '}' && s[i] != ']' && !isWs(s[i]) {
				i++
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

// Get returns the field `key` of an object.
func (j Json) Get(key string) Json {
	s := string(j)
	i := skipWs(s, 0)
	if i >= len(s) || s[i] != '{' {
		return ""
	}
	i = skipWs(s, i+1)
	for i < len(s) && s[i] == '"' {
		kend := skipString(s, i)
		if kend < 0 {
			return ""
		}
		k := s[i+1 : kend-1]
		i = skipWs(s, kend)
		if i >= len(s) || s[i] != ':' {
			return ""
		}
		vstart := skipWs(s, i+1)
		vend := skipValue(s, vstart)
		if vend < 0 {
			return ""
		}
		if k == key {
			return Json(s[vstart:vend])
		}
		i = skipWs(s, vend)
		if i >= len(s) || s[i] != ',' {
			return ""
		}
		i = skipWs(s, i+1)
	}
	return ""
}

// At returns element `index` of an array.
func (j Json) At(index int) Json {
	s := string(j)
	i := skipWs(s, 0)
	if i >= len(s) || s[i] != '[' {
		return ""
	}
	i = skipWs(s, i+1)
	if i < len(s) && s[i] == ']' {
		return ""
	}
	for n := 0; i < len(s); n++ {
		end := skipValue(s, i)
		if end < 0 {
			return ""
		}
		if n == index {
			return Json(s[i:end])
		}
		i = skipWs(s, end)
		if i >= len(s) || s[i] != ',' {
			return ""
		}
		i = skipWs(s, i+1)
	}
	return ""
}

// Len returns the number of array elements.
func (j Json) Len() int {
	n := 0
	for j.At(n) != "" {
		n++
	}
	return n
}

// Strings returns the string elements of an array.
func (j Json) Strings() []string {
	var out []string
	for i := 0; ; i++ {
		v := j.At(i)
		if v == "" {
			return out
		}
		if s, ok := v.String(); ok {
			out = append(out, s)
		}
	}
}

func (j Json) Present() bool  { return j != "" }
func (j Json) IsNull() bool   { return j == "null" }
func (j Json) IsString() bool { return len(j) >= 2 && j[0] == '"' }

// Int returns an integer value.
func (j Json) Int() (int64, bool) {
	end := 0
	for end < len(j) && (j[end] == '-' || (j[end] >= '0' && j[end] <= '9')) {
		end++
	}
	v, err := strconv.ParseInt(string(j[:end]), 10, 64)
	return v, err == nil
}

// Bool returns a boolean value.
func (j Json) Bool() (bool, bool) {
	switch j {
	case "true":
		return true, true
	case "false":
		return false, true
	}
	return false, false
}

// String decodes a string value; ok is false for anything else.
func (j Json) String() (string, bool) {
	if !j.IsString() {
		return "", false
	}
	body := string(j[1 : len(j)-1])
	for i := 0; i < len(body); i++ {
		if body[i] == '\\' {
			return decode(body), true
		}
	}
	return body, true
}

// Str returns the string value, or fallback.
func (j Json) Str(fallback string) string {
	if s, ok := j.String(); ok {
		return s
	}
	return fallback
}

func hex4(s string) (rune, bool) {
	if len(s) < 4 {
		return 0, false
	}
	v, err := strconv.ParseUint(s[:4], 16, 32)
	return rune(v), err == nil
}

//go:noinline
func decode(body string) string {
	out := make([]byte, 0, len(body))
	for i := 0; i < len(body); i++ {
		c := body[i]
		if c != '\\' {
			out = append(out, c)
			continue
		}
		i++
		if i >= len(body) {
			break
		}
		switch e := body[i]; e {
		case 'n':
			out = append(out, '\n')
		case 'r':
			out = append(out, '\r')
		case 't':
			out = append(out, '\t')
		case 'b':
			out = append(out, 8)
		case 'f':
			out = append(out, 12)
		case 'u':
			cp, ok := hex4(body[i+1:])
			if !ok {
				cp = 0xFFFD
			} else {
				i += 4
			}
			if cp >= 0xD800 && cp < 0xDC00 && i+6 < len(body) && body[i+1] == '\\' && body[i+2] == 'u' {
				if lo, ok := hex4(body[i+3:]); ok && lo >= 0xDC00 && lo < 0xE000 {
					cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
					i += 6
				}
			}
			if cp >= 0xD800 && cp < 0xE000 {
				cp = 0xFFFD
			}
			out = appendRune(out, cp)
		default:
			out = append(out, e)
		}
	}
	return string(out)
}

func appendRune(out []byte, r rune) []byte {
	switch {
	case r < 0x80:
		return append(out, byte(r))
	case r < 0x800:
		return append(out, byte(0xC0|r>>6), byte(0x80|r&0x3F))
	case r < 0x10000:
		return append(out, byte(0xE0|r>>12), byte(0x80|(r>>6)&0x3F), byte(0x80|r&0x3F))
	default:
		return append(out, byte(0xF0|r>>18), byte(0x80|(r>>12)&0x3F), byte(0x80|(r>>6)&0x3F), byte(0x80|r&0x3F))
	}
}

// Quote returns s as a quoted JSON string.
func Quote(s string) string {
	const hex = "0123456789abcdef"
	out := make([]byte, 0, len(s)+2)
	out = append(out, '"')
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch c {
		case '"':
			out = append(out, '\\', '"')
		case '\\':
			out = append(out, '\\', '\\')
		case '\n':
			out = append(out, '\\', 'n')
		case '\r':
			out = append(out, '\\', 'r')
		case '\t':
			out = append(out, '\\', 't')
		default:
			if c < 0x20 {
				out = append(out, '\\', 'u', '0', '0', hex[c>>4], hex[c&15])
			} else {
				out = append(out, c)
			}
		}
	}
	return string(append(out, '"'))
}

// ---------------------------------------------------------------- host API

// Log writes at info level.
func Log(text string) { p, n := sp(text); rawLog(p, n) }

// LogAt writes at a chosen level (Debug, Info, Warn, Error).
func LogAt(level int32, text string) { p, n := sp(text); rawLogAt(level, p, n) }

// SetText replaces the current message's text (message hooks; then Allow).
func SetText(text string) { p, n := sp(text); rawSetText(p, n) }

// SetReason sets the FAIL reason when the hook blocks.
func SetReason(text string) { p, n := sp(text); rawSetReason(p, n) }

// NowMs is wall-clock milliseconds since the Unix epoch.
func NowMs() int64 { return rawNowMs() }

func query(call func(out unsafe.Pointer, cap int32) int32) (string, bool) {
	buf := make([]byte, 1024)
	for tries := 0; tries < 3; tries++ {
		p, c := bp(buf)
		n := call(p, c)
		if n < 0 {
			return "", false
		}
		if int(n) <= len(buf) {
			return string(buf[:n]), true
		}
		buf = make([]byte, n)
	}
	return "", false
}

// Config reads `[plugins.config.<plugin>]`.
func Config(key string) (string, bool) {
	kp, kl := sp(key)
	return query(func(out unsafe.Pointer, c int32) int32 { return rawConfigGet(kp, kl, out, c) })
}

// ConfigOr reads a setting or returns fallback.
func ConfigOr(key, fallback string) string {
	if v, ok := Config(key); ok {
		return v
	}
	return fallback
}

// KvGet reads from the plugin's key-value store.
func KvGet(key string) (string, bool) {
	kp, kl := sp(key)
	return query(func(out unsafe.Pointer, c int32) int32 { return rawKvGet(kp, kl, out, c) })
}

// KvSet stores a value (empty deletes); false when a bound was exceeded.
func KvSet(key, value string) bool {
	kp, kl := sp(key)
	vp, vl := sp(value)
	return rawKvSet(kp, kl, vp, vl) == 0
}

func jsonQuery(arg string, f func(unsafe.Pointer, int32, unsafe.Pointer, int32) int32) (Json, bool) {
	ap, al := sp(arg)
	s, ok := query(func(out unsafe.Pointer, c int32) int32 { return f(ap, al, out, c) })
	return Json(s), ok
}

// UserInfo: {"nick","user","host","account","away","oper","bot"} of a local user.
func UserInfo(nick string) (Json, bool) {
	return jsonQuery(nick, func(a unsafe.Pointer, al int32, out unsafe.Pointer, c int32) int32 { return rawUserInfo(a, al, out, c) })
}

// UserChannels: JSON array of a local user's channels.
func UserChannels(nick string) (Json, bool) {
	return jsonQuery(nick, func(a unsafe.Pointer, al int32, out unsafe.Pointer, c int32) int32 {
		return rawUserChannels(a, al, out, c)
	})
}

// ChannelInfo: {"name","topic","modes","members",…}.
func ChannelInfo(channel string) (Json, bool) {
	return jsonQuery(channel, func(a unsafe.Pointer, al int32, out unsafe.Pointer, c int32) int32 {
		return rawChannelInfo(a, al, out, c)
	})
}

// ChannelMembers: JSON array of member nicks.
func ChannelMembers(channel string) (Json, bool) {
	return jsonQuery(channel, func(a unsafe.Pointer, al int32, out unsafe.Pointer, c int32) int32 {
		return rawChannelMembers(a, al, out, c)
	})
}

// ServerInfo: {"name","sid","network","version",…}.
func ServerInfo() (Json, bool) {
	s, ok := query(func(out unsafe.Pointer, c int32) int32 { return rawServerInfo(out, c) })
	return Json(s), ok
}

// RandomBytes fills b (at most 256 bytes) from the host CSPRNG.
func RandomBytes(b []byte) bool {
	p, n := bp(b)
	return rawRandomBytes(p, n) == n
}

// Actions report whether they were queued (false: no grant, bad target, budget).

func SendNotice(target, text string) bool {
	tp, tl := sp(target)
	p, n := sp(text)
	return rawSendNotice(tp, tl, p, n) == 0
}

func SendMessage(target, text string) bool {
	tp, tl := sp(target)
	p, n := sp(text)
	return rawSendMessage(tp, tl, p, n) == 0
}

func Kick(channel, nick, reason string) bool {
	cp, cl := sp(channel)
	np, nl := sp(nick)
	rp, rl := sp(reason)
	return rawKick(cp, cl, np, nl, rp, rl) == 0
}

func SetMode(channel, modes string) bool {
	cp, cl := sp(channel)
	mp, ml := sp(modes)
	return rawSetMode(cp, cl, mp, ml) == 0
}

func SetTopic(channel, topic string) bool {
	cp, cl := sp(channel)
	tp, tl := sp(topic)
	return rawSetTopic(cp, cl, tp, tl) == 0
}

func Kline(mask, reason string) bool {
	mp, ml := sp(mask)
	rp, rl := sp(reason)
	return rawKline(mp, ml, rp, rl) == 0
}

func Gline(mask, reason string) bool {
	mp, ml := sp(mask)
	rp, rl := sp(reason)
	return rawGline(mp, ml, rp, rl) == 0
}

func Connect(server string) bool { p, n := sp(server); return rawConnect(p, n) == 0 }

func Squit(server, reason string) bool {
	sp1, sl := sp(server)
	rp, rl := sp(reason)
	return rawSquit(sp1, sl, rp, rl) == 0
}

func BotJoin(channel string) bool { p, n := sp(channel); return rawBotJoin(p, n) == 0 }

func BotPart(channel, reason string) bool {
	cp, cl := sp(channel)
	rp, rl := sp(reason)
	return rawBotPart(cp, cl, rp, rl) == 0
}

// BotMessage is what BotSay sends. ReplyTo is a msgid ("" for none).
type BotMessage struct {
	Target, Text, ReplyTo string
	Notice                bool

	// ABI 6; servers before ferrixd 1.17 ignore these.
	ChannelContext string // the channel a private answer is about
	Workflow       string // the workflow this answer ends
	Failed         bool   // the workflow did not work out
}

// BotSay lets the plugin's bot speak.
func BotSay(m BotMessage) bool {
	js := `{"target":` + Quote(m.Target) + `,"text":` + Quote(m.Text)
	if m.ReplyTo != "" {
		js += `,"reply_to":` + Quote(m.ReplyTo)
	}
	if m.ChannelContext != "" {
		js += `,"channel_context":` + Quote(m.ChannelContext)
	}
	if m.Workflow != "" {
		js += `,"workflow":` + Quote(m.Workflow)
		if m.Failed {
			js += `,"failed":true`
		}
	}
	if m.Notice {
		js += `,"notice":true}`
	} else {
		js += `,"notice":false}`
	}
	p, n := sp(js)
	return rawBotSay(p, n) == 0
}

// BotCommands says which commands the bot has (ABI 6): the JSON text
// {"commands":[...]}, at most 24 KiB. It replaces the list before; best called
// in ferrix_on_load. Calls arrive in ferrix_on_bot_command. A plugin that calls
// this does not load on servers before ferrixd 1.17.
func BotCommands(json string) bool { p, n := sp(json); return rawBotCommands(p, n) == 0 }

// BotWorkflow reports what the bot is doing (ABI 6): the JSON text of a
// workflow or a step, at most 32 KiB. Everybody in the channel sees it.
// Decisions arrive in ferrix_on_bot_action. A plugin that calls this does not
// load on servers before ferrixd 1.17.
func BotWorkflow(json string) bool { p, n := sp(json); return rawBotWorkflow(p, n) == 0 }

// HTTPRequest queues a request. Headers is a name→value map. It returns the
// request id (> 0), or -1 not granted, -2 refused, -3 busy.
func HTTPRequest(method, url string, headers map[string]string, body string) int32 {
	if method == "" {
		method = "GET"
	}
	js := `{"method":` + Quote(method) + `,"url":` + Quote(url) + `,"headers":{`
	first := true
	for k, v := range headers {
		if !first {
			js += ","
		}
		first = false
		js += Quote(k) + ":" + Quote(v)
	}
	js += `},"body":` + Quote(body) + "}"
	p, n := sp(js)
	return rawHTTPRequest(p, n)
}

// Itoa is strconv.Itoa for int64, re-exported for convenience.
func Itoa(v int64) string { return strconv.FormatInt(v, 10) }
