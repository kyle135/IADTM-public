// Author: Kyle D. Gilsdorf
#include "svdpi.h"
#include "stdio.h"
#include "multiply.h"

int64_t signed_multiply_32(int32_t a, int32_t b) {
    int64_t result = (int64_t)a * (int64_t)b;
    return result;
}

uint64_t unsigned_multiply_32(uint32_t a, uint32_t b) {
    uint64_t result = (uint64_t)a * (uint64_t)b;
    return result;
}
