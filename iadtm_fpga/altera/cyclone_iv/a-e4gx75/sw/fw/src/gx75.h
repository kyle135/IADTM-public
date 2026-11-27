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

#define REG32(a)        (*(volatile uint32_t *)(uintptr_t)(a))
#define MBOX(n)         REG32(MBOX_BASE + 4u * (n))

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
#define MB_APP          16              /* words 16-31: free for loaded programs     */

#define MB_CMD_SEQ      32              /* host: bump to issue MB_CMD                */
#define MB_CMD          33              /* host: CMD_* below                         */
#define MB_ARG0         34
#define MB_ARG1         35
#define MB_ARG2         36

#define GX75_MAGIC      0x47583735u

#define ST_BOOT         1u
#define ST_TEST         2u
#define ST_IDLE         3u
#define ST_LOAD         4u
#define ST_RUN          5u

#define CMD_TEST        1u              /* DDR2 test: ARG0 offset in the 128 MiB, ARG1 bytes */
#define CMD_LOAD_GO     2u              /* copy ARG1 bytes from DDR2 offset ARG0 to the
                                           program RAM, then jump to ARG2              */

#endif
