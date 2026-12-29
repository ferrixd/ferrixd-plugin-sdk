//go:build tinygo.wasm

package ferrix

import "unsafe"

//go:wasmimport ferrix log
func rawLog(ptr unsafe.Pointer, n int32)

//go:wasmimport ferrix log_at
func rawLogAt(level int32, ptr unsafe.Pointer, n int32)

//go:wasmimport ferrix set_text
func rawSetText(ptr unsafe.Pointer, n int32)

//go:wasmimport ferrix set_reason
func rawSetReason(ptr unsafe.Pointer, n int32)

//go:wasmimport ferrix kv_set
func rawKvSet(k unsafe.Pointer, kl int32, v unsafe.Pointer, vl int32) int32

//go:wasmimport ferrix kv_get
func rawKvGet(k unsafe.Pointer, kl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix now_ms
func rawNowMs() int64

//go:wasmimport ferrix channel_members
func rawChannelMembers(c unsafe.Pointer, cl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix user_info
func rawUserInfo(n unsafe.Pointer, nl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix user_channels
func rawUserChannels(n unsafe.Pointer, nl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix channel_info
func rawChannelInfo(c unsafe.Pointer, cl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix server_info
func rawServerInfo(out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix config_get
func rawConfigGet(k unsafe.Pointer, kl int32, out unsafe.Pointer, cap int32) int32

//go:wasmimport ferrix random_bytes
func rawRandomBytes(out unsafe.Pointer, n int32) int32

//go:wasmimport ferrix send_notice
func rawSendNotice(t unsafe.Pointer, tl int32, p unsafe.Pointer, l int32) int32

//go:wasmimport ferrix send_message
func rawSendMessage(t unsafe.Pointer, tl int32, p unsafe.Pointer, l int32) int32

//go:wasmimport ferrix kick
func rawKick(c unsafe.Pointer, cl int32, n unsafe.Pointer, nl int32, r unsafe.Pointer, rl int32) int32

//go:wasmimport ferrix set_mode
func rawSetMode(c unsafe.Pointer, cl int32, m unsafe.Pointer, ml int32) int32

//go:wasmimport ferrix set_topic
func rawSetTopic(c unsafe.Pointer, cl int32, t unsafe.Pointer, tl int32) int32

//go:wasmimport ferrix kline
func rawKline(m unsafe.Pointer, ml int32, r unsafe.Pointer, rl int32) int32

//go:wasmimport ferrix gline
func rawGline(m unsafe.Pointer, ml int32, r unsafe.Pointer, rl int32) int32

//go:wasmimport ferrix connect
func rawConnect(n unsafe.Pointer, nl int32) int32

//go:wasmimport ferrix squit
func rawSquit(s unsafe.Pointer, sl int32, r unsafe.Pointer, rl int32) int32

//go:wasmimport ferrix http_request
func rawHTTPRequest(p unsafe.Pointer, l int32) int32

//go:wasmimport ferrix bot_join
func rawBotJoin(c unsafe.Pointer, cl int32) int32

//go:wasmimport ferrix bot_part
func rawBotPart(c unsafe.Pointer, cl int32, r unsafe.Pointer, rl int32) int32

//go:wasmimport ferrix bot_say
func rawBotSay(p unsafe.Pointer, l int32) int32

//go:wasmimport ferrix bot_commands
func rawBotCommands(p unsafe.Pointer, l int32) int32

//go:wasmimport ferrix bot_workflow
func rawBotWorkflow(p unsafe.Pointer, l int32) int32
