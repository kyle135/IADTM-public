#ifndef COUNT_LEADING_H
#define COUNT_LEADING_H

#include <stdint.h>

// Declarations only: count_leading.c holds the definitions, so any number of C models
// can include this header and link together.
uint32_t count_leading_ones_32(uint32_t a);
uint32_t count_leading_zeros_32(uint32_t a);

#endif // COUNT_LEADING_H
