#ifndef CLOUDP_NATIVE_CRYPTO_H
#define CLOUDP_NATIVE_CRYPTO_H

#include <stddef.h>
#include <stdint.h>

void cp_secure_memzero(void* ptr, size_t len);
int cp_consttime_eq(const uint8_t* a, const uint8_t* b, size_t len);

/* SHA-256 & HMAC-SHA256 & HKDF-SHA256 (RFC 5869) */
void cp_sha256(const uint8_t* data, size_t len, uint8_t out[32]);
void cp_hmac_sha256(const uint8_t* key, size_t key_len,
                    const uint8_t* data, size_t data_len,
                    uint8_t out[32]);
void cp_hkdf_sha256(const uint8_t* salt, size_t salt_len,
                    const uint8_t* ikm, size_t ikm_len,
                    const uint8_t* info, size_t info_len,
                    uint8_t* okm, size_t okm_len);

/* RFC 8439 ChaCha20-Poly1305 AEAD */
int cp_aead_chacha20_poly1305_open(
    const uint8_t key[32],
    const uint8_t nonce[12],
    const uint8_t* aad, size_t aad_len,
    const uint8_t* ct, size_t ct_len,
    const uint8_t tag[16],
    uint8_t* pt_out
);

/* SHA-1 & HMAC-SHA1 & Base64 (for Aliyun OSS V1 Authorization inside Native) */
void cp_hmac_sha1(const uint8_t* key, size_t key_len,
                  const uint8_t* data, size_t data_len,
                  uint8_t out[20]);
size_t cp_base64_encode(const uint8_t* in, size_t in_len, char* out, size_t out_cap);

#endif
