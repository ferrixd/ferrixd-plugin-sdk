/// The raw `ferrix` imports, exactly as ferrixd declares them.
module ferrix.raw;

import ldc.attributes : llvmAttr;

extern (C) nothrow @nogc:

@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "log")
void ferrix_log(const(char)* p, int n);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "log_at")
void ferrix_log_at(int level, const(char)* p, int n);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "set_text")
void ferrix_set_text(const(char)* p, int n);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "set_reason")
void ferrix_set_reason(const(char)* p, int n);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "kv_set")
int ferrix_kv_set(const(char)* k, int kl, const(void)* v, int vl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "kv_get")
int ferrix_kv_get(const(char)* k, int kl, void* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "now_ms")
long ferrix_now_ms();
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "channel_members")
int ferrix_channel_members(const(char)* c, int cl, char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "user_info")
int ferrix_user_info(const(char)* n, int nl, char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "user_channels")
int ferrix_user_channels(const(char)* n, int nl, char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "channel_info")
int ferrix_channel_info(const(char)* c, int cl, char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "server_info")
int ferrix_server_info(char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "config_get")
int ferrix_config_get(const(char)* k, int kl, char* o, int cap);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "random_bytes")
int ferrix_random_bytes(void* o, int n);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "send_notice")
int ferrix_send_notice(const(char)* t, int tl, const(char)* p, int l);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "send_message")
int ferrix_send_message(const(char)* t, int tl, const(char)* p, int l);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "kick")
int ferrix_kick(const(char)* c, int cl, const(char)* n, int nl, const(char)* r, int rl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "set_mode")
int ferrix_set_mode(const(char)* c, int cl, const(char)* m, int ml);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "set_topic")
int ferrix_set_topic(const(char)* c, int cl, const(char)* t, int tl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "kline")
int ferrix_kline(const(char)* m, int ml, const(char)* r, int rl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "gline")
int ferrix_gline(const(char)* m, int ml, const(char)* r, int rl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "connect")
int ferrix_connect(const(char)* n, int nl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "squit")
int ferrix_squit(const(char)* s, int sl, const(char)* r, int rl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "http_request")
int ferrix_http_request(const(char)* p, int l);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "bot_join")
int ferrix_bot_join(const(char)* c, int cl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "bot_part")
int ferrix_bot_part(const(char)* c, int cl, const(char)* r, int rl);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "bot_say")
int ferrix_bot_say(const(char)* p, int l);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "bot_commands")
int ferrix_bot_commands(const(char)* p, int l);
@llvmAttr("wasm-import-module", "ferrix") @llvmAttr("wasm-import-name", "bot_workflow")
int ferrix_bot_workflow(const(char)* p, int l);
