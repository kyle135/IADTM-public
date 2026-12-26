/* Author: Kyle D. Gilsdorf */
/*
 * The host doorbell as an interrupt (sw/host/gx75_cpu.py dbell). A host write to mailbox
 * word 48 (MB_DOORBELL) rings gx75_mailbox's doorbell, which drives hw_irq[0] of the
 * cores; mips32_1x2's interrupt controller passes it on to core 0 only (IRQ_MASK), as
 * Cause.IP2. A CPU write to word 48 clears it.
 *
 * Core 0 points EBase at this program's vectors (as ipi.c does), enables IM2 only and
 * counts in a loop of its own. The handler reads word 48, writes the value back (that
 * clears the doorbell), reads it again so the clear has landed, and only then echoes the
 * value in word 18: the host rings the next value once it sees the echo, so no ring is
 * lost and none comes while the last is still pending. An entry without Cause.IP2 counts
 * as spurious. Core 1 stays in the boot ROM's park loop.
 *
 * Results in mailbox words 16-31:
 *   16 "DBL0" once running, "DBL1" when done
 *   17 result: 1 pass, else an error code (below)
 *   18 echo: the last value the handler took from word 48
 *   19 rings taken               20 entries without Cause.IP2 (spurious)
 *   21 the own count             22 Cause.IP2 at the end (doorbell left pending)
 * Set by the host:
 *   28 0 before the load; nonzero ends the program (the host compares word 19 with
 *      the rings it made)
 */
#include "gx75.h"

#define E_TIMEOUT   3u                          /* 60 s with no ring and no stop    */
#define E_SPURIOUS  5u                          /* spurious entries, or left pending */
#define E_NO_WORK   6u                          /* the own loop never ran           */

#define CAUSE_IP2   (1u << 10)
#define TIMEOUT     (60u * 25000000u)           /* CP0 Count runs at the CPU clock  */

/* Read by the handler (assembly below), so not static */
volatile uint32_t dbl_count, dbl_spurious;
uint32_t          dbl_save;                     /* the handler's t0                */

static volatile uint32_t work;

/*
 * EBase = dbl_vectors; with Cause.IV = 0 every exception enters +0x180. The handler uses
 * k0, k1 and t0 (saved in dbl_save). Word 48 is at MBOX_BASE + 0xC0, word 18 at + 0x48.
 */
extern char dbl_vectors[];
__asm__(
"   .section .text.vec, \"ax\"\n"
"   .set push\n"
"   .set noreorder\n"
"   .set noat\n"
"   .balign 4096\n"
"   .globl dbl_vectors\n"
"dbl_vectors:\n"
"   .org 0x180\n"
"   lui   $k1, %hi(dbl_save)\n"
"   sw    $t0, %lo(dbl_save)($k1)\n"
"   mfc0  $t0, $13\n"                           /* Cause */
"   nop\n"
"   andi  $t0, $t0, 0x400\n"                    /* IP2: the doorbell */
"   beqz  $t0, 2f\n"
"   lui   $k1, 0xb000\n"                        /* MBOX_BASE */
"   lw    $k0, 0xc0($k1)\n"                     /* word 48: the ring's value */
"   sw    $k0, 0xc0($k1)\n"                     /* CPU write: clears the doorbell */
"   lw    $t0, 0xc0($k1)\n"                     /* read back: the clear has landed */
"   sw    $k0, 0x48($k1)\n"                     /* echo in word 18: the host may ring again */
"   lui   $k1, %hi(dbl_count)\n"
"   lw    $t0, %lo(dbl_count)($k1)\n"
"   addiu $t0, $t0, 1\n"
"   b     3f\n"
"   sw    $t0, %lo(dbl_count)($k1)\n"
"2: lui   $k1, %hi(dbl_spurious)\n"
"   lw    $t0, %lo(dbl_spurious)($k1)\n"
"   addiu $t0, $t0, 1\n"
"   sw    $t0, %lo(dbl_spurious)($k1)\n"
"3: lui   $k1, %hi(dbl_save)\n"
"   lw    $t0, %lo(dbl_save)($k1)\n"
"   eret\n"
"   nop\n"
"   .set pop\n"
"   .text\n");

static inline uint32_t mfc0_status(void)
{
    uint32_t v;
    __asm__ volatile ("mfc0 %0, $12" : "=r"(v));
    return v;
}

static inline void mtc0_status(uint32_t v)
{
    __asm__ volatile ("mtc0 %0, $12\n\tnop\n\tnop" :: "r"(v) : "memory");
}

static inline uint32_t mfc0_ebase(void)
{
    uint32_t v;
    __asm__ volatile ("mfc0 %0, $15, 1" : "=r"(v));
    return v;
}

static inline void mtc0_ebase(uint32_t v)
{
    __asm__ volatile ("mtc0 %0, $15, 1\n\tnop\n\tnop" :: "r"(v) : "memory");
}

static inline uint32_t mfc0_cause(void)
{
    uint32_t v;
    __asm__ volatile ("mfc0 %0, $13" : "=r"(v));
    return v;
}

static inline uint32_t count(void)
{
    uint32_t v;
    __asm__ volatile ("mfc0 %0, $9" : "=r"(v));
    return v;
}

#define ST_BEV  (1u << 22)
#define ST_IM2  (1u << 10)
#define ST_ERL  (1u << 2)
#define ST_EXL  (1u << 1)
#define ST_IE   (1u << 0)

int main(void)
{
    uint32_t st, eb, last, seen, t;
    uint32_t result = 1u;

    MBOX(MB_APP) = 0x44424C30u;                 /* "DBL0" */
    for (uint32_t i = 1; i < 12; i++)
        MBOX(MB_APP + i) = 0u;
    IRQ_MASK(0) = 1u;                           /* hw_irq[0] to core 0 only */
    IRQ_MASK(1) = 0u;
    MBOX(MB_DOORBELL) = 0u;                     /* clear a ring left from before */

    st = mfc0_status();
    eb = mfc0_ebase();
    mtc0_status(st & ~ST_IE);
    mtc0_ebase((uint32_t)(uintptr_t)dbl_vectors);
    mtc0_status((st & ~(ST_BEV | ST_ERL | ST_EXL | 0xFF00u)) | ST_IM2 | ST_IE);

    seen = 0u;
    last = count();
    while (!MBOX(MB_APP + 12)) {
        work = work + 1u;
        if (dbl_count != seen) {
            seen = dbl_count;
            last = count();
        }
        else if (count() - last > TIMEOUT) {
            result = E_TIMEOUT;
            break;
        }
    }
    for (t = 0; t < 1000u; t++)                 /* nothing more should come */
        work = work + 1u;

    mtc0_status(mfc0_status() & ~ST_IE);
    mtc0_ebase(eb);
    mtc0_status(st);
    IRQ_MASK(0) = 0x3Fu;                        /* the controller's reset values */
    IRQ_MASK(1) = 0x3Fu;

    MBOX(MB_APP + 3) = dbl_count;
    MBOX(MB_APP + 4) = dbl_spurious;
    MBOX(MB_APP + 5) = work;
    MBOX(MB_APP + 6) = (mfc0_cause() & CAUSE_IP2) ? 1u : 0u;
    if (result == 1u && (dbl_spurious != 0u || MBOX(MB_APP + 6) != 0u))
        result = E_SPURIOUS;
    else if (result == 1u && work == 0u)
        result = E_NO_WORK;
    MBOX(MB_APP + 1) = result;
    MBOX(MB_APP) = 0x44424C31u;                 /* "DBL1" */
    return 0;
}
