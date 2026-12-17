// Author: Kyle D. Gilsdorf
//------------------------------------------------------------------------------
// Z80 Operating System - Simplified Version
// Demonstrates I/O peripheral access and memory management
//------------------------------------------------------------------------------

#include <stdint.h>

//=== Peripheral Definitions (I/O Ports) ===
// Port 0x04: GPIO Port A (output demo)
// Port 0x05: GPIO Port B (input demo)
// Simulated in testbench memory via I/O decode

volatile uint8_t *gpio_port_a = (volatile uint8_t *)0x04;
volatile uint8_t *gpio_port_b = (volatile uint8_t *)0x05;
volatile uint8_t *sys_status = (volatile uint8_t *)0x10;

//=== I/O Port Access Functions ===
void io_write_port(uint16_t port, uint8_t value) {
    volatile uint8_t *p = (volatile uint8_t *)port;
    *p = value;
}

uint8_t io_read_port(uint16_t port) {
    volatile uint8_t *p = (volatile uint8_t *)port;
    return *p;
}

//=== Memory Management ===
void memory_write_pattern(uint16_t start_addr, uint16_t count, uint8_t pattern) {
    uint16_t i;
    for (i = 0; i < count; i++) {
        *(volatile uint8_t *)(start_addr + i) = pattern;
    }
}

uint8_t memory_verify_pattern(uint16_t start_addr, uint16_t count, uint8_t pattern) {
    uint16_t i;
    for (i = 0; i < count; i++) {
        if (*(volatile uint8_t *)(start_addr + i) != pattern) {
            return 0;  // Verify failed
        }
    }
    return 1;  // Verify passed
}

uint8_t os_memory_test(void) {
    uint8_t result = 1;
    
    // Test 1: Write 0x55 to memory region 0x1000-0x1100
    memory_write_pattern(0x1000, 256, 0x55);
    if (!memory_verify_pattern(0x1000, 256, 0x55)) {
        result = 0;
    }
    
    // Test 2: Write 0xAA to memory region 0x2000-0x2100
    memory_write_pattern(0x2000, 256, 0xAA);
    if (!memory_verify_pattern(0x2000, 256, 0xAA)) {
        result = 0;
    }
    
    return result;
}

//=== Peripheral Access Demo ===
void os_peripheral_demo(void) {
    uint8_t loop_count = 5;
    uint8_t i;
    
    // Write sequence to GPIO Port A to demonstrate output capability
    io_write_port(4, 0xAA);
    
    // Perform I/O operations with a simple loop
    for (i = 0; i < loop_count; i++) {
        io_write_port(4, 0x55);  // Output 0x55 to GPIO
        io_write_port(4, 0xAA);  // Output 0xAA to GPIO
    }
}

//=== Task Scheduler (Simple) ===
typedef struct {
    uint8_t id;
    uint8_t priority;
    uint8_t state;  // 0=ready, 1=running, 2=halted
} task_t;

#define MAX_TASKS 2
task_t tasks[MAX_TASKS];

void os_scheduler_init(void) {
    tasks[0].id = 0;
    tasks[0].priority = 1;
    tasks[0].state = 0;  // ready
    
    tasks[1].id = 1;
    tasks[1].priority = 2;
    tasks[1].state = 2;  // halted
}

//=== Main OS Entry Point ===
int main(void) {
    uint8_t mem_test_result;
    uint8_t i;
    uint8_t data;
    
    // OS Initialization Phase
    // Signal OS startup on GPIO Port A
    io_write_port(4, 0x01);
    
    // Initialize scheduler
    os_scheduler_init();
    
    // Small delay loop
    for (data = 0; data < 5; data++) {
        i = 0;
        while (i < 100) { i++; }
    }
    
    // Test 1: Memory Operations
    // ===========================
    mem_test_result = os_memory_test();
    
    // Report memory test result on GPIO Port A
    if (mem_test_result) {
        io_write_port(4, 0x55);  // Memory test passed
    } else {
        io_write_port(4, 0xEE);  // Memory test failed
    }
    
    // Test 2: I/O Peripheral Access - Write sequence
    // ================================================
    os_peripheral_demo();
    
    // Small delay
    i = 0;
    while (i < 50) { i++; }
    
    // Test 3: Simple I/O loop (fixed count, no GPIO reads)
    // ====================================================
    for (i = 0; i < 8; i++) {
        io_write_port(4, i);         // Write incrementing value to GPIO A
        io_write_port(5, 0xFF - i);  // Write to GPIO Port B
    }
    
    // Test 4: Memory write operations
    // ================================
    for (i = 0; i < 4; i++) {
        data = i * 10;
        *(volatile uint8_t *)(0x1000 + i) = data;
        *(volatile uint8_t *)(0x2000 + i) = i * 20;
    }
    
    // Verify memory written by writing marker to GPIO
    io_write_port(4, 0x77);
    
    // Brief delay
    i = 0;
    while (i < 20) { i++; }
    
    // Final signal: OS complete
    io_write_port(4, 0xCC);
    
    // Explicit delay before halt
    for (data = 0; data < 10; data++) {
        i = 0;
        while (i < 50) { i++; }
    }
    
    // Signal final completion
    io_write_port(4, 0xFF);
    
    // HALT: Explicit Z80 HALT instruction
    __asm
        halt
    __endasm;
    
    // Unreachable, but for completeness
    return 0;
}
