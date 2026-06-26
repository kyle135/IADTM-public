#include <stdint.h>

volatile uint32_t counter = 0;

int main(void) {
    // Minimal bare-metal loop to generate deterministic instructions.
    while (1) {
        counter++;
    }
    return 0;
}
