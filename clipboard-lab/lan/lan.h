#pragma once
// LAN exchange v1: explicit two-party SAS confirmation, ephemeral keys, no background listener.
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
int ocp_lan_host(const uint8_t*,int);
int ocp_lan_scan(void);
int ocp_lan_connect(const char*,const uint8_t*,int);
int ocp_lan_state(void);
int ocp_lan_remaining(void);
int ocp_lan_selftest(void);
int ocp_lan_text(char*,int);
int ocp_lan_code(char*,int);
int ocp_lan_submit(const char*);
int ocp_lan_approve(void);
int ocp_lan_take(uint8_t*,int);
void ocp_lan_stop(void);
// A new, separate authenticated link after the user approves pairing.
int ocp_lan_trust(uint8_t*,int);
int ocp_live_start(const uint8_t*,int);
void ocp_live_stop(void);
int ocp_live_status(void);
int ocp_live_media_limit(void);
int ocp_live_receive_limit(void);
int ocp_live_selftest(void);
void ocp_live_pause(int);
int ocp_live_offer(const uint8_t*,int);
int ocp_live_take(uint8_t*,int);
// Platform crypto bridge. ECDH public keys: 65-byte uncompressed P256.
// Context is private ephemeral key. Returned shared secret: 32-byte big endian.
void* ocp_crypto_generate(uint8_t*);
int ocp_crypto_derive(void*,const uint8_t*,uint8_t*);
void ocp_crypto_free(void*);
int ocp_crypto_hash(const uint8_t*,int,uint8_t*);
int ocp_crypto_random(uint8_t*,int);
int ocp_crypto_box(int,const uint8_t*,const uint8_t*,int,uint8_t*,int);
#ifdef __cplusplus
}
#endif
