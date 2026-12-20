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

#define VBLK      (VDP(10) & 0x8000u)
#define HBLK      (VDP(10) & 0x4000u)
#define FS        (VDP(10) & 1u)

enum { OP_PAL = 1, OP_PACKED, OP_DIRECT, OP_SHOW, OP_WAIT, OP_SPLIT, OP_MODE, OP_PLAY, OP_DMA };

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
        default:         good = 0;
        }
        COMM(8 + 2 * cpu) = (u16)(good ? cmd : 0xEE00u | (cmd & 0xFFu));
    }
}
