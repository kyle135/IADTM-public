// Author: Kyle D. Gilsdorf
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

// Declarations only: compare.c holds the definitions, so any number of C models can
// include this header and link together.

/* Unsigned comparison of two uint32_t values */
cmp_flags_t cmp_u32_unsigned(uint32_t a, uint32_t b);

/* Signed comparison (treat inputs as int32_t two's complement) */
cmp_flags_t cmp_u32_signed(uint32_t a, uint32_t b);

/* Optional helpers returning -1,0,1 */
int cmp3_u32_unsigned(uint32_t a, uint32_t b);
int cmp3_u32_signed(uint32_t a, uint32_t b);

#ifdef __cplusplus
}
#endif

#endif /* COMPARE_U32_H */
