/* Author: Kyle D. Gilsdorf */
/*
 * Inter-processor interrupts through mips32_1x2's interrupt controller (IRQ_CTRL = 1;
 * sw/host/gx75_cpu.py ipi). The boot ROM's exception vectors (Status.BEV = 1) only stop
 * the core, so each core points EBase at this program's own vectors (ipi_vectors, 4 KiB
 * aligned) and clears BEV; an interrupt then enters ipi_vectors + 0x180, in the program.
 *
 * Core 0 lets core 1 run and hands it core1() through the boot ROM's park loop, as smp.c
 * does. Both cores enable IM6 only (IPI_LINE 4, Cause.IP6) and count in a loop of their
 * own while the IPIs play ping-pong in the handlers: core 0 sends core 1 message 0 (IPI_SET
 * bit 0); each handler clears the messages it finds (IPI_PENDING, write 1 to clear), counts
 * them, and sends the other core its own message (bit n for core n) until it has taken N.
 * Core 1 takes N and core 0 N - 1. Both cores then put EBase and Status back as they were,
 * so the park loop and the loader see the boot ROM's vectors again.
 *
 * Results in mailbox words 16-31:
 *   16 "IPI0" once running, "IPI1" when done
 *   17 result: 1 pass, else an error code (below)
 *   18 IPIs core 0 took          19 IPIs core 1 took
 *   20 messages core 0 saw (OR)  21 messages core 1 saw (OR)
 *   22 entries with no message pending, both cores (spurious)
 *   23 IPI_PENDING of both cores ORed, at the end
 *   24 CPU clocks (CP0 Count) from core 0's first IPI until core 1 has taken N
 *   25 core 0's own count during the ping-pong   26 core 1's
 *   27 N
 * Set by the host before the load, 0 for the default (the board bench uses a small one):
 *   28 N (10000)
 */
#include "gx75.h"

#define N_IPI       10000u

#define E_NO_START  2u                          /* core 1 never reported           */
#define E_TIMEOUT   3u                          /* the ping-pong did not finish    */
#define E_COUNT     4u                          /* an IPI count is wrong           */
#define E_MESSAGE   5u                          /* wrong messages, spurious entries
                                                   or messages left pending        */
#define E_NO_WORK   6u                          /* a core's own loop never ran     */

/* Read by the handlers (assembly below), so not static */
volatile uint32_t ipi_count[2], ipi_msgs[2], ipi_spurious, ipi_n;
uint32_t          ipi_save[2][4];               /* the handler's t0-t3, per core   */

static volatile uint32_t started, stop, done1, work[2];

/*
 * The vectors. EBase = ipi_vectors; with Cause.IV = 0 every exception enters +0x180.
 * The handler uses k0, k1 and t0-t3 (saved in ipi_save[core]). It does not check the
 * cause: this program takes nothing but IPIs, and an entry with no message counts as
 * spurious.
 */
