// Author: Kyle D. Gilsdorf
#include "svdpi.h"
#include "stdio.h"
#include <stdint.h>

#include "add.h"

uint64_t signed_add_32(int32_t a, int32_t b) {
    // Local Variables                  //-----------------------------------------------
    uint8_t overflow;                   // Signed overflow indicator
    int64_t wide;                       // Wide temporary for exact sum
    int32_t sum32;                      // Truncated 32-bit result
    // Perform wide addition
    wide  = (int64_t)a + (int64_t)b;
    sum32 = (int32_t)wide;
    // Detect signed overflow: same sign inputs, different sign result
    overflow = ( ((a ^ b) & 0x80000000) == 0 ) && ( ((a ^ sum32) & 0x80000000) != 0 );
    // Pack: bit32 = overflow, bits[31:0] = result
    return ((uint64_t)overflow << 32) | (uint32_t)sum32;
}

uint64_t unsigned_add_32(uint32_t a, uint32_t b) {
    // Local Variables                  //-----------------------------------------------
    uint64_t wide = (uint64_t)a + (uint64_t)b;
    uint32_t sum32 = (uint32_t)wide;
    uint8_t carry = (wide >> 32) & 0x1;
    // Pack: bit32 = carry, bits[31:0] = result
    return ((uint64_t)carry << 32) | sum32;
}

uint64_t SignedSubtract_32(int32_t a, int32_t b) {
    // Local Variables                  //-----------------------------------------------
    uint8_t overflow;                   // Signed overflow indicator
    int64_t wide;                       // Wide temporary for exact sum
    int32_t sum32;                      // Truncated 32-bit result
    // Perform wide addition
    wide  = (int64_t)a - (int64_t)b;
    sum32 = (int32_t)wide;
    // Detect signed overflow: same sign inputs, different sign result
    overflow = ( ((a ^ b) & 0x80000000) != 0 ) && ( ((a ^ sum32) & 0x80000000) != 0 );
    // Pack: bit32 = overflow, bits[31:0] = result
    return ((uint64_t)overflow << 32) | (uint32_t)sum32;
}

uint64_t UnsignedSubtract_32(uint32_t a, uint32_t b) {
    // Local Variables                  //-----------------------------------------------
    uint64_t wide = (uint64_t)a - (uint64_t)b;
    uint32_t sum32 = (uint32_t)wide;
    uint8_t carry = (wide >> 32) & 0x1;
    // Pack: bit32 = carry, bits[31:0] = result
    return ((uint64_t)carry << 32) | sum32;
}
