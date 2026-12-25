/* Author: Kyle D. Gilsdorf */
/*
 * Two-core check for the two-core image, mips32_1x2 (sw/host/gx75_cpu.py smp).
 * Core 0 runs main from the loader; it lets core 1 run (CORE_RUN), hands it core1()
 * through the boot ROM's park loop (MB_C1_ENTRY), and the two cores then, at the same
 * time and on cached (kseg0) program-RAM data:
 *
 *   1. count in a word of their own;
 *   2. add 1 to one shared counter N times each with LL/SC (none may be lost);
 *   3. write alternate words of the same 64 cache lines, each core its own words, with
 *      a pattern of its number and the pass, and read the other core's words back
 *      (every write must be seen by the other core: mips32_1x2's cores share one D-cache;
 *      mips32_1x4's per-core D-caches needed write-through and snooping).
 *
 * Results in mailbox words 16-31:
 *   16 "SMP0" once running, "SMP1" when done
 *   17 result: 1 pass, else an error code (below)
 *   18 core 1's EBase.CPUNum as it read it      19 core 0's
 *   20 shared counter at the end                21 its expected value (2 N)
 *   22 core 0's own count                       23 core 1's own count
 *   24 coherency errors seen by core 0          25 by core 1
 *   26 first bad word index (coherency)         27 the value read there
 * Set by the host before the load, 0 for the default (the board bench uses small ones):
 *   28 LL/SC adds per core (100000)             29 coherency passes (200)
 */
#include "gx75.h"

#define N_ATOMIC   100000u                      /* defaults for words 28 and 29 */
#define N_PASSES   200u
#define LINES      64u
#define WORDS      (LINES * 4u)                 /* 16-byte lines */

#define E_NO_START 2u                           /* core 1 never reported           */
#define E_TIMEOUT  3u                           /* core 1 did not finish           */
#define E_COUNTER  4u                           /* lost LL/SC updates              */
#define E_COHERENT 5u                           /* a word read back wrong          */
#define E_CPUNUM   6u                           /* the cores' numbers are not 0, 1 */

static volatile uint32_t shared_count;
static volatile uint32_t own_count[2];
static volatile uint32_t started, done[2], go;
static volatile uint32_t coh_err[2], bad_idx, bad_val;
static volatile uint32_t pass_no[2];
static volatile uint32_t line_words[WORDS] __attribute__((aligned(16)));
static uint32_t n_atomic, n_passes;

static void atomic_inc(volatile uint32_t *p)
{
    uint32_t t;
    __asm__ volatile (
        "1: ll    %0, 0(%1)\n"
        "   addiu %0, %0, 1\n"
        "   sc    %0, 0(%1)\n"
        "   beqz  %0, 1b\n"
        "   nop\n"
        : "=&r"(t) : "r"(p) : "memory");
}

static uint32_t pattern(uint32_t core, uint32_t pass, uint32_t i)
{
    return (core << 31) | (pass << 16) | i;
}

/* Both cores: alternate words, a barrier per pass through pass_no */
static void coherency(uint32_t me)
{
    uint32_t other = me ^ 1u;
    for (uint32_t pass = 1; pass <= n_passes; pass++) {
        for (uint32_t i = me; i < WORDS; i += 2u)
            line_words[i] = pattern(me, pass, i);
        pass_no[me] = pass;
        while ((pass_no[other] & 0xFFFFu) < pass)   /* the other core's writes are out */
            ;
        for (uint32_t i = other; i < WORDS; i += 2u) {
            uint32_t v = line_words[i];
            if (v != pattern(other, pass, i)) {
                if (coh_err[me]++ == 0u) {
                    bad_idx = i;
                    bad_val = v;
                }
            }
        }
        pass_no[me] = pass | 0x10000u;          /* done reading this pass */
        while ((pass_no[other] & 0x10000u) == 0u && (pass_no[other] & 0xFFFFu) <= pass)
            ;
    }
}

static void work(uint32_t me)
{
    for (uint32_t k = 0; k < n_atomic; k++) {
        atomic_inc(&shared_count);
        own_count[me] = own_count[me] + 1u;
    }
    coherency(me);
}

void core1(uint32_t arg)
{
    (void)arg;
    MBOX(MB_APP + 2) = cpu_num();
    started = 1u;
    while (!go)
        ;
    work(1u);
    done[1] = 1u;
}

int main(void)
{
    uint32_t t;

    n_atomic = MBOX(MB_APP + 12) ? MBOX(MB_APP + 12) : N_ATOMIC;
    n_passes = MBOX(MB_APP + 13) ? MBOX(MB_APP + 13) : N_PASSES;
    MBOX(MB_APP) = 0x534D5030u;                 /* "SMP0" */
    MBOX(MB_APP + 1) = 0u;
    for (uint32_t i = 2; i < 12; i++)
        MBOX(MB_APP + i) = 0u;
    MBOX(MB_APP + 3) = cpu_num();

    MBOX(MB_C1_ARG) = 0u;
    MBOX(MB_C1_ENTRY) = (uint32_t)(uintptr_t)core1;
    CORE_RUN = CORE_RUN | 2u;                   /* core 1 runs (no change if it already does) */

    for (t = 0; !started && t < 10000000u; t++)
        ;
    if (!started) {
        MBOX(MB_APP + 1) = E_NO_START;
        goto out;
    }
    go = 1u;
    work(0u);
    for (t = 0; !done[1] && t < 100000000u; t++)
        ;

    MBOX(MB_APP + 4) = shared_count;
    MBOX(MB_APP + 5) = 2u * n_atomic;
    MBOX(MB_APP + 6) = own_count[0];
    MBOX(MB_APP + 7) = own_count[1];
    MBOX(MB_APP + 8) = coh_err[0];
    MBOX(MB_APP + 9) = coh_err[1];
    MBOX(MB_APP + 10) = bad_idx;
    MBOX(MB_APP + 11) = bad_val;

    if (!done[1])
        MBOX(MB_APP + 1) = E_TIMEOUT;
    else if (MBOX(MB_APP + 3) != 0u || MBOX(MB_APP + 2) != 1u)
        MBOX(MB_APP + 1) = E_CPUNUM;
    else if (shared_count != 2u * n_atomic)
        MBOX(MB_APP + 1) = E_COUNTER;
    else if (coh_err[0] || coh_err[1])
        MBOX(MB_APP + 1) = E_COHERENT;
    else
        MBOX(MB_APP + 1) = 1u;
out:
    MBOX(MB_APP) = 0x534D5031u;                 /* "SMP1" */
    return 0;
}
