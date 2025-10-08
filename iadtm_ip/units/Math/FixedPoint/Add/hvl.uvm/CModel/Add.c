#include "svdpi.h"
#include "stdio.h"

#include "Add.h"

uint64_t SignedAdd_32(int32_t a, int32_t b) {
    int32_t s = a + b;
    uint8_t ov = ((a ^ b) >= 0) && ((a ^ s) < 0);
    return ((uint64_t)ov << 32) | (uint32_t)s;
}

uint64_t UnsignedAdd_32(uint32_t a, uint32_t b) {
    uint32_t s = a + b;
    uint8_t carry = (s < a);
    return ((uint64_t)carry << 32) | s;
}

uint64_t SignedSub_32(int32_t a, int32_t b) {
    int32_t s = a - b;
    uint8_t ov = (((a ^ b) & (a ^ s)) & 0x80000000) != 0;
    return ((uint64_t)ov << 32) | (uint32_t)s;
}

uint64_t UnsignedSub_32(uint32_t a, uint32_t b) {
    uint32_t s = a - b;
    return ((uint64_t)0 << 32) | s; // no overflow flag for unsigned subtract
}