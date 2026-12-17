// Author: Kyle D. Gilsdorf
#include <stdint.h>

// Boot ROM data-port test for hvl/stage0_boot_tb.sv; not a board program. Built with
// the stage-0 startup code and linker script, it reads a .rodata table from the boot
// ROM at every access size and alignment, interleaved with SDRAM writes, and checks
// the .data image crt0 copied from the ROM and the .bss it cleared. It stores the
// error count and then DONE_MAGIC at RESULT_ADDR (SDRAM #1, below the stage-0 RAM
// region), which the bench waits for.
#define RESULT_ADDR  ((uintptr_t)0xA1FE0000u)
#define DONE_MAGIC   0x600DF00Du

// Bytes 0..63 in little-endian order.
static const uint32_t rom_table[16] = {
    0x03020100u, 0x07060504u, 0x0B0A0908u, 0x0F0E0D0Cu,
    0x13121110u, 0x17161514u, 0x1B1A1918u, 0x1F1E1D1Cu,
    0x23222120u, 0x27262524u, 0x2B2A2928u, 0x2F2E2D2Cu,
    0x33323130u, 0x37363534u, 0x3B3A3938u, 0x3F3E3D3Cu,
};

static uint32_t data_words[4] = { 0x11223344u, 0x55667788u, 0x99AABBCCu, 0xDDEEFF00u };
static uint32_t bss_words[4];
static uint32_t sdram_copy[64];

int main(void) {
    const volatile uint8_t  *rom_b = (const volatile uint8_t  *)rom_table;
    const volatile uint16_t *rom_h = (const volatile uint16_t *)rom_table;
    const volatile uint32_t *rom_w = (const volatile uint32_t *)rom_table;
    volatile uint32_t *copy   = sdram_copy;
    volatile uint32_t *data   = data_words;
    volatile uint32_t *bss    = bss_words;
    volatile uint32_t *result = (volatile uint32_t *)RESULT_ADDR;
    uint32_t errors = 0;
    unsigned i;

    for (i = 0; i < 64; i++) {          // bytes, each lane, one SDRAM write between reads
        copy[i] = rom_b[i];
        errors += (copy[i] != i);
    }
    for (i = 0; i < 32; i++) {          // halfwords, both lanes
        uint32_t want = (2u * i) | ((2u * i + 1u) << 8);
        errors += (rom_h[i] != want);
    }
    for (i = 0; i < 16; i++) {          // words, back to back
        uint32_t want = 0x03020100u + 0x04040404u * i;
        errors += (rom_w[i] != want);
    }
    errors += (data[0] != 0x11223344u) + (data[1] != 0x55667788u)
            + (data[2] != 0x99AABBCCu) + (data[3] != 0xDDEEFF00u);
    for (i = 0; i < 4; i++) {
        errors += (bss[i] != 0u);
        data[i] = ~data[i];
    }
    errors += (data[0] != ~0x11223344u) + (data[3] != ~0xDDEEFF00u);

    result[0] = errors;
    result[1] = DONE_MAGIC;
    for (;;) {
    }
    return 0;
}
