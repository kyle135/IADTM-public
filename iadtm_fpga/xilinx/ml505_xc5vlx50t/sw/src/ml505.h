/* Author: Kyle D. Gilsdorf */
/*
 * ML505 peripheral map for mips32_1x1 firmware.
 *
 * fpga_top puts the APB peripheral cluster (hdl/ml505_apb_peripherals.sv) at physical
 * 0x1000_0000, reached uncached through kseg1 at 0xB000_0000, one 0x40-byte slot each.
 * The 1 MB ZBT SRAM is at physical 0 (kseg1 0xA000_0000); linker.ld keeps .data, .bss
 * and the stack in its top 64 KB.
 */
#ifndef ML505_H
#define ML505_H

#include <stdint.h>

#define REG32(addr)        (*(volatile uint32_t *)(addr))

#define ML505_PERIPH       0xB0000000u
#define ML505_SRAM         0xA0000000u
#define ML505_SRAM_BYTES   (1024u * 1024u)
#define ML505_SRAM_FREE    (ML505_SRAM_BYTES - 64u * 1024u)   /* below .data/.bss/stack */
#define ML505_DDR2         0xA8000000u   /* physical 0x0800_0000: the DDR2's first 128 MB */
#define ML505_DDR2_BYTES   (128u * 1024u * 1024u)               /* reachable through kseg1 */
/* All 256 MB are at physical 0x2000_0000 (the first 128 MB again, then the upper
   128 MB), above kseg1's reach, so firmware maps them through the TLB. */
#define ML505_DDR2_PHYS_ALL  0x20000000u
#define ML505_DDR2_ALL_BYTES (256u * 1024u * 1024u)

/* mips32_1's 4KEc TLB (MIPS32 R2): 16 dual entries, each mapping an even/odd pair of
   pages. Index [3:0] entry number; EntryHi [31:13] VPN2, [7:0] ASID; EntryLo0/1
   [25:6] PFN (PA >> 12), [5:3] C (2 = uncached), [2] D (writable), [1] V, [0] G;
   PageMask 0 = 4 KB pages. Two entries that match the same address make TLBWI take
   a Machine Check, so two adjacent 4 KB pages always go in one entry. */
#define TLB_INDEX(n)       ((uint32_t)(n))
#define TLB_ENTRIES        16u
#define TLB_PAGE_BYTES     4096u
#define TLB_PAIR_BYTES     (2u * TLB_PAGE_BYTES)
#define TLB_LO_PFN(pa)     (((uint32_t)(pa) >> 12) << 6)
#define TLB_LO_C_UNCACHED  (2u << 3)
#define TLB_LO_D           (1u << 2)
#define TLB_LO_V           (1u << 1)
#define TLB_LO_G           (1u << 0)
#define KSEG2              0xC0000000u   /* kernel mapped */

/* Slots 0 and 1: apb_uart (RS232 #1 and #2) */
#define UART0_BASE         (ML505_PERIPH + 0x000u)
#define UART1_BASE         (ML505_PERIPH + 0x040u)
#define UART_TXDATA(b)     REG32((b) + 0x00u)
#define UART_BAUD(b)       REG32((b) + 0x04u)
#define UART_CTRL(b)       REG32((b) + 0x08u)
#define UART_STATUS(b)     REG32((b) + 0x0Cu)
#define UART_RXDATA(b)     REG32((b) + 0x10u)
#define UART_STATUS_RX_VALID  (1u << 0)
#define UART_STATUS_TX_READY  (1u << 3)

/* Slot 3: ml505_apb_mailbox, sixteen words also readable over JTAG */
#define MBOX(n)            REG32(ML505_PERIPH + 0x0C0u + 4u * (n))
#define MBOX2(n)           REG32(ML505_PERIPH + 0x180u + 4u * (n))   /* second mailbox, APB slot 6 */

/* Slot 4: ml505_apb_lcd */
#define LCD_DATA           REG32(ML505_PERIPH + 0x100u)
#define LCD_STATUS         REG32(ML505_PERIPH + 0x104u)
#define LCD_RS             (1u << 8)    /* 1 = character, 0 = command          */
#define LCD_NIBBLE         (1u << 9)    /* send only bits [7:4]                */
#define LCD_BUSY           (1u << 0)

/* Slot 5: apb_ps2_controller (PS/2 port 2, keyboard) */
#define PS2_DATA           REG32(ML505_PERIPH + 0x140u)
#define PS2_STATUS         REG32(ML505_PERIPH + 0x144u)
#define PS2_CONTROL        REG32(ML505_PERIPH + 0x148u)
#define PS2_STATUS_RX_VALID   (1u << 0)
#define PS2_STATUS_ERRORS     (0x7u << 1)  /* parity, framing, overflow          */
#define PS2_CONTROL_CLEAR_ERR (1u << 1)

/* ml505_ahb_framebuffer at physical 0x1100_0000: 320 x 240, 8-bit palette indices,
   shown pixel-doubled at 640 x 480. Pixels and palette are write-only; FB_CONTROL
   reads back with the vertical-blank flag and a frame count in [31:16]. */
#define FB_BASE            0xB1000000u
#define FB_WIDTH           320u
#define FB_HEIGHT          240u
#define FB_PIXELS          ((volatile uint8_t *)FB_BASE)
#define FB_PALETTE(n)      REG32(FB_BASE + 0x20000u + 4u * (n))   /* [17:12] R [11:6] G [5:0] B */
#define FB_CONTROL         REG32(FB_BASE + 0x30000u)             /* [0] show the framebuffer  */
#define FB_STATUS_VBLANK   (1u << 1)                              /* FB_CONTROL read: vertical blank */
#define FB_RGB(r, g, b)    ((((uint32_t)(r) & 0x3Fu) << 12) | (((uint32_t)(g) & 0x3Fu) << 6) | ((uint32_t)(b) & 0x3Fu))

#endif /* ML505_H */
