/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate3_sh2.c

  The SH-2s' half of the 32X Gate 3 test; sw/s32x_gate3.s is the 68000's. Both SH-2s run
  this program and take the 68000's commands from the communication words:

    comm 0  W  command: a running number in the high byte, the operation in the low byte
    comm 2  W  parameter: D14 the master does it, D15 the slave; D7-D0 a number
    comm 8, A  the command again, from the master and the slave, when it is done;
               H'EExx when something failed (xx: the operation, or 0 for an exception)
    comm C, E  the result of each

  A transfer is set up the way Sega's manual has it (3.3): the 68000 leaves the source,
  the destination and the length in the DREQ registers, and the SH-2 gives them to DMA
  channel 0, before the 68000 writes the first word.
---------------------------------------------------------------------------------------*/
typedef unsigned char  u8;
typedef unsigned short u16;
typedef unsigned int   u32;

#define R16(a)    (*(volatile u16 *)(a))
#define R8(a)     (*(volatile u8 *)(a))
#define R32(a)    (*(volatile u32 *)(a))
#define SYS       0x20004000u
#define COMM(n)   R16(SYS + 0x20 + (n))
#define THROUGH   0x20000000u
#define ROM       0x02000000u
#define CCR       R8(0xFFFFFE92u)
#define SAR0      R32(0xFFFFFF80u)
#define DAR0      R32(0xFFFFFF84u)
#define TCR0      R32(0xFFFFFF88u)
#define CHCR0     R32(0xFFFFFF8Cu)
#define DMAOR     R32(0xFFFFFFB0u)
#define DRCR0     R8(0xFFFFFE71u)
#define GUARD     0x5AA5u                       /* before and after the destination */

enum { OP_FIFO = 1, OP_PEEK, OP_DMA, OP_DONE, OP_STOP, OP_ROMS };

static u32 dreq_src(void) { return (u32)R16(SYS + 8) << 16 | R16(SYS + 10); }
/* The register keeps 24 bits */
static u32 dreq_dst(void) { return 0x06000000u | (u32)R16(SYS + 12) << 16 | R16(SYS + 14); }

/* The ROM's word at byte offset a */
static inline u16 pattern(u32 a) { return (u16)((a >> 1) * 7u ^ (a >> 14)); }

/* Sixteen reads of the ROM: words, longwords and bytes, through the cache and around it */
static int rom_reads(u32 *seed)
{
    u32 x = *seed, i;
    for (i = 0; i < 16; i++) {
        u32 a, at, want;
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        a = 0x10000u + (x % 0x3F0000u);
        at = ROM + a + (i & 4u ? 0u : THROUGH);
        want = pattern(a & ~1u);
        switch (i & 3u) {
        case 0: if (R8(at) != (u8)(a & 1u ? want : want >> 8)) return 0; break;
        case 1:
            at &= ~3u; a &= ~3u;
            if (R32(at) != ((u32)pattern(a) << 16 | pattern(a + 2))) return 0;
            break;
        default: if (R16(at & ~1u) != (u16)want) return 0;
        }
    }
    *seed = x;
    return 1;
}

int main(u32 cpu)
{
    u32 last = 0, me = 0x4000u << cpu, seed = 0x1234567u + cpu;
    u32 src = 0, dst = 0, len = 0, i;
    volatile u32 *next = (volatile u32 *)0x2603D000u;   /* the FIFO's next word, for both */
    while (COMM(4 * cpu) != 0) ;                /* the 68000 has seen "M_OK" or "S_OK" */

    for (;;) {
        u32 cmd, par, val = 0, good = 1;
        while ((cmd = COMM(0)) == last) ;
        last = cmd;
        if (cmd == 0) continue;
        par = COMM(2);
        if (par & me) switch (cmd & 0xFF) {
        case OP_FIFO:                           /* read n words, 0: start at the source */
            if ((par & 0xFF) == 0) *next = dreq_src();
            for (i = par & 0xFF; i != 0; i--) {
                val = R16(SYS + 0x12);
                good &= (val == pattern(*next));
                *next += 2;
            }
            break;
        case OP_PEEK:   val = R16(SYS + (par & 0xFF)); break;
        case OP_DMA:
            src = dreq_src();
            dst = dreq_dst() | THROUGH;
            len = R16(SYS + 0x10);
            if (len == 0) len = 0x10000u;
            for (i = 0; i < 2 * len + 4; i += 2) R16(dst - 2 + i) = GUARD;
            (void)CHCR0;
            CHCR0 = 0x44E0u;
            DRCR0 = 0;
            SAR0 = SYS + 0x12;
            DAR0 = dst;
            TCR0 = len;
            DMAOR = 1;
            CHCR0 = 0x44E1u;
            break;
        case OP_DONE:
            for (i = 0; !(CHCR0 & 2u) && i < 100000u; i++) ;
            val = TCR0;
            good = (CHCR0 & 2u) && val == 0 && SAR0 == SYS + 0x12 && DAR0 == dst + 2 * len;
            good = good && R16(dst - 2) == GUARD && R16(dst + 2 * len) == GUARD;
            for (i = 0; i < len; i++) good = good && R16(dst + 2 * i) == pattern(src + 2 * i);
            CHCR0 = 0x44E0u;
            break;
        case OP_STOP:                           /* what came is right, the rest untouched */
            CHCR0 = 0x44E0u;
            val = TCR0;
            for (i = 0; i < len; i++)
                good = good && R16(dst + 2 * i) == (i < len - val ? pattern(src + 2 * i) : GUARD);
            break;
        case OP_ROMS:                           /* until the 68000 clears the parameter */
            CCR = 0x10; CCR = 0x01;
            while (COMM(2) != 0) {
                good = good && rom_reads(&seed);
                if (val < 0xFFFFu) val++;
            }
            break;
        default:        good = 0;
        }
        COMM(12 + 2 * cpu) = (u16)val;
        COMM(8 + 2 * cpu) = (u16)(good ? cmd : 0xEE00u | (cmd & 0xFFu));
    }
}
