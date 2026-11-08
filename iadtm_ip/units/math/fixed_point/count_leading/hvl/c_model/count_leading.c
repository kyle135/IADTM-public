#include "svdpi.h"
#include "stdio.h"
#include "stdint.h"
#include "count_leading.h"

uint32_t count_leading_ones_32(uint32_t a) {
    return __builtin_clz(~a);
}

uint32_t count_leading_zeros_32(uint32_t a) {

    return __builtin_clz(a);
}
