// Pure C11 modern cryptographic primitives:
// - FIPS 180-4 SHA-256 / RFC 2104 HMAC-SHA256 / RFC 5869 HKDF-SHA256
// - RFC 8439 ChaCha20-Poly1305 AEAD (authenticated decryption)
// - FIPS 180-4 SHA-1 / HMAC-SHA1 + Base64 (for native OSS V1 signing)
#include "native_crypto.h"
#include <string.h>

void cp_secure_memzero(void* ptr, size_t len) {
    volatile uint8_t* p = (volatile uint8_t*)ptr;
    while (len--) *p++ = 0;
}

int cp_consttime_eq(const uint8_t* a, const uint8_t* b, size_t len) {
    uint8_t diff = 0;
    for (size_t i = 0; i < len; i++) diff |= (uint8_t)(a[i] ^ b[i]);
    return diff == 0;
}

static inline uint32_t load32_le(const uint8_t* p) {
    return ((uint32_t)p[0]) | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline void store32_le(uint8_t* p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static inline uint32_t load32_be(const uint8_t* p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | ((uint32_t)p[3]);
}

static inline void store32_be(uint8_t* p, uint32_t v) {
    p[0] = (uint8_t)((v >> 24) & 0xFF);
    p[1] = (uint8_t)((v >> 16) & 0xFF);
    p[2] = (uint8_t)((v >> 8) & 0xFF);
    p[3] = (uint8_t)(v & 0xFF);
}

static inline uint32_t rotl32(uint32_t x, int n) { return (x << n) | (x >> (32 - n)); }
static inline uint32_t rotr32(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

/* ======================== SHA-256 ======================== */

static const uint32_t K256[64] = {
    0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
    0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
    0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
    0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
    0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
    0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
    0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
    0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffaU,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
};

typedef struct {
    uint32_t s[8];
    uint64_t bits;
    uint8_t buf[64];
    size_t idx;
} Sha256Ctx;

static void sha256_compress(Sha256Ctx* c, const uint8_t block[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) w[i] = load32_be(block + i * 4);
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a = c->s[0], b = c->s[1], d0 = c->s[2], d = c->s[3];
    uint32_t e = c->s[4], f = c->s[5], g = c->s[6], h = c->s[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + K256[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & d0) ^ (b & d0);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = d0; d0 = b; b = a; a = t1 + t2;
    }
    c->s[0] += a; c->s[1] += b; c->s[2] += d0; c->s[3] += d;
    c->s[4] += e; c->s[5] += f; c->s[6] += g;  c->s[7] += h;
}

static void sha256_init(Sha256Ctx* c) {
    c->s[0]=0x6a09e667u; c->s[1]=0xbb67ae85u; c->s[2]=0x3c6ef372u; c->s[3]=0xa54ff53au;
    c->s[4]=0x510e527fu; c->s[5]=0x9b05688cu; c->s[6]=0x1f83d9abu; c->s[7]=0x5be0cd19u;
    c->bits = 0; c->idx = 0;
}

static void sha256_update(Sha256Ctx* c, const uint8_t* data, size_t len) {
    c->bits += (uint64_t)len * 8ULL;
    while (len > 0) {
        size_t take = 64 - c->idx;
        if (take > len) take = len;
        memcpy(c->buf + c->idx, data, take);
        c->idx += take; data += take; len -= take;
        if (c->idx == 64) { sha256_compress(c, c->buf); c->idx = 0; }
    }
}

static void sha256_final(Sha256Ctx* c, uint8_t out[32]) {
    c->buf[c->idx++] = 0x80;
    if (c->idx > 56) {
        memset(c->buf + c->idx, 0, 64 - c->idx);
        sha256_compress(c, c->buf);
        c->idx = 0;
    }
    memset(c->buf + c->idx, 0, 56 - c->idx);
    for (int i = 0; i < 8; i++) c->buf[56 + i] = (uint8_t)((c->bits >> (56 - i * 8)) & 0xFF);
    sha256_compress(c, c->buf);
    for (int i = 0; i < 8; i++) store32_be(out + i * 4, c->s[i]);
    cp_secure_memzero(c, sizeof(*c));
}

void cp_sha256(const uint8_t* data, size_t len, uint8_t out[32]) {
    Sha256Ctx c;
    sha256_init(&c);
    sha256_update(&c, data, len);
    sha256_final(&c, out);
}

void cp_hmac_sha256(const uint8_t* key, size_t key_len,
                    const uint8_t* data, size_t data_len,
                    uint8_t out[32]) {
    uint8_t k[64];
    memset(k, 0, sizeof(k));
    if (key_len > 64) cp_sha256(key, key_len, k);
    else if (key_len > 0) memcpy(k, key, key_len);

    uint8_t ipad[64], opad[64];
    for (int i = 0; i < 64; i++) { ipad[i] = k[i] ^ 0x36; opad[i] = k[i] ^ 0x5c; }

    uint8_t inner[32];
    Sha256Ctx c;
    sha256_init(&c);
    sha256_update(&c, ipad, 64);
    if (data && data_len > 0) sha256_update(&c, data, data_len);
    sha256_final(&c, inner);

    sha256_init(&c);
    sha256_update(&c, opad, 64);
    sha256_update(&c, inner, 32);
    sha256_final(&c, out);

    cp_secure_memzero(k, sizeof(k));
    cp_secure_memzero(ipad, sizeof(ipad));
    cp_secure_memzero(opad, sizeof(opad));
    cp_secure_memzero(inner, sizeof(inner));
}

void cp_hkdf_sha256(const uint8_t* salt, size_t salt_len,
                    const uint8_t* ikm, size_t ikm_len,
                    const uint8_t* info, size_t info_len,
                    uint8_t* okm, size_t okm_len) {
    uint8_t zero_salt[32] = {0};
    uint8_t prk[32];
    cp_hmac_sha256(salt && salt_len ? salt : zero_salt,
                   salt && salt_len ? salt_len : 32,
                   ikm, ikm_len, prk);

    uint8_t t[32];
    size_t t_len = 0;
    size_t pos = 0;
    uint8_t counter = 1;
    while (pos < okm_len) {
        uint8_t msg[32 + 256 + 1];
        size_t mlen = 0;
        if (t_len > 0) { memcpy(msg, t, t_len); mlen += t_len; }
        size_t il = info_len > 256 ? 256 : info_len;
        if (info && il > 0) { memcpy(msg + mlen, info, il); mlen += il; }
        msg[mlen++] = counter++;
        cp_hmac_sha256(prk, 32, msg, mlen, t);
        t_len = 32;
        size_t copy = okm_len - pos;
        if (copy > 32) copy = 32;
        memcpy(okm + pos, t, copy);
        pos += copy;
        cp_secure_memzero(msg, sizeof(msg));
    }
    cp_secure_memzero(prk, sizeof(prk));
    cp_secure_memzero(t, sizeof(t));
}

/* ======================== RFC 8439 ChaCha20 ======================== */

#define QR(a, b, c, d) do { \
    a += b; d ^= a; d = rotl32(d, 16); \
    c += d; b ^= c; b = rotl32(b, 12); \
    a += b; d ^= a; d = rotl32(d, 8);  \
    c += d; b ^= c; b = rotl32(b, 7);  \
} while (0)

static void chacha20_block(const uint8_t key[32], uint32_t counter, const uint8_t nonce[12], uint8_t out[64]) {
    uint32_t st[16] = {
        0x61707865u, 0x3320646eu, 0x79622d32u, 0x6b206574u,
        load32_le(key + 0),  load32_le(key + 4),  load32_le(key + 8),  load32_le(key + 12),
        load32_le(key + 16), load32_le(key + 20), load32_le(key + 24), load32_le(key + 28),
        counter,
        load32_le(nonce + 0), load32_le(nonce + 4), load32_le(nonce + 8)
    };
    uint32_t x[16];
    memcpy(x, st, sizeof(x));
    for (int i = 0; i < 10; i++) {
        QR(x[0], x[4], x[8],  x[12]);
        QR(x[1], x[5], x[9],  x[13]);
        QR(x[2], x[6], x[10], x[14]);
        QR(x[3], x[7], x[11], x[15]);
        QR(x[0], x[5], x[10], x[15]);
        QR(x[1], x[6], x[11], x[12]);
        QR(x[2], x[7], x[8],  x[13]);
        QR(x[3], x[4], x[9],  x[14]);
    }
    for (int i = 0; i < 16; i++) store32_le(out + i * 4, x[i] + st[i]);
    cp_secure_memzero(st, sizeof(st));
    cp_secure_memzero(x, sizeof(x));
}

static void chacha20_xor(const uint8_t key[32], uint32_t counter, const uint8_t nonce[12],
                         const uint8_t* in, uint8_t* out, size_t len) {
    uint8_t ks[64];
    size_t pos = 0;
    while (pos < len) {
        chacha20_block(key, counter++, nonce, ks);
        size_t take = len - pos;
        if (take > 64) take = 64;
        for (size_t i = 0; i < take; i++) out[pos + i] = (uint8_t)(in[pos + i] ^ ks[i]);
        pos += take;
    }
    cp_secure_memzero(ks, sizeof(ks));
}

/* ======================== RFC 8439 Poly1305 ======================== */

typedef struct {
    uint32_t r[5];
    uint32_t h[5];
    uint32_t pad[4];
    uint8_t buf[16];
    size_t leftover;
} Poly1305Ctx;

static void poly1305_init(Poly1305Ctx* st, const uint8_t key[32]) {
    st->r[0] = (load32_le(key + 0)) & 0x3ffffffu;
    st->r[1] = (load32_le(key + 3) >> 2) & 0x3ffff03u;
    st->r[2] = (load32_le(key + 6) >> 4) & 0x3ffc0ffu;
    st->r[3] = (load32_le(key + 9) >> 6) & 0x3f03fffu;
    st->r[4] = (load32_le(key + 12) >> 8) & 0x00fffffu;
    st->h[0] = st->h[1] = st->h[2] = st->h[3] = st->h[4] = 0;
    st->pad[0] = load32_le(key + 16);
    st->pad[1] = load32_le(key + 20);
    st->pad[2] = load32_le(key + 24);
    st->pad[3] = load32_le(key + 28);
    st->leftover = 0;
}

static void poly1305_blocks(Poly1305Ctx* st, const uint8_t* m, size_t bytes, int is_final) {
    uint32_t hibit = is_final ? 0u : (1u << 24);
    uint32_t r0 = st->r[0], r1 = st->r[1], r2 = st->r[2], r3 = st->r[3], r4 = st->r[4];
    uint32_t s1 = r1 * 5, s2 = r2 * 5, s3 = r3 * 5, s4 = r4 * 5;
    uint32_t h0 = st->h[0], h1 = st->h[1], h2 = st->h[2], h3 = st->h[3], h4 = st->h[4];

    while (bytes >= 16) {
        h0 += (load32_le(m + 0)) & 0x3ffffffu;
        h1 += (load32_le(m + 3) >> 2) & 0x3ffffffu;
        h2 += (load32_le(m + 6) >> 4) & 0x3ffffffu;
        h3 += (load32_le(m + 9) >> 6) & 0x3ffffffu;
        h4 += (load32_le(m + 12) >> 8) | hibit;

        uint64_t d0 = (uint64_t)h0*r0 + (uint64_t)h1*s4 + (uint64_t)h2*s3 + (uint64_t)h3*s2 + (uint64_t)h4*s1;
        uint64_t d1 = (uint64_t)h0*r1 + (uint64_t)h1*r0 + (uint64_t)h2*s4 + (uint64_t)h3*s3 + (uint64_t)h4*s2;
        uint64_t d2 = (uint64_t)h0*r2 + (uint64_t)h1*r1 + (uint64_t)h2*r0 + (uint64_t)h3*s4 + (uint64_t)h4*s3;
        uint64_t d3 = (uint64_t)h0*r3 + (uint64_t)h1*r2 + (uint64_t)h2*r1 + (uint64_t)h3*r0 + (uint64_t)h4*s4;
        uint64_t d4 = (uint64_t)h0*r4 + (uint64_t)h1*r3 + (uint64_t)h2*r2 + (uint64_t)h3*r1 + (uint64_t)h4*r0;

        uint32_t c;
        c = (uint32_t)(d0 >> 26); h0 = (uint32_t)d0 & 0x3ffffffu;
        d1 += c; c = (uint32_t)(d1 >> 26); h1 = (uint32_t)d1 & 0x3ffffffu;
        d2 += c; c = (uint32_t)(d2 >> 26); h2 = (uint32_t)d2 & 0x3ffffffu;
        d3 += c; c = (uint32_t)(d3 >> 26); h3 = (uint32_t)d3 & 0x3ffffffu;
        d4 += c; c = (uint32_t)(d4 >> 26); h4 = (uint32_t)d4 & 0x3ffffffu;
        h0 += c * 5; c = h0 >> 26; h0 &= 0x3ffffffu;
        h1 += c;

        m += 16;
        bytes -= 16;
    }
    st->h[0] = h0; st->h[1] = h1; st->h[2] = h2; st->h[3] = h3; st->h[4] = h4;
}

static void poly1305_update(Poly1305Ctx* st, const uint8_t* m, size_t bytes) {
    if (st->leftover) {
        size_t want = 16 - st->leftover;
        if (want > bytes) want = bytes;
        memcpy(st->buf + st->leftover, m, want);
        bytes -= want; m += want; st->leftover += want;
        if (st->leftover < 16) return;
        poly1305_blocks(st, st->buf, 16, 0);
        st->leftover = 0;
    }
    if (bytes >= 16) {
        size_t want = bytes & ~((size_t)15);
        poly1305_blocks(st, m, want, 0);
        m += want; bytes -= want;
    }
    if (bytes) {
        memcpy(st->buf + st->leftover, m, bytes);
        st->leftover += bytes;
    }
}

static void poly1305_finish(Poly1305Ctx* st, uint8_t mac[16]) {
    if (st->leftover) {
        st->buf[st->leftover++] = 1;
        while (st->leftover < 16) st->buf[st->leftover++] = 0;
        poly1305_blocks(st, st->buf, 16, 1);
    }
    uint32_t h0 = st->h[0], h1 = st->h[1], h2 = st->h[2], h3 = st->h[3], h4 = st->h[4];
    uint32_t c;
    c = h1 >> 26; h1 &= 0x3ffffffu;
    h2 += c; c = h2 >> 26; h2 &= 0x3ffffffu;
    h3 += c; c = h3 >> 26; h3 &= 0x3ffffffu;
    h4 += c; c = h4 >> 26; h4 &= 0x3ffffffu;
    h0 += c * 5; c = h0 >> 26; h0 &= 0x3ffffffu;
    h1 += c;

    uint32_t g0 = h0 + 5; c = g0 >> 26; g0 &= 0x3ffffffu;
    uint32_t g1 = h1 + c; c = g1 >> 26; g1 &= 0x3ffffffu;
    uint32_t g2 = h2 + c; c = g2 >> 26; g2 &= 0x3ffffffu;
    uint32_t g3 = h3 + c; c = g3 >> 26; g3 &= 0x3ffffffu;
    uint32_t g4 = h4 + c - (1u << 26);

    uint32_t mask = (g4 >> 31) - 1u;
    g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask; g4 &= mask;
    mask = ~mask;
    h0 = (h0 & mask) | g0; h1 = (h1 & mask) | g1;
    h2 = (h2 & mask) | g2; h3 = (h3 & mask) | g3; h4 = (h4 & mask) | g4;

    h0 = (h0) | (h1 << 26);
    h1 = (h1 >> 6) | (h2 << 20);
    h2 = (h2 >> 12) | (h3 << 14);
    h3 = (h3 >> 18) | (h4 << 8);

    uint64_t f;
    f = (uint64_t)h0 + st->pad[0]; h0 = (uint32_t)f;
    f = (uint64_t)h1 + st->pad[1] + (f >> 32); h1 = (uint32_t)f;
    f = (uint64_t)h2 + st->pad[2] + (f >> 32); h2 = (uint32_t)f;
    f = (uint64_t)h3 + st->pad[3] + (f >> 32); h3 = (uint32_t)f;

    store32_le(mac + 0, h0);
    store32_le(mac + 4, h1);
    store32_le(mac + 8, h2);
    store32_le(mac + 12, h3);
    cp_secure_memzero(st, sizeof(*st));
}

int cp_aead_chacha20_poly1305_open(
    const uint8_t key[32],
    const uint8_t nonce[12],
    const uint8_t* aad, size_t aad_len,
    const uint8_t* ct, size_t ct_len,
    const uint8_t tag[16],
    uint8_t* pt_out
) {
    uint8_t otk_block[64];
    chacha20_block(key, 0, nonce, otk_block);

    Poly1305Ctx p;
    poly1305_init(&p, otk_block);
    cp_secure_memzero(otk_block, sizeof(otk_block));

    uint8_t zeros[16] = {0};
    if (aad && aad_len > 0) {
        poly1305_update(&p, aad, aad_len);
        size_t pad = (16 - (aad_len % 16)) % 16;
        if (pad) poly1305_update(&p, zeros, pad);
    }
    if (ct && ct_len > 0) {
        poly1305_update(&p, ct, ct_len);
        size_t pad = (16 - (ct_len % 16)) % 16;
        if (pad) poly1305_update(&p, zeros, pad);
    }
    uint8_t lens[16];
    uint64_t al = (uint64_t)aad_len;
    uint64_t cl = (uint64_t)ct_len;
    for (int i = 0; i < 8; i++) {
        lens[i] = (uint8_t)((al >> (i * 8)) & 0xFF);
        lens[8 + i] = (uint8_t)((cl >> (i * 8)) & 0xFF);
    }
    poly1305_update(&p, lens, 16);

    uint8_t calc_tag[16];
    poly1305_finish(&p, calc_tag);
    int ok = cp_consttime_eq(calc_tag, tag, 16);
    cp_secure_memzero(calc_tag, sizeof(calc_tag));
    if (!ok) return 0;

    if (ct_len > 0 && pt_out) {
        chacha20_xor(key, 1, nonce, ct, pt_out, ct_len);
    }
    return 1;
}

/* ======================== SHA-1 & HMAC-SHA1 & Base64 ======================== */

typedef struct {
    uint32_t s[5];
    uint64_t bits;
    uint8_t buf[64];
    size_t idx;
} Sha1Ctx;

static void sha1_compress(Sha1Ctx* c, const uint8_t block[64]) {
    uint32_t w[80];
    for (int i = 0; i < 16; i++) w[i] = load32_be(block + i * 4);
    for (int i = 16; i < 80; i++) w[i] = rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);

    uint32_t a = c->s[0], b = c->s[1], d0 = c->s[2], d = c->s[3], e = c->s[4];
    for (int i = 0; i < 80; i++) {
        uint32_t f, k;
        if (i < 20) { f = (b & d0) | ((~b) & d); k = 0x5A827999u; }
        else if (i < 40) { f = b ^ d0 ^ d; k = 0x6ED9EBA1u; }
        else if (i < 60) { f = (b & d0) | (b & d) | (d0 & d); k = 0x8F1BBCDCu; }
        else { f = b ^ d0 ^ d; k = 0xCA62C1D6u; }
        uint32_t t = rotl32(a, 5) + f + e + k + w[i];
        e = d; d = d0; d0 = rotl32(b, 30); b = a; a = t;
    }
    c->s[0] += a; c->s[1] += b; c->s[2] += d0; c->s[3] += d; c->s[4] += e;
}

static void sha1_init(Sha1Ctx* c) {
    c->s[0]=0x67452301u; c->s[1]=0xEFCDAB89u; c->s[2]=0x98BADCFEu; c->s[3]=0x10325476u; c->s[4]=0xC3D2E1F0u;
    c->bits = 0; c->idx = 0;
}

static void sha1_update(Sha1Ctx* c, const uint8_t* data, size_t len) {
    c->bits += (uint64_t)len * 8ULL;
    while (len > 0) {
        size_t take = 64 - c->idx;
        if (take > len) take = len;
        memcpy(c->buf + c->idx, data, take);
        c->idx += take; data += take; len -= take;
        if (c->idx == 64) { sha1_compress(c, c->buf); c->idx = 0; }
    }
}

static void sha1_final(Sha1Ctx* c, uint8_t out[20]) {
    c->buf[c->idx++] = 0x80;
    if (c->idx > 56) {
        memset(c->buf + c->idx, 0, 64 - c->idx);
        sha1_compress(c, c->buf);
        c->idx = 0;
    }
    memset(c->buf + c->idx, 0, 56 - c->idx);
    for (int i = 0; i < 8; i++) c->buf[56 + i] = (uint8_t)((c->bits >> (56 - i * 8)) & 0xFF);
    sha1_compress(c, c->buf);
    for (int i = 0; i < 5; i++) store32_be(out + i * 4, c->s[i]);
    cp_secure_memzero(c, sizeof(*c));
}

void cp_hmac_sha1(const uint8_t* key, size_t key_len,
                  const uint8_t* data, size_t data_len,
                  uint8_t out[20]) {
    uint8_t k[64];
    memset(k, 0, sizeof(k));
    if (key_len > 64) {
        Sha1Ctx sc; sha1_init(&sc); sha1_update(&sc, key, key_len); sha1_final(&sc, k);
    } else if (key_len > 0) {
        memcpy(k, key, key_len);
    }
    uint8_t ipad[64], opad[64];
    for (int i = 0; i < 64; i++) { ipad[i] = k[i] ^ 0x36; opad[i] = k[i] ^ 0x5c; }

    uint8_t inner[20];
    Sha1Ctx c;
    sha1_init(&c); sha1_update(&c, ipad, 64);
    if (data && data_len > 0) sha1_update(&c, data, data_len);
    sha1_final(&c, inner);

    sha1_init(&c); sha1_update(&c, opad, 64); sha1_update(&c, inner, 20);
    sha1_final(&c, out);

    cp_secure_memzero(k, sizeof(k));
    cp_secure_memzero(ipad, sizeof(ipad));
    cp_secure_memzero(opad, sizeof(opad));
    cp_secure_memzero(inner, sizeof(inner));
}

size_t cp_base64_encode(const uint8_t* in, size_t in_len, char* out, size_t out_cap) {
    static const char T[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t pos = 0;
    for (size_t i = 0; i < in_len; i += 3) {
        if (pos + 4 >= out_cap) break;
        uint32_t v = ((uint32_t)in[i]) << 16;
        if (i + 1 < in_len) v |= ((uint32_t)in[i + 1]) << 8;
        if (i + 2 < in_len) v |= (uint32_t)in[i + 2];
        out[pos++] = T[(v >> 18) & 0x3F];
        out[pos++] = T[(v >> 12) & 0x3F];
        out[pos++] = (i + 1 < in_len) ? T[(v >> 6) & 0x3F] : '=';
        out[pos++] = (i + 2 < in_len) ? T[v & 0x3F] : '=';
    }
    if (pos < out_cap) out[pos] = '\0';
    return pos;
}
