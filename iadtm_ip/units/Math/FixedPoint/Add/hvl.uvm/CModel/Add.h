#ifndef ADD_H
#define ADD_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Unsigned add: overflow = carry out (sum < a). */
static inline uint32_t add_u32_unsigned(uint32_t a, uint32_t b, uint8_t *overflow) {
    uint32_t s = a + b;
    if (overflow) *overflow = (s < a); // carry-out
    return s;
}

/* Signed add (two's complement): overflow when signs of a,b equal and differ from result. */
static inline uint32_t add_u32_signed(uint32_t a, uint32_t b, uint8_t *overflow) {
    int32_t sa = (int32_t)a;
    int32_t sb = (int32_t)b;
    int32_t ss = sa + sb;
    if (overflow) *overflow = ((sa ^ sb) >= 0) && ((sa ^ ss) < 0);
    return (uint32_t)ss;
}

/* Optional struct-based API */
typedef struct {
    uint32_t sum;
    uint8_t overflow;
} add_result_t;

static inline add_result_t add_u32_unsigned_r(uint32_t a, uint32_t b) {
    add_result_t r;
    r.sum = a + b;
    r.overflow = (r.sum < a);
    return r;
}

static inline add_result_t add_u32_signed_r(uint32_t a, uint32_t b) {
    int32_t sa = (int32_t)a;
    int32_t sb = (int32_t)b;
    int32_t ss = sa + sb;
    add_result_t r;
    r.sum = (uint32_t)ss;
    r.overflow = ((sa ^ sb) >= 0) && ((sa ^ ss) < 0);
    return r;
}

/* DPI-callable packed results:
   return[31:0]  = sum
   return[32]    = overflow (signed ops) or carry (unsigned add), 0 for unsigned sub
*/
uint64_t SignedAdd_32(int32_t a, int32_t b);
uint64_t UnsignedAdd_32(uint32_t a, uint32_t b);
uint64_t SignedSub_32(int32_t a, int32_t b);
uint64_t UnsignedSub_32(uint32_t a, uint32_t b);

#ifdef __cplusplus
}
#endif

#endif /* ADD_H */



