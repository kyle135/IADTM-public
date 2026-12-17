// Author: Kyle D. Gilsdorf
#ifndef SHIFT_ROTATE_H
#define SHIFT_ROTATE_H

#include <stdint.h>

// Declarations only: shift_rotate.c holds the definitions, so any number of C models can
// include this header and link together. shift_direction 0 shifts left, 1 shifts right.
uint32_t LogicalShift_32(uint32_t a, uint8_t shift_direction, uint8_t shift_amount);
int32_t ArithmeticShift_32(int32_t a, uint8_t shift_direction, uint8_t shift_amount);
uint32_t CircularShift_32(uint32_t a, uint8_t shift_direction, uint8_t shift_amount);

#endif // SHIFT_ROTATE_H
