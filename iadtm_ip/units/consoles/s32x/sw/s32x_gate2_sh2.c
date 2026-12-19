/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate2_sh2.c

  The SH-2s' half of the 32X Gate 2 test; sw/s32x_gate2.s is the 68000's. Both SH-2s run
  this program and take the 68000's commands from the communication words:

    comm 0  W  command: a running number in the high byte, the operation in the low byte
    comm 2  W  parameter
    comm 8, A  the command again, from the master and the slave, when it is done;
               H'EExx when something failed (xx: the operation, or 0 for a bad interrupt)
    comm C, E  a value for each before the command, and its result after it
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
#define CCR       R8(0xFFFFFE92u)

enum { OP_SELF = 1, OP_XOR, OP_PEEK, OP_POKE, OP_SR, OP_CLEAR, OP_COUNT, OP_LOG, OP_ROM, OP_STRESS };

/* Kept by the interrupt handler, per SH-2, always through the cache */
struct seen {
    volatile u32 count[16];                     /* by level */
    volatile u32 n;                             /* entries in log */
    volatile u16 log[64];                       /* levels in the order they came */
};
#define SEEN(cpu) ((struct seen *)(0x2603C000u + 0x400u * (cpu)))

static inline u32 get_sr(void) { u32 v; __asm__("stc sr,%0" : "=r"(v)); return v; }
static inline void set_sr(u32 v) { __asm__ volatile("ldc %0,sr" : : "r"(v)); }
static inline u32 get_vbr(void) { u32 v; __asm__("stc vbr,%0" : "=r"(v)); return v; }
static inline u32 cpu_id(void) { return (R16(0xFFFFFFE2u) >> 15) & 1u; }

/* Called by every interrupt and exception; level 0 is one that should not come */
void isr(u32 level, u32 sr)
{
    u32 cpu = cpu_id();
    struct seen *s = SEEN(cpu);
    if (level == 0 || ((sr >> 4) & 15u) != level) {
        COMM(8 + 2 * cpu) = 0xEE00;
        for (;;) ;
    }
    s->count[level]++;
    if (s->n < 64) s->log[s->n++] = (u16)level;
    R16(SYS + 0x14 + (14 - level)) = 0;         /* its clear register... */
    (void)R16(SYS + 0x14 + (14 - level));       /* ...and wait for the write */
}

static u32 step(u32 x) { return x ^ (x << 13) ^ (x >> 7) ^ 0x1234567u; }

/* Both SH-2s at once: each fills its own 8 KB in longwords, words and bytes, through the
   cache; then they meet, and each reads both areas, through the cache and around it. */
static int stress(u32 cpu, u32 seed)
{
    volatile u32 *meet = (volatile u32 *)0x2603D000u;
    u32 mine = 0x06010000u + 0x10000u * cpu;
    u32 x = seed + cpu, i, k;
    for (i = 0; i < 2048; i++, x = step(x)) {
        u32 a = mine + 4 * i;
        switch (i % 4) {
        case 0: case 1: R32(a) = x; break;
        case 2: R16(a) = (u16)(x >> 16); R16(a + 2) = (u16)x; break;
        default:
            R8(a + 1) = (u8)(x >> 16); R8(a) = (u8)(x >> 24);
            R8(a + 3) = (u8)x; R8(a + 2) = (u8)(x >> 8);
        }
    }
    meet[cpu] = seed;
    while (meet[1 - cpu] != seed) ;
    CCR = 0x10; CCR = 0x01;
    for (k = 0; k < 4; k++) {
        u32 who = (k ^ cpu) & 1u, a = 0x06010000u + 0x10000u * who + (k & 2u ? THROUGH : 0u);
        for (i = 0, x = seed + who; i < 2048; i++, x = step(x))
            if (R32(a + 4 * i) != x) return 0;
    }
    return 1;
}

int main(u32 cpu)
{
    struct seen *s = SEEN(cpu);
    u32 last = 0, i;
    int ok = (cpu_id() == cpu) && (get_vbr() == 0x06000000u + 0x400u * cpu) && ((get_sr() >> 4 & 15u) == 15u);
    for (i = 0; i < 16; i++) s->count[i] = 0;
    s->n = 0;
    while (COMM(4 * cpu) != 0) ;                /* the 68000 has seen "M_OK" or "S_OK" */

    for (;;) {
        u32 cmd, par, val, good = 1, me = 0x4000u << cpu;
        while ((cmd = COMM(0)) == last) ;
        last = cmd;
        if (cmd == 0) continue;
        par = COMM(2);
        val = COMM(12 + 2 * cpu);
        switch (cmd & 0xFF) {
        case OP_SELF:   good = ok; val = R16(SYS); break;
        case OP_XOR:                            /* by bytes: comm words take them */
            val = par ^ (cpu ? 0x5A5Au : 0xA5A5u);
            R8(SYS + 0x2D + 2 * cpu) = (u8)val;
            R8(SYS + 0x2C + 2 * cpu) = (u8)(val >> 8);
            break;
        case OP_PEEK:   if (par & me) val = R16(SYS + (par & 0xFF)); break;
        case OP_POKE:   if (par & me) R16(SYS + (par & 0xFF)) = (u16)val; break;
        case OP_SR:     set_sr((par & 15u) << 4); break;
        case OP_CLEAR:  for (i = 0; i < 16; i++) s->count[i] = 0;
                        s->n = 0; break;
        case OP_COUNT:  val = s->count[par & 15u]; break;
        case OP_LOG:    val = s->log[par & 63u]; break;
        case OP_ROM:                            /* the master alone at the end, for the times */
            val = R16(0x22000000u + par * 2u + 2 * cpu);
            if (!cpu) for (i = 0; i < 32; i++) good &= (R16(0x22000000u + par * 2u) == val);
            break;
        case OP_STRESS: good = stress(cpu, par * 0x10001u); break;
        default:        good = 0;
        }
        if ((cmd & 0xFF) != OP_XOR) COMM(12 + 2 * cpu) = (u16)val;
        COMM(8 + 2 * cpu) = (u16)(good ? cmd : 0xEE00u | (cmd & 0xFFu));
    }
}
