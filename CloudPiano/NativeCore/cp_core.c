// CloudPiano iOS Native Core (纯 C99/POSIX/Darwin 实现)
// 1. ChaCha20-Poly1305 + HKDF-SHA256 OSS 加密保险库与 HMAC-SHA1 签名（密钥仅存在于栈内存并立刻清零）
// 2. 原生 QDP1 极速曲谱解析器
// 3. 高精度微秒调度器（使用 CLOCK_MONOTONIC + pthread_cond_timedwait / 精细微旋，stop 瞬间唤醒）

#include "cp_core.h"
#include "native_crypto.h"
#include "native_vault_data.h"

#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* ==================== 1. OSS Vault & Signer ==================== */

static int open_oss_vault(uint8_t pt_out[sizeof(CP_OSS_CT)]) {
    uint8_t ikm[32];
    memcpy(ikm, CP_SEED_A, 16);
    memcpy(ikm + 16, CP_SEED_B, 16);

    uint8_t key[32];
    const char* info = "cp-hkdf-oss-aead-key-v2";
    cp_hkdf_sha256(CP_VAULT_SALT, 16, ikm, 32, (const uint8_t*)info, strlen(info), key, 32);
    cp_secure_memzero(ikm, sizeof(ikm));

    const char* aad = "com.db.cloudpiano:oss-vault-v2";
    int ok = cp_aead_chacha20_poly1305_open(
        key, CP_OSS_NONCE,
        (const uint8_t*)aad, strlen(aad),
        CP_OSS_CT, sizeof(CP_OSS_CT), CP_OSS_TAG, pt_out
    );
    cp_secure_memzero(key, sizeof(key));
    return ok;
}

static size_t url_encode_path(const char* src, char* dst, size_t cap) {
    static const char HEX[] = "0123456789ABCDEF";
    size_t pos = 0;
    for (const unsigned char* p = (const unsigned char*)src; *p; p++) {
        unsigned char c = *p;
        int safe = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                   (c >= '0' && c <= '9') || c == '-' || c == '_' ||
                   c == '.' || c == '~' || c == '/';
        if (safe) {
            if (pos + 1 >= cap) break;
            dst[pos++] = (char)c;
        } else {
            if (pos + 3 >= cap) break;
            dst[pos++] = '%';
            dst[pos++] = HEX[(c >> 4) & 0xF];
            dst[pos++] = HEX[c & 0xF];
        }
    }
    if (pos < cap) dst[pos] = '\0';
    return pos;
}

int cp_oss_is_enabled(void) {
    uint8_t pt[sizeof(CP_OSS_CT)];
    int ok = open_oss_vault(pt);
    int enabled = 0;
    if (ok) {
        const char* ep = (const char*)pt;
        const char* bkt = ep + strlen(ep) + 1;
        enabled = (bkt[0] != '\0');
    }
    cp_secure_memzero(pt, sizeof(pt));
    return enabled;
}

int cp_oss_sign_request(
    const char* key,
    const char* gmt_date,
    char* out_url,
    size_t url_cap,
    char* out_auth,
    size_t auth_cap
) {
    if (!key || !gmt_date || !out_url || url_cap < 16 || !out_auth || auth_cap < 16) return 0;

    uint8_t pt[sizeof(CP_OSS_CT)];
    if (!open_oss_vault(pt)) {
        cp_secure_memzero(pt, sizeof(pt));
        return 0;
    }

    const char* ep = (const char*)pt;
    const char* bkt = ep + strlen(ep) + 1;
    const char* ak = bkt + strlen(bkt) + 1;
    const char* sk = ak + strlen(ak) + 1;
    const char* prefix = sk + strlen(sk) + 1;

    char full_key[1024];
    snprintf(full_key, sizeof(full_key), "%s%s", prefix, key);

    char enc_key[2048];
    url_encode_path(full_key, enc_key, sizeof(enc_key));

    snprintf(out_url, url_cap, "https://%s.%s/%s", bkt, ep, enc_key);

    out_auth[0] = '\0';
    if (ak[0] != '\0' && sk[0] != '\0') {
        char to_sign[1536];
        int n = snprintf(to_sign, sizeof(to_sign), "GET\n\n\n%s\n/%s/%s", gmt_date, bkt, full_key);
        if (n > 0 && (size_t)n < sizeof(to_sign)) {
            uint8_t mac[20];
            cp_hmac_sha1((const uint8_t*)sk, strlen(sk), (const uint8_t*)to_sign, (size_t)n, mac);
            char b64[64];
            cp_base64_encode(mac, 20, b64, sizeof(b64));
            snprintf(out_auth, auth_cap, "OSS %s:%s", ak, b64);
            cp_secure_memzero(mac, sizeof(mac));
            cp_secure_memzero(b64, sizeof(b64));
        }
        cp_secure_memzero(to_sign, sizeof(to_sign));
    }

    cp_secure_memzero(pt, sizeof(pt));
    return 1;
}

/* ==================== 2. Native QDP1 Parser ==================== */

