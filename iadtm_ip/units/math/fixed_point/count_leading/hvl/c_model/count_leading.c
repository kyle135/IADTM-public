// Author: Kyle D. Gilsdorf
#include "svdpi.h"
#include "stdio.h"
#include "stdint.h"
#include "count_leading.h"

// __builtin_clz(0) is undefined, so an all-ones input (for ones) and zero (for zeros),
// whose count is 32, are handled before it.
uint32_t count_leading_ones_32(uint32_t a) {
    return (a == 0xFFFFFFFFu) ? 32u : (uint32_t)__builtin_clz(~a);
}

uint32_t count_leading_zeros_32(uint32_t a) {
    return (a == 0u) ? 32u : (uint32_t)__builtin_clz(a);
}
