// Author: Kyle D. Gilsdorf
#ifndef ADD_H
    #define ADD_H

#include <stdint.h>

// Declarations only: add.c holds the definitions, so any number of C models can include
// this header and link together. Each returns the result in bits [31:0] and the signed
// overflow (signed_*) or carry/borrow (unsigned_*) in bit 32.
uint64_t signed_add_32(int32_t a, int32_t b);
uint64_t unsigned_add_32(uint32_t a, uint32_t b);
uint64_t SignedSubtract_32(int32_t a, int32_t b);
uint64_t UnsignedSubtract_32(uint32_t a, uint32_t b);

#endif // ADD_H