CpScoreEvents* cp_parse_qdp1(
    const uint8_t* raw,
    size_t len,
    float speed,
    int transpose,
    int multi_finger
) {
    if (!raw || len < 9) return NULL;
    if (raw[0] != 0x51 || raw[1] != 0x44 || raw[2] != 0x50 || raw[3] != 0x31) return NULL;

    int32_t keys = (int32_t)raw[4];
    uint32_t n_events = ((uint32_t)raw[5]) |
                        ((uint32_t)raw[6] << 8) |
                        ((uint32_t)raw[7] << 16) |
                        ((uint32_t)raw[8] << 24);
    if (n_events == 0 || n_events > 2000000U) return NULL;

    double sp = (speed > 0.0f) ? (double)speed : 1.0;
    int shift = transpose ? 12 : 0;

    size_t cap = (size_t)n_events + 16;
    int64_t* t_arr = (int64_t*)malloc(cap * sizeof(int64_t));
    uint64_t* p_arr = (uint64_t*)malloc(cap * sizeof(uint64_t));
    if (!t_arr || !p_arr) {
        free(t_arr);
        free(p_arr);
        return NULL;
    }

    size_t pos = 9;
    size_t out_cnt = 0;
    int64_t acc_ms = 0;
    int32_t total_notes = 0;

    for (uint32_t i = 0; i < n_events; i++) {
        if (pos >= len) {
            free(t_arr);
            free(p_arr);
            return NULL;
        }
        uint8_t cnt = raw[pos++];
        if (pos + cnt > len) {
            free(t_arr);
            free(p_arr);
            return NULL;
        }

        int notes[256];
        int valid_n = 0;
        for (uint8_t j = 0; j < cnt; j++) {
            int p = (int)raw[pos++] + shift;
            if (p < 0) p = 0;
            if (p > 87) p = 87;
            notes[valid_n++] = p;
        }
        total_notes += (int32_t)cnt;

        /* uvarint gapMs */
        uint64_t gap = 0;
        int sh = 0;
        while (pos < len) {
            uint8_t b = raw[pos++];
            gap |= (uint64_t)(b & 0x7F) << sh;
            if ((b & 0x80) == 0) break;
            sh += 7;
            if (sh > 63) break;
        }

        if (!multi_finger && valid_n > 1) {
            int max_p = notes[0];
            for (int j = 1; j < valid_n; j++) {
                if (notes[j] > max_p) max_p = notes[j];
            }
            notes[0] = max_p;
            valid_n = 1;
        } else if (valid_n > 1) {
            /* 插入排序 */
            for (int a = 1; a < valid_n; a++) {
                int key = notes[a];
                int b = a - 1;
                while (b >= 0 && notes[b] > key) {
                    notes[b + 1] = notes[b];
                    b--;
                }
                notes[b + 1] = key;
            }
        }

        int k = 0;
        while (k < valid_n) {
            if (out_cnt >= cap) {
                size_t ncap = cap * 2;
                int64_t* nt = (int64_t*)realloc(t_arr, ncap * sizeof(int64_t));
                uint64_t* np = (uint64_t*)realloc(p_arr, ncap * sizeof(uint64_t));
                if (!nt || !np) {
                    free(nt ? nt : t_arr);
                    free(np ? np : p_arr);
                    return NULL;
                }
                t_arr = nt;
                p_arr = np;
                cap = ncap;
            }
            uint64_t pack = 0;
            int slot = 0;
            while (slot < 9 && k < valid_n) {
                pack |= ((uint64_t)(notes[k] + 1)) << (slot * 7);
                slot++;
                k++;
            }
            t_arr[out_cnt] = (int64_t)((double)acc_ms * 1000.0 / sp);
            p_arr[out_cnt] = pack;
            out_cnt++;
        }
        acc_ms += (int64_t)gap;
    }

    if (out_cnt == 0) {
        free(t_arr);
        free(p_arr);
        return NULL;
    }

    int64_t* h_arr = (int64_t*)malloc(out_cnt * sizeof(int64_t));
    if (!h_arr) {
        free(t_arr);
        free(p_arr);
        return NULL;
    }
    for (size_t i = 0; i < out_cnt; i++) {
        if (i + 1 < out_cnt) {
            int64_t diff = t_arr[i + 1] - t_arr[i];
            h_arr[i] = (diff > 1000LL) ? diff : 1000LL;
        } else {
            h_arr[i] = 0;
        }
    }

    CpScoreEvents* ev = (CpScoreEvents*)calloc(1, sizeof(CpScoreEvents));
    if (!ev) {
        free(t_arr);
        free(p_arr);
        free(h_arr);
        return NULL;
    }
    ev->keys = keys;
    ev->count = (int32_t)out_cnt;
    ev->notes = total_notes;
    ev->total_ms = (int32_t)((double)acc_ms / sp);
    ev->t_us = t_arr;
    ev->hold_us = h_arr;
    ev->packs = p_arr;
    return ev;
}

void cp_score_free(CpScoreEvents* ev) {
    if (!ev) return;
    free(ev->t_us);
    free(ev->hold_us);
    free(ev->packs);
    free(ev);
}

