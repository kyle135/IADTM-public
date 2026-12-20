/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate4_sh2.c

  The SH-2s' half of the 32X Gate 4 test; sw/s32x_gate4.s is the 68000's. Both SH-2s run
  this program and take the 68000's commands from the communication words:

    comm 0  W  command: a running number in the high byte, the operation in the low byte
    comm 2  W  parameter: D14 the master does it, D15 the slave; D7-D0 a number
    comm 8, A  the command again, from the master and the slave, when it is done;
               H'EExx when something failed (xx: the operation, or 0 for an exception)
    comm C, E  the result of each

  They draw in the frame buffer that is not on show. hvl/s32x_gate4_tb.sv has the same
  pictures from the formulas below, written again there.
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
#define OVER      0x24020000u                   /* the overwrite image */
#define CANVAS    0x06010000u                   /* in the SDRAM, through the cache */
#define CCR       R8(0xFFFFFE92u)
#define SAR0      R32(0xFFFFFF80u)
#define DAR0      R32(0xFFFFFF84u)
#define TCR0      R32(0xFFFFFF88u)
#define CHCR0     R32(0xFFFFFF8Cu)
#define DMAOR     R32(0xFFFFFFB0u)
#define DRCR0     R8(0xFFFFFE71u)

#define VBLK      (VDP(10) & 0x8000u)
#define HBLK      (VDP(10) & 0x4000u)
#define FEN       (VDP(10) & 2u)
#define FS        (VDP(10) & 1u)

enum { OP_PEEK = 1, OP_PAL, OP_PACKED, OP_SHIFTED, OP_DIRECT, OP_FILLED, OP_MIXED, OP_SHOW, OP_WAIT,
       OP_SPLIT, OP_FIFO, OP_BLANK };

/* The pictures */
static inline u16 pal(u32 set, u32 i)    { return (u16)((i * 0x0B25u + set * 0x1357u) ^ i << 8); }
static inline u32 packed(u32 x, u32 y)   { return (x * 3 + y * 7 + (x * y >> 5)) & 255; }
static inline u16 direct(u32 x, u32 y)   { return (u16)((x * 0x0123u + y * 0x2F1Bu) ^ x << 7); }
static inline u32 run_less1(u32 y, u32 k)
{
    switch (y & 15) {
    case 0:  return (k * 5 + y) & 3;
    case 1:  return 255;
    default: return (y * 13 + k * 29) & 63;
    }
}
static inline u32 run_code(u32 y, u32 k) { return (y * 3 + k * 37) & 255; }
static inline u32 sprite(u32 n, u32 x, u32 y)
{
    return ((x * y + n) & 3) != 0 ? (0x80 + n * 4 + ((x ^ y) & 15)) & 255 : 0;
}

static void line(u32 y, u32 at) { R16(FB + 2 * y) = (u16)at; }

/* The whole screen in the SDRAM, then 16 bytes at a time by DMA; some of it read back */
static int draw_packed(void)
{
    u32 x, y, i, at = CANVAS, good = 1;
    for (y = 0; y < 224; y++) {
        for (x = 0; x < 320; x += 4, at += 4)
            R32(at) = packed(x, y) << 24 | packed(x + 1, y) << 16 | packed(x + 2, y) << 8 | packed(x + 3, y);
        line(y, 0x100 + y * 160);
    }
    (void)CHCR0;
    CHCR0 = 0;
    DRCR0 = 0;
    SAR0 = CANVAS;
    DAR0 = FB + 0x200;
    TCR0 = 224 * 320 / 4;
    DMAOR = 1;
    CHCR0 = 0x5E01u;                            /* auto request, 16 bytes, cycle steal */
    while (!(CHCR0 & 2u)) ;
    CHCR0 = 0;
    for (i = 0; i < 224 * 320; i += 92)
        good = good && R32(FB + 0x200 + i) == R32(CANVAS + i);
    return good;
}

