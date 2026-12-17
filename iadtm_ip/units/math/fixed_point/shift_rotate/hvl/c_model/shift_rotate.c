// Author: Kyle D. Gilsdorf
#include "svdpi.h"
#include <stdio.h>
#include <stdint.h>
#include "shift_rotate.h"

uint32_t LogicalShift_32(uint32_t a, uint8_t shift_direction, uint8_t shift_amount) {
    uint32_t result;
    result = (shift_direction == 0) ? (a << shift_amount) : (a >> shift_amount);
    return result;
}

int32_t ArithmeticShift_32(int32_t a, uint8_t shift_direction, uint8_t shift_amount) {
    int32_t result;
    result = (shift_direction == 0) ? (a << shift_amount) : (a >> shift_amount);
    return result;
}

uint32_t CircularShift_32(uint32_t a, uint8_t shift_direction, uint8_t shift_amount) {
    uint32_t result;
    result = (shift_direction == 0) ? ((a << shift_amount) | (a >> (32 - shift_amount))) : ((a >> shift_amount) | (a << (32 - shift_amount)));
    return result;
}
