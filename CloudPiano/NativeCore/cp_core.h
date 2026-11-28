#ifndef CP_CORE_H
#define CP_CORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- 1. OSS 加密保险库与 HMAC-SHA1 签名（无明文密钥暴露到 Swift） ---- */

int cp_oss_is_enabled(void);

/* 返回 1 表示成功，out_url / out_auth 写入完整 HTTPS URL 与 Authorization 头 */
int cp_oss_sign_request(
    const char* key,
    const char* gmt_date,
    char* out_url,
    size_t url_cap,
    char* out_auth,
    size_t auth_cap
);

/* ---- 2. 原生 QDP1 零分配曲谱解析 ---- */

typedef struct {
    int32_t keys;
    int32_t count;
    int32_t notes;
    int32_t total_ms;
    int64_t* t_us;      /* 相对起点微秒 */
    int64_t* hold_us;   /* 到下一批间隔微秒 */
    uint64_t* packs;    /* 每批最多 9 音，(pitch+1) << (7*slot) */
} CpScoreEvents;

/* 解析 QDP1 原始字节；调用方需用 cp_score_free() 释放 */
CpScoreEvents* cp_parse_qdp1(
    const uint8_t* raw,
    size_t len,
    float speed,
    int transpose,
    int multi_finger
);

void cp_score_free(CpScoreEvents* ev);

/* ---- 3. 高精度微秒级批次调度器（支持 <0.1ms 瞬间中断） ---- */

typedef struct CpSched CpSched;

/* idx >= 0 表示正常批次回调；idx == -1 表示曲目播放完毕 */
typedef void (*CpBatchCallback)(int32_t idx, uint64_t pack, int64_t hold_us, void* user_ctx);

CpSched* cp_sched_create(
    const int64_t* t_us,
    const uint64_t* packs,
    const int64_t* hold_us,
    int32_t count
);

int cp_sched_start_from(
    CpSched* s,
    CpBatchCallback cb,
    void* user_ctx,
    int64_t latency_us,
    int32_t start_idx
);

void cp_sched_stop(CpSched* s);
void cp_sched_free(CpSched* s);

#ifdef __cplusplus
}
#endif

#endif /* CP_CORE_H */
