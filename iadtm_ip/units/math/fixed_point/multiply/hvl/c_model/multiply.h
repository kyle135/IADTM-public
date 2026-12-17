// Author: Kyle D. Gilsdorf
#ifndef MULTIPLY_H
#define MULTIPLY_H

#include <stdint.h>

// Declarations only: multiply.c holds the definitions, so any number of C models can
// include this header and link together.
int64_t signed_multiply_32(int32_t a, int32_t b);
uint64_t unsigned_multiply_32(uint32_t a, uint32_t b);

#endif // MULTIPLY_H
