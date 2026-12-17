/* Author: Kyle D. Gilsdorf */
/*
 * HW-030 load generator for the program RAM (sw/host/gx75_cpu.py load
 * out/stress.bin). The host picks what the CPU does through mailbox words
 * 17-19; the program reports progress in word 20 and returns to the boot-ROM
 * loader when the mode is 9.
 *
 *   word 16  "STRS" once running
 *   word 17  mode: 0 spin on mailbox reads, 1 DDR2 word writes, 2 DDR2 word
 *            reads, 3 DDR2 write then read back (as the loader's test),
 *            4 register-only arithmetic, 5 program-RAM word writes, 6 DDR2
 *            writes of 0 over the region, 7 pattern writes to one address,
 *            8 DDR2 64-bit (two-word) writes, 9 return
 *   word 18  delay: empty loop iterations between accesses
 *   word 19  region bytes (DDR2 or program RAM; 0 = 1 MiB / 16 KiB)
 *   word 20  blocks of 1024 accesses done (wraps)
 *   word 21  DDR2 read-back errors (mode 3)
 */
#include "gx75.h"

#define M_MODE   (MB_APP + 1)
#define M_DELAY  (MB_APP + 2)
#define M_BYTES  (MB_APP + 3)
#define M_COUNT  (MB_APP + 4)
#define M_ERRORS (MB_APP + 5)

#define DDR2_AREA  (DDR2_BASE + 0x00100000u)    /* clear of the image at 16 MiB */
#define PRAM_AREA  (PROG_RAM_BASE + 0x00010000u) /* above this program           */

static uint32_t pattern(uint32_t a) { return (a * 0x9E3779B1u) ^ 0x5A5A0F0Fu; }

static void pause(uint32_t n)
{
    for (volatile uint32_t j = n; j; j--)
        ;
}

int main(void)
{
    uint32_t count = 0, errors = 0, i = 0, acc = 1;
    MBOX(M_COUNT) = 0;
    MBOX(M_ERRORS) = 0;
    MBOX(MB_APP) = 0x53525453u;                 /* "STRS" */
    for (;;) {
        uint32_t mode = MBOX(M_MODE), delay = MBOX(M_DELAY), bytes = MBOX(M_BYTES);
        if (mode == 9)
            break;
        uint32_t words = (bytes ? bytes : (mode == 5 ? 0x4000u : 0x100000u)) / 4u;
        for (uint32_t k = 0; k < 1024u; k++, i = (i + 1u < words) ? i + 1u : 0u) {
            uint32_t d = DDR2_AREA + 4u * i;
            switch (mode) {
            case 1: REG32(d) = pattern(d); break;
            case 2: acc += REG32(d); break;
            case 3:
                REG32(d) = pattern(d);
                if (REG32(d) != pattern(d))
                    errors++;
                break;
            case 4: acc = acc * 0x9E3779B1u + k; break;
            case 5: REG32(PRAM_AREA + 4u * (i & 0xFFFu)) = acc++; break;
            case 6: REG32(d) = 0; break;
            case 7: REG32(DDR2_AREA) = pattern(d); break;
            case 8: {
                uint32_t q = DDR2_AREA + 8u * (i >> 1);
                __asm__ volatile("" ::: "memory");
                *(volatile uint64_t *)(uintptr_t)q = ((uint64_t)pattern(q + 4u) << 32) | pattern(q);
                break;
            }
            default: acc += MBOX(M_MODE); break;
            }
            if (delay)
                pause(delay);
        }
        MBOX(M_COUNT) = ++count;
        MBOX(M_ERRORS) = errors;
        MBOX(MB_APP + 6) = acc;                 /* keep acc live */
    }
    return 0;
}