/* 161 words a line, so that a shifted line has 320 dots; each SH-2 every other line */
static int draw_shifted(u32 cpu)
{
    u32 x, y, good = 1;
    for (y = cpu; y < 224; y += 2) {
        u32 at = 0x100 + y * 161;
        line(y, at);
        for (x = 0; x < 322; x += 2) R16(FB + 2 * at + x) = (u16)(packed(x, y) << 8 | packed(x + 1, y));
        good = good && R16(FB + 2 * y) == (u16)at && R8(FB + 2 * at + 321) == packed(321, y);
    }
    return good;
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

/* A backdrop by the fill unit, a page a line, and 32 sprites with transparent dots */
static int draw_filled(void)
{
    u32 n, x, y, good = 1;
    for (y = 0; y < 224; y++) {
        u32 at = (y + 1) << 8 | 0x60;
        while (FEN) ;
        VDP(4) = 255;
        VDP(6) = (u16)at;
        VDP(8) = (u16)((y & 255) << 8 | ((y + 0x55) & 255));
        while (FEN) ;
        good = good && VDP(6) == at;            /* around the page and back */
        line(y, (y + 1) << 8 | 0x20);
    }
    for (n = 0; n < 32; n++) {
        u32 left = (n * 37 % 150) * 2;
        for (y = 0; y < 16; y++) {
            u32 at = 2 * ((n * 6 + y + 1) << 8 | 0x20);
            switch (n % 3) {
            case 0:
                for (x = 0; x < 16; x += 2)
                    R16(OVER + at + left + x) = (u16)(sprite(n, x, y) << 8 | sprite(n, x + 1, y));
                break;
            case 1:                             /* bytes of 0 are dropped without it */
                for (x = 0; x < 16; x++) R8(FB + at + left + 1 + x) = (u8)sprite(n, x, y);
                break;
            default:
                for (x = 0; x < 16; x += 4)
                    R32(OVER + at + (left & ~3u) + x) = sprite(n, x, y) << 24 | sprite(n, x + 1, y) << 16 |
                                                        sprite(n, x + 2, y) << 8 | sprite(n, x + 3, y);
            }
        }
    }
    return good;
}

/* Lines 0-79 packed pixel (the master's), 80-149 direct colour, the rest run length */
static void draw_mixed(u32 cpu)
{
    u32 x, y, k;
    if (cpu == 0) {
        for (y = 0; y < 80; y++) {
            u32 at = 0x100 + y * 160;
            line(y, at);
            for (x = 0; x < 320; x += 2) R16(FB + 2 * at + x) = (u16)(packed(x, y) << 8 | packed(x + 1, y));
        }
        return;
    }
    for (y = 80; y < 224; y++) {
        u32 at = 13056 + (y - 80) * 320;
        line(y, at);
        if (y < 150)
            for (x = 0; x < 320; x++) R16(FB + 2 * (at + x)) = direct(x, y);
        else
            for (x = 0, k = 0; x < 320; x += run_less1(y, k) + 1, k++)
                R16(FB + 2 * (at + k)) = (u16)(run_less1(y, k) << 8 | run_code(y, k));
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

/* 32 words written without a pause, and a word read at once after them */
static __attribute__((noinline)) u16 burst(volatile u32 *p, u32 v, volatile u16 *after)
{
    p[0] = v; p[1] = v; p[2]  = v; p[3]  = v; p[4]  = v; p[5]  = v; p[6]  = v; p[7]  = v;
    p[8] = v; p[9] = v; p[10] = v; p[11] = v; p[12] = v; p[13] = v; p[14] = v; p[15] = v;
    return *after;
}

int main(u32 cpu)
{
    u32 last = 0, me = 0x4000u << cpu, i;
    while (COMM(4 * cpu) != 0) ;                /* the 68000 has seen "M_OK" or "S_OK" */
    CCR = 0x10; CCR = 0x01;

    for (;;) {
        u32 cmd, par, val = 0, good = 1;
        while ((cmd = COMM(0)) == last) ;
        last = cmd;
        if (cmd == 0) continue;
        par = COMM(2);
        if (par & me) switch (cmd & 0xFF) {
        case OP_PEEK:    val = VDP(par & 0x0E); break;
        case OP_PAL:
            for (i = 0; i < 256; i++) R16(PALETTE + 2 * i) = pal(par & 0xFF, i);
            for (i = 0; i < 256; i++) good = good && R16(PALETTE + 2 * i) == pal(par & 0xFF, i);
            break;
        case OP_PACKED:  good = draw_packed(); break;
        case OP_SHIFTED: good = draw_shifted(cpu); break;
        case OP_DIRECT:  draw_direct(cpu); break;
        case OP_FILLED:  good = draw_filled(); break;
        case OP_MIXED:   draw_mixed(cpu); break;
        case OP_SHOW:    good = show(par); break;
        case OP_WAIT:                           /* to the start of the n-th V blank from now */
            for (i = par & 0xFF; i != 0; i--) {
                while (VBLK) ;
                while (!VBLK) ;
            }
            break;
        case OP_SPLIT:                          /* n frames with two changes in the picture */
            for (i = par & 0xFF; i != 0; i--) {
                while (VBLK) ;
                while (HBLK) ;                  /* line 0 */
                wait_lines(79);
                VDP(0) = 0x82;
                wait_lines(70);
                VDP(0) = 0x03;
                while (!VBLK) ;
                VDP(0) = 0x01;
            }
            break;
        case OP_FIFO: {                         /* H'4006 shows them, and a read waits */
            volatile u32 *p = (volatile u32 *)(FB + 0x1FF00u);
            (void)burst(p, 1, &R16(SYS + 6));   /* this one fills the cache */
            good = !(burst(p, 2, &R16(SYS + 6)) & 0x4000u);
            while (!(R16(SYS + 6) & 0x4000u)) ;
            good = good && !(R16(SYS + 6) & 0x8000u);
            good = good && burst(p, 3, (volatile u16 *)p + 31) == 3;
            break;
        }
        case OP_BLANK:                          /* blank mode: the buffers swap at once */
            while (VBLK) ;
            VDP(0) = 0;
            wait_lines(2);
            for (i = 0; i < 4; i++) {
                u32 fs = FS ^ 1;
                VDP(10) = (u16)fs;
                good = good && FS == fs && !VBLK;
            }
            break;
        default:         good = 0;
        }
        COMM(12 + 2 * cpu) = (u16)val;
        COMM(8 + 2 * cpu) = (u16)(good ? cmd : 0xEE00u | (cmd & 0xFFu));
    }
}
