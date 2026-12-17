// Author: Kyle D. Gilsdorf
#include "svdpi.h"
#include "stdio.h"
#include "stdint.h"
#include "divide.h"

int64_t SignedDivide_32(int32_t a, int32_t b) {
    int64_t result = (int64_t)a / (int64_t)b;
    return result;
}

uint64_t UnsignedDivide_32(uint32_t a, uint32_t b) {
    uint64_t result = (uint64_t)a / (uint64_t)b;
    return result;
}
int64_t SignedDivide_64(int64_t a, int64_t b) {
    int64_t result = a / b;
    return result;
}

int64_t UnsignedDivide_64(uint64_t a, uint64_t b) {
    uint64_t result = a / b;
    return result;
}
