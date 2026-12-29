//go:build !tinygo.wasm

package ferrix

import "unsafe"

// Stand-ins so plugin logic can be unit-tested with the regular Go
// toolchain: queries find nothing, actions are accepted and dropped.

func rawLog(unsafe.Pointer, int32)                                                      {}
func rawLogAt(int32, unsafe.Pointer, int32)                                             {}
func rawSetText(unsafe.Pointer, int32)                                                  {}
func rawSetReason(unsafe.Pointer, int32)                                                {}
func rawKvSet(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                       { return 0 }
func rawKvGet(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                       { return -1 }
func rawNowMs() int64                                                                   { return 0 }
func rawChannelMembers(unsafe.Pointer, int32, unsafe.Pointer, int32) int32              { return -1 }
func rawUserInfo(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                    { return -1 }
func rawUserChannels(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                { return -1 }
func rawChannelInfo(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                 { return -1 }
func rawServerInfo(unsafe.Pointer, int32) int32                                         { return -1 }
func rawConfigGet(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                   { return -1 }
func rawRandomBytes(unsafe.Pointer, int32) int32                                        { return -1 }
func rawSendNotice(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                  { return 0 }
func rawSendMessage(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                 { return 0 }
func rawKick(unsafe.Pointer, int32, unsafe.Pointer, int32, unsafe.Pointer, int32) int32 { return 0 }
func rawSetMode(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                     { return 0 }
func rawSetTopic(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                    { return 0 }
func rawKline(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                       { return 0 }
func rawGline(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                       { return 0 }
func rawConnect(unsafe.Pointer, int32) int32                                            { return 0 }
func rawSquit(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                       { return 0 }
func rawHTTPRequest(unsafe.Pointer, int32) int32                                        { return -1 }
func rawBotJoin(unsafe.Pointer, int32) int32                                            { return 0 }
func rawBotPart(unsafe.Pointer, int32, unsafe.Pointer, int32) int32                     { return 0 }
func rawBotSay(unsafe.Pointer, int32) int32                                             { return 0 }
func rawBotCommands(unsafe.Pointer, int32) int32                                        { return 0 }
func rawBotWorkflow(unsafe.Pointer, int32) int32                                        { return 0 }
