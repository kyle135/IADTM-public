// Author: Kyle D. Gilsdorf
#include <stdint.h>

// APB peripheral window: physical 0x1000_0000, 64-byte slots (HADDR[8:6]), used
// through kseg1 (0xB000_0000, unmapped and uncached). kuseg is unmapped only while
// Status.ERL is set, so kseg1 keeps working after a kernel clears ERL. UART is slot 2
// => 0xB000_0080.
#define UART_BASE_ADDR   ((uintptr_t)0xB0000080u)
#define UART_TXDATA_OFF  ((uintptr_t)0x00u)
#define UART_BAUD_OFF    ((uintptr_t)0x04u)
#define UART_STATUS_OFF  ((uintptr_t)0x0Cu)
#define UART_RXDATA_OFF  ((uintptr_t)0x10u)

#define UART_RXRDY_MASK  (1u << 0)
#define UART_TXRDY_MASK  (1u << 3)

static inline uint32_t mmio_read32(uintptr_t addr) {
    return *(volatile uint32_t *)addr;
}

static inline void mmio_write32(uintptr_t addr, uint32_t value) {
    *(volatile uint32_t *)addr = value;
}

static void uart_set_baud(uint32_t baud) {
    mmio_write32(UART_BASE_ADDR + UART_BAUD_OFF, baud);
}

static void uart_putc(char c) {
    while ((mmio_read32(UART_BASE_ADDR + UART_STATUS_OFF) & UART_TXRDY_MASK) == 0u) {
        // Poll until TX FIFO/state can accept another byte.
    }
    mmio_write32(UART_BASE_ADDR + UART_TXDATA_OFF, (uint32_t)(uint8_t)c);
}

static char uart_getc_blocking(void) {
    while ((mmio_read32(UART_BASE_ADDR + UART_STATUS_OFF) & UART_RXRDY_MASK) == 0u) {
        // Poll until one byte has been received.
    }
    return (char)(mmio_read32(UART_BASE_ADDR + UART_RXDATA_OFF) & 0xFFu);
}

static void uart_puts(const char *s) {
    while (*s != '\0') {
        if (*s == '\n') {
            uart_putc('\r');
        }
        uart_putc(*s++);
    }
}

int main(void) {
    // Match RTL reset default explicitly for determinism (9600 baud).
    uart_set_baud(9600u);

    uart_puts("\nIADTM MIPS32 stage1 ready\n");
    uart_puts("UART @ 0x10000080 (TXDATA=0x00 STATUS=0x0C RXDATA=0x10)\n");
    uart_puts("Type to echo:\n");

    while (1) {
        char c = uart_getc_blocking();
        if (c == '\r') {
            uart_putc('\r');
            uart_putc('\n');
        }
        else {
            uart_putc(c);
        }
    }

    return 0;
}
