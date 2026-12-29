## The demo plugin (see examples/README.md) in Nim.
##   nim c -o:demo_nim.wasm demo.nim
import std/strutils
import ferrix

# The commands of the bot (ABI 6).
const commands = """{"commands":[{"name":"echo","description":"Say it again","contexts":["public","private","pm"],"options":[{"name":"text","type":"string","required":true}]}]}"""

proc onLoad(ev: Json) =
  logAt(lvInfo, "demo loaded: api=" & $ev["api"].toInt & " plugin=" & ev["plugin"].str)
  let (found, stored) = kvGet("loads")
  let loads = if found: toJson(stored).toInt else: 0
  kvSet("loads", $(loads + 1))
  botCommands(commands)

proc onMessage(ev: Json): Verdict =
  let source = ev["source"].str
  let target = ev["target"].str
  let text = ev["text"].str
  let badword = configOr("badword", "darn")
  if badword.len > 0 and badword in text:
    setReason("watch your language, " & source)
    return Block
  if text.startsWith("!shout "):
    setText(text[7 .. ^1].toUpperAscii)
  elif text == "!whoami":
    let (found, info) = userInfo(source)
    let reply = if found: "you are " & info["nick"].str & ", account " & info["account"].str("none")
                else: "who are you?"
    sendNotice(source, reply)
  elif text == "!dice":
    let r = randomBytes(1)
    let roll = if r.len > 0: int(r[0]) mod 6 + 1 else: 1
    sendMessage(target, source & " rolled " & $roll)
  elif text == "!members":
    let (_, members) = channelMembers(target)
    let n = members.len
    var reply = $n & " members"
    if n > 0: reply.add ", first: " & members[0].str
    sendMessage(target, reply)
  Allow

proc onJoin(ev: Json) =
  let nick = ev["nick"].str
  let channel = ev["channel"].str
  if cmpIgnoreCase(channel, configOr("welcome_channel", "#lobby")) == 0:
    sendNotice(nick, "Welcome to " & channel & ", " & nick & "!")

proc onTimer(ev: Json) =
  kvSet("last_tick", $ev["tick"].toInt)

proc onBotMessage(ev: Json) =
  let channel = ev["channel"]
  let target = if channel.isString: channel.str else: ev["source"].str
  botSay(target, "echo: " & ev["text"].str, replyTo = ev["msgid"].str)

# ABI 5 (ferrixd 1.16): messages that consist of tags only.
proc onTagmsg(ev: Json): Verdict =
  let reaction = ev["tags"]["+draft/react"].str
  let badword = configOr("badword", "darn")
  if badword.len > 0 and badword in reaction:
    setReason("watch your language, " & ev["source"].str)
    return Block
  Allow

# ABI 5 (ferrixd 1.16): the plugin's own bot came up or went away.
proc onBotStatus(ev: Json) =
  let state = if ev["connected"].toBool: " up" else: " down: " & ev["reason"].str("?")
  kvSet("bot", ev["nick"].str & state)

# ABI 6 (ferrixd 1.17): somebody called the command of the bot. The bot shows
# that it works on it, and ends that with the answer.
proc onBotCommand(ev: Json) =
  let context = ev["context"].str
  let channel = ev["channel"].str
  let msgid = ev["msgid"].str
  let target = if context == "public": channel else: ev["source"].str
  var start = "{\"workflow\":\"echo\",\"state\":\"start\",\"target\":" & quote(target)
  if msgid.len > 0: start.add ",\"trigger\":" & quote(msgid)
  botWorkflow(start & "}")
  botSay(target, "echo: " & ev["options"]["text"].str, replyTo = msgid,
         channelContext = (if context == "private": channel else: ""), workflow = "echo")

# ABI 6 (ferrixd 1.17): somebody stops the work of the bot, or decides about it.
proc onBotAction(ev: Json) =
  let action = ev["action"].str
  if action == "cancel":
    botWorkflow("{\"workflow\":" & quote(ev["workflow"].str) & ",\"state\":\"cancelled\"}")
    return
  let content = if ev["content"].isString: " " & ev["content"].str else: ""
  kvSet("action", ev["source"].str & ": " & action & content)

exportHook("ferrix_on_load", onLoad)
exportHook("ferrix_on_message_v2", onMessage)
exportHook("ferrix_on_join", onJoin)
exportHook("ferrix_on_timer", onTimer)
exportHook("ferrix_on_bot_message", onBotMessage)
exportHook("ferrix_on_tagmsg", onTagmsg)
exportHook("ferrix_on_bot_status", onBotStatus)
exportHook("ferrix_on_bot_command", onBotCommand)
exportHook("ferrix_on_bot_action", onBotAction)