/* ==================== 3. High-Precision Scheduler ==================== */

typedef struct {
    int64_t t_ns;
    int64_t h_us;
    uint64_t pack;
} CpEv;

struct CpSched {
    CpEv* ev;
    int32_t n;
    int32_t start_idx;
    volatile int stop;
    volatile int running;
    int th_valid;
    pthread_t th;
    pthread_mutex_t mtx;
    pthread_cond_t cv;
    int sync_init;
    CpBatchCallback cb;
    void* user_ctx;
    int64_t lat_ns;
};

static inline int64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

static void sleep_until(CpSched* s, int64_t target_ns) {
    while (!s->stop) {
        int64_t remain = target_ns - now_ns();
        if (remain <= 0) return;
        if (remain > 3000000LL) {
            /* 使用相对超时或绝对 REALTIME 等待，兼容 Darwin/iOS（Darwin 无 pthread_condattr_setclock） */
            int64_t wait_ns = remain - 2500000LL;
            struct timespec rt;
            clock_gettime(CLOCK_REALTIME, &rt);
            int64_t abs_ns = (int64_t)rt.tv_sec * 1000000000LL + rt.tv_nsec + wait_ns;
            struct timespec ts;
            ts.tv_sec = (time_t)(abs_ns / 1000000000LL);
            ts.tv_nsec = (long)(abs_ns % 1000000000LL);

            pthread_mutex_lock(&s->mtx);
            if (!s->stop) {
                pthread_cond_timedwait(&s->cv, &s->mtx, &ts);
            }
            pthread_mutex_unlock(&s->mtx);
        } else if (remain > 300000LL) {
            struct timespec ts;
            ts.tv_sec = 0;
            ts.tv_nsec = (long)(remain - 250000LL);
            nanosleep(&ts, NULL);
        } else {
#if defined(__aarch64__) || defined(__arm__)
            __asm__ __volatile__("yield");
#else
            sched_yield();
#endif
        }
    }
}

static void* sched_thread(void* arg) {
    CpSched* s = (CpSched*)arg;
    int32_t start = s->start_idx;
    if (start < 0) start = 0;
    if (start < s->n) {
        int64_t offset = s->ev[start].t_ns;
        int64_t base = now_ns() + s->lat_ns;
        for (int32_t i = start; i < s->n; i++) {
            if (s->stop) break;
            sleep_until(s, base + (s->ev[i].t_ns - offset));
            if (s->stop) break;
            if (s->cb) {
                s->cb(i, s->ev[i].pack, s->ev[i].h_us, s->user_ctx);
            }
        }
    }
    if (!s->stop && s->cb) {
        s->cb(-1, 0, 0, s->user_ctx);
    }
    s->running = 0;
    return NULL;
}

CpSched* cp_sched_create(
    const int64_t* t_us,
    const uint64_t* packs,
    const int64_t* hold_us,
    int32_t count
) {
    if (!t_us || !packs || count <= 0) return NULL;
    CpSched* s = (CpSched*)calloc(1, sizeof(CpSched));
    if (!s) return NULL;
    s->ev = (CpEv*)calloc((size_t)count, sizeof(CpEv));
    if (!s->ev) { free(s); return NULL; }
    s->n = count;
    for (int32_t i = 0; i < count; i++) {
        s->ev[i].t_ns = t_us[i] * 1000LL;
        s->ev[i].pack = packs[i];
        s->ev[i].h_us = hold_us ? hold_us[i] : 0;
    }
    pthread_mutex_init(&s->mtx, NULL);
    pthread_cond_init(&s->cv, NULL);
    s->sync_init = 1;
    return s;
}

int cp_sched_start_from(
    CpSched* s,
    CpBatchCallback cb,
    void* user_ctx,
    int64_t latency_us,
    int32_t start_idx
) {
    if (!s || !cb) return 0;
    cp_sched_stop(s);
    s->cb = cb;
    s->user_ctx = user_ctx;
    s->lat_ns = latency_us * 1000LL;
    s->start_idx = start_idx;
    s->stop = 0;
    s->running = 1;
    if (pthread_create(&s->th, NULL, sched_thread, s) == 0) {
        s->th_valid = 1;
        return 1;
    }
    s->running = 0;
    s->th_valid = 0;
    return 0;
}

void cp_sched_stop(CpSched* s) {
    if (!s) return;
    if (s->sync_init) {
        pthread_mutex_lock(&s->mtx);
        s->stop = 1;
        pthread_cond_broadcast(&s->cv);
        pthread_mutex_unlock(&s->mtx);
    } else {
        s->stop = 1;
    }
    if (s->th_valid) {
        pthread_join(s->th, NULL);
        s->th_valid = 0;
    }
    s->running = 0;
}

void cp_sched_free(CpSched* s) {
    if (!s) return;
    cp_sched_stop(s);
    if (s->sync_init) {
        pthread_cond_destroy(&s->cv);
        pthread_mutex_destroy(&s->mtx);
        s->sync_init = 0;
    }
    free(s->ev);
    free(s);
}
