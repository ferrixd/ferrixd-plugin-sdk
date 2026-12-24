// The demo plugin (see examples/README.md) in Go (TinyGo).
//
//	tinygo build -target=wasm-unknown -no-debug -o demo_go.wasm .
package main

import (
	"strconv"
	"strings"

	fx "github.com/ferrixd/ferrixd-plugin-sdk/go/ferrix"
)

func main() {}

//go:wasmexport ferrix_on_load
func onLoad(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	api, _ := ev.Get("api").Int()
	fx.LogAt(fx.Info, "demo loaded: api="+fx.Itoa(api)+" plugin="+ev.Get("plugin").Str(""))
	loads := int64(0)
	if v, ok := fx.KvGet("loads"); ok {
		loads, _ = strconv.ParseInt(v, 10, 64)
	}
	fx.KvSet("loads", fx.Itoa(loads+1))
	return fx.Allow
}

//go:wasmexport ferrix_on_message_v2
func onMessage(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	source := ev.Get("source").Str("")
	target := ev.Get("target").Str("")
	text := ev.Get("text").Str("")
	badword := fx.ConfigOr("badword", "darn")
	if badword != "" && strings.Contains(text, badword) {
		fx.SetReason("watch your language, " + source)
		return fx.Block
	}
	switch {
	case strings.HasPrefix(text, "!shout "):
		loud := []byte(text[len("!shout "):])
		for i, c := range loud {
			if c >= 'a' && c <= 'z' {
				loud[i] = c - 32
			}
		}
		fx.SetText(string(loud))
	case text == "!whoami":
		reply := "who are you?"
		if info, ok := fx.UserInfo(source); ok {
			reply = "you are " + info.Get("nick").Str("") + ", account " + info.Get("account").Str("none")
		}
		fx.SendNotice(source, reply)
	case text == "!dice":
		b := []byte{0}
		fx.RandomBytes(b)
		fx.SendMessage(target, source+" rolled "+strconv.Itoa(int(b[0])%6+1))
	case text == "!members":
		members, _ := fx.ChannelMembers(target)
		n := members.Len()
		reply := strconv.Itoa(n) + " members"
		if n > 0 {
			reply += ", first: " + members.At(0).Str("")
		}
		fx.SendMessage(target, reply)
	}
	return fx.Allow
}

//go:wasmexport ferrix_on_join
func onJoin(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	nick, channel := ev.Get("nick").Str(""), ev.Get("channel").Str("")
	if strings.EqualFold(channel, fx.ConfigOr("welcome_channel", "#lobby")) {
		fx.SendNotice(nick, "Welcome to "+channel+", "+nick+"!")
	}
	return fx.Allow
}

//go:wasmexport ferrix_on_timer
func onTimer(ptr, length int32) int32 {
	tick, _ := fx.Payload(ptr, length).Get("tick").Int()
	fx.KvSet("last_tick", fx.Itoa(tick))
	return fx.Allow
}

//go:wasmexport ferrix_on_bot_message
func onBotMessage(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	target, ok := ev.Get("channel").String()
	if !ok {
		target = ev.Get("source").Str("")
	}
	fx.BotSay(fx.BotMessage{Target: target, Text: "echo: " + ev.Get("text").Str(""), ReplyTo: ev.Get("msgid").Str("")})
	return fx.Allow
}

// ABI 5 (ferrixd 1.16): messages that consist of tags only.
//
//go:wasmexport ferrix_on_tagmsg
func onTagmsg(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	reaction := ev.Get("tags").Get("+draft/react").Str("")
	badword := fx.ConfigOr("badword", "darn")
	if badword == "" || !strings.Contains(reaction, badword) {
		return fx.Allow
	}
	fx.SetReason("watch your language, " + ev.Get("source").Str(""))
	return fx.Block
}

// ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
//
//go:wasmexport ferrix_on_bot_status
func onBotStatus(ptr, length int32) int32 {
	ev := fx.Payload(ptr, length)
	status := ev.Get("nick").Str("")
	if connected, _ := ev.Get("connected").Bool(); connected {
		status += " up"
	} else {
		status += " down: " + ev.Get("reason").Str("?")
	}
	fx.KvSet("bot", status)
	return fx.Allow
}
