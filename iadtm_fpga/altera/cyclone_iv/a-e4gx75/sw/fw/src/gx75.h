/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX (EP4CGX75) bring-up image: CPU address map and mailbox layout.
 * See hdl/gx75_bringup_top.sv. kseg1 (0xA000_0000 + physical) is unmapped and
 * uncached; mips32_1x1 has no caches, so kseg0 behaves the same.
 */
#ifndef GX75_H
#define GX75_H

#include <stdint.h>

#define PROG_RAM_BASE   0xA0000000u     /* 128 KiB program RAM, physical 0          */
#define PROG_RAM_EXEC   0x80000000u     /* the same RAM through kseg0 (run here)    */
#define PROG_RAM_SIZE   0x0001E000u     /* loadable part; the top 8 KiB holds the boot firmware data and stack */
#define DDR2_BASE       0xA8000000u     /* DDR2 first 128 MiB, physical 0x0800_0000 */
#define DDR2_LO_SIZE    0x08000000u
#define MBOX_BASE       0xB0000000u     /* mailbox, physical 0x1000_0000            */
#define DCAL_BASE       0xB0010000u     /* DDR2 calibration (gx75_ddr2_csr), physical 0x1001_0000 */

#define REG32(a)        (*(volatile uint32_t *)(uintptr_t)(a))
#define MBOX(n)         REG32(MBOX_BASE + 4u * (n))

/* DDR2 calibration registers (hdl/gx75_ddr2_csr.sv) */
#define DCAL_OWN        REG32(DCAL_BASE + 0x00u)    /* [0] 1 = these settings apply    */
#define DCAL_PHASE      REG32(DCAL_BASE + 0x04u)    /* capture-phase target [5:0]     */
#define DCAL_SLOTS      REG32(DCAL_BASE + 0x08u)    /* read slot per lane, 4 bits each */
#define DCAL_ADDR       REG32(DCAL_BASE + 0x0Cu)    /* calibration burst row/bank/rank */
#define DCAL_RUN        REG32(DCAL_BASE + 0x10u)    /* write 1: run; read: events      */
#define DCAL_STATE      REG32(DCAL_BASE + 0x14u)    /* [0] init, [1] locked, [2] stepping, [13:8] phase */
#define DCAL_HIST(k)    REG32(DCAL_BASE + 0x80u + 4u * (k))  /* capture history, 32 words */

/* Mailbox: words 0-31 are written by the CPU, words 32-63 by the host
 * (host: BAR0 0x3000 + 8 * word, bits [31:0]). */
#define MB_MAGIC        0               /* 0x47583735 "GX75" once the firmware runs  */
#define MB_VERSION      1               /* firmware version                          */
#define MB_HEARTBEAT    2               /* counts while the loader waits             */
#define MB_STATE        3               /* ST_* below                                */
#define MB_TEST_ERRORS  4               /* last DDR2 test: words in error            */
#define MB_TEST_ADDR    5               /*   first failing address                   */
#define MB_TEST_GOT     6               /*   data read there                         */
#define MB_TEST_WORDS   7               /*   words tested                            */
#define MB_ACK          8               /* last host command sequence handled        */
#define MB_CAL          9               /* DDR2 calibration at boot: [5:0] phase,
                                           [14:8] window (steps), [16] done, [17] failed */
#define MB_CAL_SLOTS    10              /*   read slot per lane (as DCAL_SLOTS)      */
#define MB_CAL_START    11              /*   first phase of the window               */
#define MB_APP          16              /* words 16-31: free for loaded programs     */

#define MB_CMD_SEQ      32              /* host: bump to issue MB_CMD                */
#define MB_CMD          33              /* host: CMD_* below                         */
#define MB_ARG0         34
#define MB_ARG1         35
#define MB_ARG2         36

/* Core 1 (mips32_1x2): it starts held in reset; once core 0 sets
   its CORE_RUN bit (CMD_CORE_RUN) it runs the boot ROM's park loop, which calls the
   address written to MB_C1_ENTRY with MB_C1_ARG (and clears it first). */
#define MB_C1_STATE     40              /* C1_* below                                */
#define MB_C1_HEARTBEAT 41              /* counts while core 1 waits                 */
#define MB_C1_ENTRY     42              /* host or core 0: function for core 1 to call */
#define MB_C1_ARG       43              /*   its argument                            */

/* A host write to word 48 rings the doorbell: hw_irq[0] (Cause.IP2 where the interrupt
   controller's IRQ_MASK lets it through) until a CPU write to the same word. */
#define MB_DOORBELL     48

#define GX75_MAGIC      0x47583735u

#define ST_BOOT         1u
#define ST_TEST         2u
#define ST_IDLE         3u
#define ST_LOAD         4u
#define ST_RUN          5u

#define CMD_TEST        1u              /* DDR2 test: ARG0 offset in the 128 MiB, ARG1 bytes */
#define CMD_LOAD_GO     2u              /* copy ARG1 bytes from DDR2 offset ARG0 to the
                                           program RAM, then jump to ARG2              */
#define CMD_CORE_RUN    3u              /* CORE_RUN = ARG0 | 1: bit n = 1 lets core n run */

#define C1_IDLE         0x43310003u     /* "C1" + ST_IDLE: in the park loop          */
#define C1_RUN          0x43310005u     /* "C1" + ST_RUN: calling MB_C1_ENTRY        */

/* mips32_1x2's interrupt controller (IRQ_CTRL; physical 0x1FFE_0000, kseg1 0xBFFE_0000).
   Core n's bank at +0x10 n: IRQ_MASK (hw_irq lines it takes; this top drives none),
   IRQ_STATUS, IPI_PENDING (write 1 to clear) and IPI_SET (write 1 to send). A pending
   IPI drives the core's hw_irq line 4, Cause.IP6. CORE_RUN: bit 1 = 0 holds core 1 in
   reset; core 0 always runs (bit 0 reads 1). */
#define IRQC_BANK(n)    (0xBFFE0000u + 0x10u * (n))
#define IRQ_MASK(n)     REG32(IRQC_BANK(n) + 0x0u)
#define IRQ_STATUS(n)   REG32(IRQC_BANK(n) + 0x4u)
#define IPI_PENDING(n)  REG32(IRQC_BANK(n) + 0x8u)
#define IPI_SET(n)      REG32(IRQC_BANK(n) + 0xCu)
#define CORE_RUN        REG32(0xBFFE00C0u)

/* Invalidate the whole I-cache / D-cache (CACHE ops 0x00 / 0x01). mips32_1x2's caches are
   shared by both cores, so this clears them for both. */
#define ICACHE_INVALIDATE() __asm__ volatile ("cache 0x00, 0($zero)" ::: "memory")
#define DCACHE_INVALIDATE() __asm__ volatile ("cache 0x01, 0($zero)" ::: "memory")

/* EBase.CPUNum: the core's number */
static inline uint32_t cpu_num(void)
{
    uint32_t e;
    __asm__ volatile ("mfc0 %0, $15, 1" : "=r"(e));
    return e & 0x3FFu;
}

#endif
