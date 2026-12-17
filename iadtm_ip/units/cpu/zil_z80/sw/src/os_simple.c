// Author: Kyle D. Gilsdorf
/**
 * Simple Z80 Operating System Skeleton
 * Demonstrates I/O peripheral and memory access
 * Minimal version - just I/O writes then HALT
 */

#include <stdint.h>

//=== I/O Port Definitions ===
#define GPIO_PORT_A    0x04
#define GPIO_PORT_B    0x05
#define SYS_STATUS     0x10

//=== I/O Access Functions ===
void io_write_port(uint16_t port, uint8_t value) {
    volatile uint8_t *port_addr = (volatile uint8_t *)port;
    *port_addr = value;
}

uint8_t io_read_port(uint16_t port) {
    volatile uint8_t *port_addr = (volatile uint8_t *)port;
    return *port_addr;
}

//=== Main OS Entry Point ===
int main(void) {
    // Signal OS startup
    io_write_port(GPIO_PORT_A, 0x01);
    
    // Small delay
    uint8_t i = 0;
    while (i < 50) { i++; }
    
    // Test 1: Simple memory write/read
    volatile uint8_t *mem_test = (volatile uint8_t *)0x1000;
    *mem_test = 0x55;
    
    if (*mem_test == 0x55) {
        io_write_port(GPIO_PORT_A, 0x55);  // Pass
    } else {
        io_write_port(GPIO_PORT_A, 0xEE);  // Fail
    }
    
    // Test 2: I/O writes
    for (i = 0; i < 4; i++) {
        io_write_port(GPIO_PORT_A, i);
        io_write_port(GPIO_PORT_B, 0xFF - i);
    }
    
    // Test 3: Final signal
    io_write_port(GPIO_PORT_A, 0xCC);
    
    // Final delay
    i = 0;
    while (i < 20) { i++; }
    
    // EXPLICIT HALT
    __asm
        halt
    __endasm;
    
    return 0;
}
