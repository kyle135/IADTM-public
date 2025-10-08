


uint32_t CountLeadingOnes_32(uint32_t a) {
    return __builtin_clz(~a);
}

uint32_t CountLeadingZeros_32(uint32_t a) {

    return __builtin_clz(a);
}
