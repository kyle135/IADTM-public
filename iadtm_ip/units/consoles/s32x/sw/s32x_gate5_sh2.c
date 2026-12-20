/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate5_sh2.c

  The SH-2s' half of the 32X Gate 5 test; sw/s32x_gate5.s is the 68000's. Both SH-2s run
  this program and take the 68000's commands from the communication words:

    comm 0  W  command: a running number in the high byte, the operation in the low byte
    comm 2  W  parameter: D14 the master does it, D15 the slave; D7-D0 a number
    comm 8, A  the command again, from the master and the slave, when it is done;
               H'EExx when something failed (xx: the operation, or 0 for an exception)
    comm C, E  the result of each

  hvl/s32x_gate5_tb.sv has the same pictures and pulse widths from the formulas below,
  written again there.

  OP_SCI is run by both at once: they trade bytes over the serial link the 32X has between
  them (each TxD to the other's RxD, SCK shared), and each checks what it got. They keep
  step with each other by their result words, comm C and E, which count the steps done:
  6 when all is done. The three parts:
    1  asynchronous, 8 bits, even parity, 2 stops, the fastest rate: 16 bytes each way at
       once, by polling SSR
    2  asynchronous, 7 bits, odd parity, 2 stops, n = 1, BRR = 1: 8 bytes each way at once,
       by the TXI, RXI, TEI and ERI interrupts at level 7
    3  clocked: the master's DMA channel 0 sends 64 bytes at TXI on its own clock, the
       slave's channel 0 takes them at RXI on that clock from SCK
---------------------------------------------------------------------------------------*/
typedef unsigned char  u8;
typedef unsigned short u16;
typedef unsigned int   u32;

#define R16(a)    (*(volatile u16 *)(a))
#define R8(a)     (*(volatile u8 *)(a))
#define R32(a)    (*(volatile u32 *)(a))
#define SYS       0x20004000u
#define COMM(n)   R16(SYS + 0x20 + (n))
#define VDP(n)    R16(0x20004100u + (n))
#define PALETTE   0x20004200u
#define FB        0x24000000u
#define PWM(n)    R16(SYS + 0x30 + (n))
#define THROUGH   0x20000000u
#define SAR1      R32(0xFFFFFF90u)
#define DAR1      R32(0xFFFFFF94u)
#define TCR1      R32(0xFFFFFF98u)
#define CHCR1     R32(0xFFFFFF9Cu)
#define DMAOR     R32(0xFFFFFFB0u)
#define DRCR1     R8(0xFFFFFE72u)
#define CCR       R8(0xFFFFFE92u)
#define SMR       R8(0xFFFFFE00u)
#define BRR       R8(0xFFFFFE01u)
#define SCR       R8(0xFFFFFE02u)
#define TDR       R8(0xFFFFFE03u)
#define SSR       R8(0xFFFFFE04u)
#define RDR       R8(0xFFFFFE05u)
#define IPRB      R16(0xFFFFFE60u)
#define VCRA      R16(0xFFFFFE62u)
#define VCRB      R16(0xFFFFFE64u)
#define SAR0      R32(0xFFFFFF80u)
#define DAR0      R32(0xFFFFFF84u)
#define TCR0      R32(0xFFFFFF88u)
#define CHCR0     R32(0xFFFFFF8Cu)
#define DRCR0     R8(0xFFFFFE71u)

#define VBLK      (VDP(10) & 0x8000u)
#define HBLK      (VDP(10) & 0x4000u)
#define FS        (VDP(10) & 1u)

enum { OP_PAL = 1, OP_PACKED, OP_DIRECT, OP_SHOW, OP_WAIT, OP_SPLIT, OP_MODE, OP_PLAY, OP_DMA, OP_SCI };

#define SAMPLES   200u

/* The pictures and the sound */
static inline u16 pal(u32 set, u32 i)    { return (u16)((i * 0x0B25u + set * 0x1357u) ^ i << 8); }
static inline u32 packed(u32 x, u32 y)   { return (x * 3 + y * 7 + (x * y >> 5)) & 255; }
static inline u16 direct(u32 x, u32 y)   { return (u16)((x * 0x0123u + y * 0x2F1Bu) ^ x << 7); }
static inline u32 left(u32 k)            { return 1 + k * 37 % 1040; }
static inline u32 right(u32 k)           { return 1 + (k * 91 + 500) % 1040; }

static void line(u32 y, u32 at) { R16(FB + 2 * y) = (u16)at; }

static void draw_packed(void)
{
    u32 x, y;
    for (y = 0; y < 224; y++) {
        u32 at = 0x100 + y * 160;
        line(y, at);
        for (x = 0; x < 320; x += 2) R16(FB + 2 * at + x) = (u16)(packed(x, y) << 8 | packed(x + 1, y));
    }
}

/* 204 lines fill the buffer; below them the last ones again, upside down */
static void draw_direct(u32 cpu)
{
    u32 x, y;
    for (y = cpu; y < 224; y += 2) {
        u32 at = 0x100 + 320 * (y < 204 ? y : 407 - y);
        line(y, at);
        if (y < 204)
            for (x = 0; x < 320; x += 2) R32(FB + 2 * at + 2 * x) = (u32)direct(x, y) << 16 | direct(x + 1, y);
    }
}

/* Put the other buffer on show in the next V blank; how = D7 PRI, D2 SFT, D1-D0 mode */
static int show(u32 how)
{
    u32 fs = FS ^ 1, blank = (VDP(0) & 3u) == 0;
    while (VBLK) ;
    VDP(10) = (u16)fs;
    if ((FS == fs) != blank) return 0;          /* in the picture only from blank mode */
    while (!VBLK) ;
    if (FS != fs) return 0;
    VDP(2) = (u16)(how >> 2 & 1);
    VDP(0) = (u16)(how & 0x83u);
    return VDP(0) == (0x8000u | (how & 0x83u));
}

static void wait_lines(u32 n)                   /* n lines on, after an H blank */
{
    for (; n != 0; n--) {
        while (!HBLK) ;
        while (HBLK) ;
    }
}

/* Into both FIFOs, a pair as soon as there is room */
static void play(void)
{
    u32 k;
    PWM(2) = 1047;
    PWM(0) = 0x0105;
    for (k = 0; k < SAMPLES; k++) {
        while ((PWM(4) | PWM(6)) & 0x8000u) ;
        PWM(4) = (u16)left(k);
        PWM(6) = (u16)right(k);
    }
    while (!(PWM(8) & 0x4000u)) ;
}

/* DMA channel 1 writes a pair at each request, as Sega's manual sets it (5.3) */
static int play_dma(void)
{
    static u32 pairs[SAMPLES];
    u32 k, good;
    for (k = 0; k < SAMPLES; k++) pairs[k] = left(k) << 16 | right(k);
    (void)CHCR1;
    CHCR1 = 0x18E0u;
    DRCR1 = 0;
    SAR1 = (u32)pairs;
    DAR1 = SYS + 0x34;
    TCR1 = SAMPLES;
    DMAOR = 1;
    CHCR1 = 0x18E1u;
    PWM(0) = 0x0185;                            /* TM = 1, RTP: a request each cycle */
    while (!(CHCR1 & 2u)) ;
    good = TCR1 == 0 && SAR1 == (u32)(pairs + SAMPLES) && DAR1 == SYS + 0x34;
    CHCR1 = 0;
    PWM(0) = 0x0105;
    while (!(PWM(8) & 0x4000u)) ;
    return good;
}

/* The serial link. Everything the two share is in the SDRAM through the cache. */
#define N_ASYNC   16u
#define N_INT     8u
#define N_SYNC    64u
#define V_ERI     0x60u                         /* vectors in the program's own tables */
#define V_RXI     0x61u
#define V_TXI     0x62u
#define V_TEI     0x63u
#define SPIN      400000u

struct link {
    u32 sent, rcvd, tend, err;
    u8  got[N_SYNC];
};
#define LINK(c)   ((volatile struct link *)(0x26020000u + 0x100u * (c)))
#define SBUF      ((volatile u8 *)0x26021000u)  /* the master's bytes for part 3 */

static inline u8 byte(u32 cpu, u32 k, u32 part) { return (u8)(k * 29u + cpu * 101u + part * 57u + 7u); }

static void set_sr(u32 v) { __asm__ volatile ("ldc %0,sr" : : "r" (v)); }

/* Step s done; wait for the other */
static int step(u32 cpu, u32 s)
{
    u32 t;
    COMM(12 + 2 * cpu) = (u16)s;
    for (t = SPIN; COMM(14 - 2 * cpu) < s; t--) if (t == 0) return 0;
    return 1;
}

/* SCR = 0, then the format, the rate, and the bit time the manual asks for (13.2.8) */
static void sci_init(u32 smr, u32 brr)
{
    u32 i;
    SCR = 0;
    SMR = (u8)smr;
    BRR = (u8)brr;
    for (i = 0; i < 64; i++) __asm__ volatile ("nop");
}

/* Part 1: both send and take N_ASYNC bytes at once, by polling */
static int sci_poll(u32 cpu)
{
    volatile struct link *me = LINK(cpu);
    u32 sent = 0, rcvd = 0, t, k, s;
    sci_init(0x28, 0);                          /* 8 bits, even parity, 2 stops, n = 0 */
    SCR = 0x30;                                 /* TE, RE */
    if (!step(cpu, 1)) return 0;
    for (t = SPIN; sent < N_ASYNC || rcvd < N_ASYNC; t--) {
        if (t == 0) return 0;
        if (sent < N_ASYNC && (SSR & 0x80u)) { TDR = byte(cpu, sent++, 1); SSR = 0x78; }
        s = SSR;
        if (s & 0x38u) return 0;                /* ORER, FER, PER */
        if (s & 0x40u) { me->got[rcvd++] = RDR; SSR = 0xB8; }
    }
    for (t = SPIN; !(SSR & 0x04u); t--) if (t == 0) return 0;
    for (k = 0; k < N_ASYNC; k++) if (me->got[k] != byte(cpu ^ 1, k, 1)) return 0;
    return SSR == 0x84u;                        /* TDRE and TEND, nothing else */
}

/* Part 2: the same by interrupts, 7 bits; TEI ends sending */
static inline void txi(u32 cpu)
{
    volatile struct link *me = LINK(cpu);
    if (SSR & 0x80u) {
        if (me->sent < N_INT) { TDR = byte(cpu, me->sent, 2) & 0x7Fu; me->sent++; SSR = 0x78; }
        else SCR = (u8)((SCR & ~0x80u) | 0x04u); /* TIE off, TEIE on */
    }
}
static inline void rxi(u32 cpu)
{
    volatile struct link *me = LINK(cpu);
    if (SSR & 0x40u) { me->got[me->rcvd++] = RDR; SSR = 0xB8; }
}
static inline void tei(u32 cpu) { LINK(cpu)->tend = 1; SCR = (u8)(SCR & ~0x04u); }
static inline void eri(u32 cpu) { LINK(cpu)->err = SSR; SSR = 0xC0; SCR = 0; }
#define HANDLERS(c) \
    __attribute__((interrupt_handler)) void txi##c(void) { txi(c); } \
    __attribute__((interrupt_handler)) void rxi##c(void) { rxi(c); } \
    __attribute__((interrupt_handler)) void tei##c(void) { tei(c); } \
    __attribute__((interrupt_handler)) void eri##c(void) { eri(c); }
HANDLERS(0)
HANDLERS(1)

static int sci_irq(u32 cpu)
{
    volatile struct link *me = LINK(cpu);
    volatile u32 *vec = (volatile u32 *)(0x26000000u + 0x400u * cpu);  /* the table VBR has */
    u32 t, k;
    me->sent = me->rcvd = me->tend = me->err = 0;
    vec[V_ERI] = (u32)(cpu ? eri1 : eri0);
    vec[V_RXI] = (u32)(cpu ? rxi1 : rxi0);
    vec[V_TXI] = (u32)(cpu ? txi1 : txi0);
    vec[V_TEI] = (u32)(cpu ? tei1 : tei0);
    VCRA = (u16)(V_ERI << 8 | V_RXI);
    VCRB = (u16)(V_TXI << 8 | V_TEI);
    IPRB = (u16)(IPRB & 0x0FFFu) | 0x7000u;
    sci_init(0x79, 1);                          /* 7 bits, odd parity, 2 stops, n = 1 */
    SCR = 0x70;                                 /* RIE, TE, RE */
    if (!step(cpu, 2)) return 0;
    set_sr(0x60);                               /* level 7 and up */
    SCR = 0xF0;                                 /* TIE: TXI at once, TDRE is 1 */
    for (t = SPIN; me->rcvd < N_INT || !me->tend; t--) if (t == 0 || me->err) break;
    set_sr(0xF0);
    SCR = 0;
    IPRB = (u16)(IPRB & 0x0FFFu);
    if (me->rcvd != N_INT || !me->tend || me->err || me->sent != N_INT) return 0;
    for (k = 0; k < N_INT; k++) if (me->got[k] != (byte(cpu ^ 1, k, 2) & 0x7Fu)) return 0;
    return step(cpu, 3);
}

/* Part 3: clocked, by DMA at both ends; the slave is ready first */
static int sci_dma(u32 cpu)
{
    volatile struct link *me = LINK(cpu);
    u32 t, k;
    sci_init(0x80, 0);                          /* clocked, n = 0, BRR = 0: 8 clocks a bit */
    (void)CHCR0;
    CHCR0 = 0;
    DMAOR = 1;
    if (cpu) {
        for (k = 0; k < N_SYNC; k++) me->got[k] = 0;
        DRCR0 = 1;                              /* RXI */
        SAR0 = 0xFFFFFE05u;
        DAR0 = (u32)me->got;
        TCR0 = N_SYNC;
        CHCR0 = 0x4001u;                        /* destination up, bytes, cycle steal, DE */
        SCR = 0x52;                             /* RIE, RE, clock in on SCK */
        if (!step(cpu, 4)) return 0;
    } else {
        for (k = 0; k < N_SYNC; k++) SBUF[k] = byte(0, k, 3);
        DRCR0 = 2;                              /* TXI */
        SAR0 = (u32)SBUF;
        DAR0 = 0xFFFFFE03u;
        TCR0 = N_SYNC;
        CHCR0 = 0x1001u;                        /* source up */
        if (!step(cpu, 4)) return 0;
        SCR = 0xA0;                             /* TIE, TE, the clock out */
    }
    for (t = SPIN; !(CHCR0 & 2u); t--) if (t == 0) return 0;
    if (!cpu) for (t = SPIN; !(SSR & 0x04u); t--) if (t == 0) return 0;
    if (TCR0 != 0 || (SSR & 0x38u)) return 0;
    CHCR0 = 0;
    SCR = 0;
    if (cpu) for (k = 0; k < N_SYNC; k++) if (me->got[k] != byte(0, k, 3)) return 0;
    return step(cpu, 5);
}

static int sci(u32 cpu)
{
    return sci_poll(cpu) && sci_irq(cpu) && sci_dma(cpu) && step(cpu, 6);
}

int main(u32 cpu)
{
    u32 last = 0, me = 0x4000u << cpu, i;
    while (COMM(4 * cpu) != 0) ;                /* the 68000 has seen "M_OK" or "S_OK" */
    CCR = 0x10; CCR = 0x01;

    for (;;) {
        u32 cmd, par, good = 1;
        while ((cmd = COMM(0)) == last) ;
        last = cmd;
        if (cmd == 0) continue;
        par = COMM(2);
        if (par & me) switch (cmd & 0xFF) {
        case OP_PAL:
            for (i = 0; i < 256; i++) R16(PALETTE + 2 * i) = pal(par & 0xFF, i);
            break;
        case OP_PACKED:  draw_packed(); break;
        case OP_DIRECT:  draw_direct(cpu); break;
        case OP_SHOW:    good = show(par); break;
        case OP_WAIT:                           /* to the start of the n-th V blank from now */
            for (i = par & 0xFF; i != 0; i--) {
                while (VBLK) ;
                while (!VBLK) ;
            }
            break;
        case OP_SPLIT:                          /* two frames, PRI = 1 from line 112 on */
            for (i = 0; i < 2; i++) {
                while (VBLK) ;
                while (HBLK) ;                  /* line 0 */
                wait_lines(111);
                VDP(0) = (u16)(0x80u | (par & 3u));
                while (!VBLK) ;
                VDP(0) = (u16)(par & 3u);
            }
            break;
        case OP_MODE:    VDP(0) = (u16)(par & 0x83u); break;
        case OP_PLAY:    play(); break;
        case OP_DMA:     good = play_dma(); break;
        case OP_SCI:     good = sci(cpu); break;
        default:         good = 0;
        }
        COMM(8 + 2 * cpu) = (u16)(good ? cmd : 0xEE00u | (cmd & 0xFFu));
    }
}
