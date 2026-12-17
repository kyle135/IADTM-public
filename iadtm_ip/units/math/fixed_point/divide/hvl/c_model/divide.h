// Author: Kyle D. Gilsdorf
#ifndef DIVIDE_H
#define DIVIDE_H

#include <stdint.h>

// Declarations only: divide.c holds the definitions, so any number of C models can
// include this header and link together.
int64_t SignedDivide_32(int32_t a, int32_t b);
uint64_t UnsignedDivide_32(uint32_t a, uint32_t b);
int64_t SignedDivide_64(int64_t a, int64_t b);
int64_t UnsignedDivide_64(uint64_t a, uint64_t b);

#endif // DIVIDE_H