extern char ipi_vectors[];
__asm__(
"   .section .text.vec, \"ax\"\n"
"   .set push\n"
"   .set noreorder\n"
"   .set noat\n"
"   .balign 4096\n"
"   .globl ipi_vectors\n"
"ipi_vectors:\n"
"   .org 0x180\n"
"   mfc0  $k0, $15, 1\n"                        /* EBase.CPUNum */
"   nop\n"
"   andi  $k0, $k0, 0x3ff\n"
"   sll   $k0, $k0, 4\n"                        /* k0 = core * 16 */
"   lui   $k1, %hi(ipi_save)\n"
"   addiu $k1, $k1, %lo(ipi_save)\n"
"   addu  $k1, $k1, $k0\n"                      /* k1 = ipi_save[core] */
"   sw    $t0, 0($k1)\n"
"   sw    $t1, 4($k1)\n"
"   sw    $t2, 8($k1)\n"
"   sw    $t3, 12($k1)\n"
"   lui   $t0, 0xbffe\n"
"   addu  $t0, $t0, $k0\n"                      /* t0 = own bank */
"   lw    $t1, 8($t0)\n"                        /* IPI_PENDING */
"   beqz  $t1, 2f\n"
"   srl   $t2, $k0, 2\n"                        /* t2 = core * 4 */
"   sw    $t1, 8($t0)\n"                        /* clear what was seen */
"   lui   $t3, %hi(ipi_msgs)\n"
"   addiu $t3, $t3, %lo(ipi_msgs)\n"
"   addu  $t3, $t3, $t2\n"
"   lw    $t0, 0($t3)\n"
"   or    $t0, $t0, $t1\n"
"   sw    $t0, 0($t3)\n"
"   lui   $t3, %hi(ipi_count)\n"
"   addiu $t3, $t3, %lo(ipi_count)\n"
"   addu  $t3, $t3, $t2\n"
"   lw    $t0, 0($t3)\n"
"   addiu $t0, $t0, 1\n"
"   sw    $t0, 0($t3)\n"
"   lui   $t3, %hi(ipi_n)\n"
"   lw    $t3, %lo(ipi_n)($t3)\n"
"   sltu  $t3, $t0, $t3\n"                      /* fewer than N taken: answer */
"   beqz  $t3, 3f\n"
"   xori  $t1, $k0, 0x10\n"                     /* the other core's bank offset */
"   lui   $t0, 0xbffe\n"
"   addu  $t0, $t0, $t1\n"
"   srl   $t1, $k0, 4\n"
"   li    $t2, 1\n"
"   sllv  $t2, $t2, $t1\n"                      /* own message: bit = core */
"   b     3f\n"
"   sw    $t2, 12($t0)\n"                       /* IPI_SET of the other core */
"2: lui   $t3, %hi(ipi_spurious)\n"
"   lw    $t0, %lo(ipi_spurious)($t3)\n"
"   addiu $t0, $t0, 1\n"
"   sw    $t0, %lo(ipi_spurious)($t3)\n"
"3: lw    $t0, 0($k1)\n"
"   lw    $t1, 4($k1)\n"
"   lw    $t2, 8($k1)\n"
"   lw    $t3, 12($k1)\n"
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

static inline uint32_t count(void)
{
    uint32_t v;
    __asm__ volatile ("mfc0 %0, $9" : "=r"(v));
    return v;
}

#define ST_BEV  (1u << 22)
#define ST_IM6  (1u << 14)
#define ST_ERL  (1u << 2)
#define ST_EXL  (1u << 1)
#define ST_IE   (1u << 0)

/* Take IPIs at this program's vectors; returns the Status and EBase to put back */
static void irq_on(uint32_t *status, uint32_t *ebase)
{
    *status = mfc0_status();
    *ebase = mfc0_ebase();
    mtc0_status(*status & ~ST_IE);              /* no interrupts while moving vectors */
    mtc0_ebase((uint32_t)(uintptr_t)ipi_vectors);
    mtc0_status((*status & ~(ST_BEV | ST_ERL | ST_EXL | 0xFF00u)) | ST_IM6 | ST_IE);
}

static void irq_off(uint32_t status, uint32_t ebase)
{
    mtc0_status(mfc0_status() & ~ST_IE);
    mtc0_ebase(ebase);
    mtc0_status(status);
}

void core1(uint32_t arg)
{
    uint32_t st, eb;
    (void)arg;
    irq_on(&st, &eb);
    started = 1u;
    while (!stop)
        work[1] = work[1] + 1u;
    irq_off(st, eb);
    done1 = 1u;
}

int main(void)
{
    uint32_t t, st, eb, t0, t1;

    ipi_n = MBOX(MB_APP + 12) ? MBOX(MB_APP + 12) : N_IPI;
    MBOX(MB_APP) = 0x49504930u;                 /* "IPI0" */
    for (uint32_t i = 1; i < 12; i++)
        MBOX(MB_APP + i) = 0u;
    MBOX(MB_APP + 11) = ipi_n;
    IRQ_MASK(0) = 0u;                           /* no hw_irq lines: IPIs only */
    IRQ_MASK(1) = 0u;
    IPI_PENDING(0) = 0xFFu;
    IPI_PENDING(1) = 0xFFu;

    MBOX(MB_C1_ARG) = 0u;
    MBOX(MB_C1_ENTRY) = (uint32_t)(uintptr_t)core1;
    CORE_RUN = CORE_RUN | 2u;
    for (t = 0; !started && t < 10000000u; t++)
        ;
    if (!started) {
        MBOX(MB_APP + 1) = E_NO_START;
        goto out;
    }

    irq_on(&st, &eb);
    t0 = count();
    IPI_SET(1) = 1u;                            /* message 0 to core 1 */
    for (t = 0; ipi_count[1] < ipi_n && t < 200000000u; t++)
        work[0] = work[0] + 1u;
    t1 = count();
    for (t = 0; t < 1000u; t++)                 /* nothing more should come */
        work[0] = work[0] + 1u;
    irq_off(st, eb);
    stop = 1u;
    for (t = 0; !done1 && t < 10000000u; t++)
        ;

    MBOX(MB_APP + 2) = ipi_count[0];
    MBOX(MB_APP + 3) = ipi_count[1];
    MBOX(MB_APP + 4) = ipi_msgs[0];
    MBOX(MB_APP + 5) = ipi_msgs[1];
    MBOX(MB_APP + 6) = ipi_spurious;
    MBOX(MB_APP + 7) = IPI_PENDING(0) | IPI_PENDING(1);
    MBOX(MB_APP + 8) = t1 - t0;
    MBOX(MB_APP + 9) = work[0];
    MBOX(MB_APP + 10) = work[1];

    if (ipi_count[1] < ipi_n || !done1)
        MBOX(MB_APP + 1) = E_TIMEOUT;
    else if (ipi_count[1] != ipi_n || ipi_count[0] != ipi_n - 1u)
        MBOX(MB_APP + 1) = E_COUNT;
    else if (ipi_msgs[0] != 2u || ipi_msgs[1] != 1u || ipi_spurious != 0u ||
             MBOX(MB_APP + 7) != 0u)
        MBOX(MB_APP + 1) = E_MESSAGE;
    else if (work[0] == 0u || work[1] == 0u)
        MBOX(MB_APP + 1) = E_NO_WORK;
    else
        MBOX(MB_APP + 1) = 1u;
out:
    MBOX(MB_APP) = 0x49504931u;                 /* "IPI1" */
    return 0;
}
