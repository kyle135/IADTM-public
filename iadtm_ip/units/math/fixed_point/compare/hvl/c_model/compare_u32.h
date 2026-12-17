/* Author: Kyle D. Gilsdorf */
#ifndef COMPARE_U32_H
#define COMPARE_U32_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint8_t lt;  // a < b
    uint8_t eq;  // a == b
    uint8_t gt;  // a > b
} cmp_flags_t;

/* Unsigned comparison of two uint32_t values */
static inline cmp_flags_t cmp_u32_unsigned(uint32_t a, uint32_t b) {
    cmp_flags_t r;
    r.lt = (a < b);
    r.eq = (a == b);
    r.gt = (a > b);
    return r;
}

/* Signed comparison (treat inputs as int32_t two's complement) */
static inline cmp_flags_t cmp_u32_signed(uint32_t a, uint32_t b) {
    int32_t sa = (int32_t)a;
    int32_t sb = (int32_t)b;
    cmp_flags_t r;
    r.lt = (sa < sb);
    r.eq = (sa == sb);
    r.gt = (sa > sb);
    return r;
}

/* Optional helpers returning -1,0,1 */
static inline int cmp3_u32_unsigned(uint32_t a, uint32_t b) {
    return (a > b) - (a < b);
}

static inline int cmp3_u32_signed(uint32_t a, uint32_t b) {
    int32_t sa = (int32_t)a;
    int32_t sb = (int32_t)b;
    return (sa > sb) - (sa < sb);
}

#ifdef __cplusplus
}
#endif

#endif /* COMPARE_U32_H */
