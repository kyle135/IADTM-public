


uint32_t count_leading_ones_32(uint32_t a) {
    return __builtin_clz(~a);
}

uint32_t count_leading_zeros_32(uint32_t a) {

    return __builtin_clz(a);
}
