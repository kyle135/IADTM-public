/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_demo_sh2.c

  The SH-2s' half of the 32X demo; sw/s32x_demo.s is the 68000's and says what it shows.

  Picture: a 128 x 128 texture, turned and zoomed, in packed pixels of 256 colours. The
  master draws lines 0 to 111 and the slave 112 to 223 into the hidden buffer, two dots at
  a time; the buffers change in V blank. Each picture is a function of the ones before and
  of the pad alone, so two machines of different speed show the same pictures. Colours
  from 224 up have the through bit: they are in front of the Mega Drive's text.
  Sound: the slave's PWM interrupt, every third sample at 21,998 Hz: a bass on both sides,
  a melody on the left and its echo on the right.

    comm 0  the boot ROMs' words, then 0
    comm 8  68000 -> SH-2s: the pad, 0000 0000 SACB RLDU, 1 = pressed
    comm A  master -> 68000: pictures shown
    comm C  slave -> 68000: the bar of the music
---------------------------------------------------------------------------------------*/
typedef unsigned char  u8;
typedef unsigned short u16;
typedef unsigned int   u32;

#define R16(a)    (*(volatile u16 *)(a))
#define R8(a)     (*(volatile u8 *)(a))
#define SYS       0x20004000u
#define COMM(n)   R16(SYS + 0x20 + (n))
#define VDP(n)    R16(0x20004100u + (n))
#define PALETTE   0x20004200u
#define FB        0x24000000u
#define PWM(n)    R16(SYS + 0x30 + (n))
#define CCR       R8(0xFFFFFE92u)
#define UNCACHED(v) (*(volatile __typeof__(v) *)((u32)&(v) | 0x20000000u))

#define CYCLE     1047                  /* 23.011 MHz / 1,046 = 21,998 Hz */
#define STEP      2750                  /* Samples in a sixteenth: 120 beats a minute */

static u8  texture[128 * 128];
static struct { int u, v, du, dv; u32 number; } job;   /* The picture to draw, 16.16 */
static u32 slave_did;

/* A quarter of a sine, 64 steps, x 256 */
static const u16 quarter[65] = {
      0,   6,  13,  19,  25,  31,  38,  44,  50,  56,  62,  68,  74,  80,  86,  92,
     98, 104, 109, 115, 121, 126, 132, 137, 142, 147, 152, 157, 162, 167, 172, 177,
    181, 185, 190, 194, 198, 202, 206, 209, 213, 216, 220, 223, 226, 229, 231, 234,
    237, 239, 241, 243, 245, 247, 248, 250, 251, 252, 253, 254, 255, 255, 256, 256, 256 };
static int sine(u32 a)
{
    u32 q = a & 63;
    switch (a >> 6 & 3) {
    case 0:  return quarter[q];
    case 1:  return quarter[64 - q];
    case 2:  return -(int)quarter[q];
    default: return -(int)quarter[64 - q];
    }
}

/*--- picture ------------------------------------------------------------------------*/
static void colours(u32 set)
{
    u32 i;
    for (i = 0; i < 256; i++) {
        u32 l = i & 31, r, g, b, c = i >> 5;    /* eight ramps of 32 */
        c = (c + set) % 7 + 1;
        if (i >= 224) c = 7;
        r = (c & 1) ? l : l >> 2;
        g = (c & 2) ? l : l >> 2;
        b = (c & 4) ? l : l >> 1;
        R16(PALETTE + 2 * i) = (u16)((i >= 224 ? 0x8000u : 0) | b << 10 | g << 5 | r);
    }
}

static void make_texture(void)
{
    int x, y;
    for (y = 0; y < 128; y++) for (x = 0; x < 128; x++) {
        int dx = x - 64, dy = y - 64, d = dx * dx + dy * dy, c;
        if (d >= 400 && d < 676) c = 224 + 8 + ((d - 400) * 23 / 276);      /* the ring */
        else if (d < 400) c = 96 + 31 - d * 24 / 400;                       /* the disc */
        else c = ((x >> 4 ^ y >> 4) & 1 ? 0 : 32) + 4 + ((x ^ y) & 15);     /* the tiles */
        if (x < 2 || y < 2) c = 64 + 24;
        texture[y * 128 + x] = (u8)c;
    }
}

static void lines(void)                 /* both buffers' line tables */
{
    u32 y;
    for (y = 0; y < 256; y++) R16(FB + 2 * y) = (u16)(0x100 + (y < 224 ? y : 223) * 160);
}

static void draw(u32 from)              /* 112 lines */
{
    int du = UNCACHED(job.du), dv = UNCACHED(job.dv);
    int u0 = UNCACHED(job.u) - dv * (int)from, v0 = UNCACHED(job.v) + du * (int)from;
    volatile u16 *out = (volatile u16 *)(FB + 0x200 + from * 320);
    u32 y, x;
    for (y = 0; y < 112; y++) {
        int u = u0, v = v0;
        for (x = 160; x != 0; x--) {
            u32 c = texture[(v >> 9 & 0x3F80) | (u >> 16 & 127)];
            *out++ = (u16)(c << 8 | c);
            u += 2 * du;
            v += 2 * dv;
        }
        u0 -= dv;
        v0 += du;
    }
}

static void show(void)
{
    u16 next = (u16)((VDP(10) & 1) ^ 1);
    VDP(10) = next;
    while ((VDP(10) & 1) != next) ;
}

static void master(void)
{
    u32 turn = 0, zoom = 64, set = 0, was = 0, n = 0;
    int speed = 1, across = 0, down = 0;

    R8(SYS) = 0x80;                     /* FM: the VDP is the SH-2s' */
    while (!(R8(SYS) & 0x80)) ;
    make_texture();
    VDP(0) = 0;
    colours(0);
    lines(); show(); lines();
    for (;;) {
        u32 pad = COMM(8), hit = pad & ~was;
        int s, c, z;
        was = pad;
        if (pad & 0x01) down -= 0x18000;
        if (pad & 0x02) down += 0x18000;
        if (pad & 0x04) across -= 0x18000;
        if (pad & 0x08) across += 0x18000;
        if (hit & 0x40) speed = speed == 3 ? -2 : speed + 1;    /* A */
        if (hit & 0x10) set++;                                  /* B: other colours */
        if (hit & 0x80) { speed = 1; across = down = 0; set = 0; }  /* Start */
        if (!(pad & 0x20)) zoom++;                              /* C: hold the zoom */
        turn += (u32)speed;

        z = 300 + sine(zoom);                                   /* 44 to 556 */
        s = sine(turn & 255) * z;                               /* 16.16, 1.0 = 65,536 */
        c = sine((turn + 64) & 255) * z;
        UNCACHED(job.du) = c;
        UNCACHED(job.dv) = s;
        UNCACHED(job.u) = (64 << 16) + across - 160 * c + 112 * s;
        UNCACHED(job.v) = (64 << 16) + down - 160 * s - 112 * c;
        UNCACHED(job.number) = ++n;
        draw(0);
        while (UNCACHED(slave_did) != n) ;
        if (hit & 0x90) colours(set);
        show();
        if (n == 1) VDP(0) = 1;                                 /* packed pixels, behind */
        COMM(10) = (u16)n;
    }
}

/*--- sound --------------------------------------------------------------------------*/
/* Phase steps for A2 up, 32-bit: 2^32 * 110 Hz / 21,998 */
static const u32 pitch[13] = { 21476877, 22753958, 24106977, 25540451, 27059164, 28668185, 30372882,
                               32178945, 34092401, 36119637, 38267417, 40542910, 42953710 };
static const u8 tune[64] = {    /* semitones above A3, 255: hold */
    12, 255, 15, 19, 24, 255, 19, 15, 12, 255, 15, 19, 22, 255, 19, 15,
     8, 255, 12, 15, 20, 255, 15, 12,  8, 255, 12, 15, 19, 255, 15, 12,
     3, 255,  7, 10, 15, 255, 10,  7,  3, 255,  7, 10, 14, 255, 10,  7,
    10, 255, 14, 17, 22, 255, 17, 14, 11, 255, 14, 17, 20, 255, 17, 14 };
static const u8 bass[4] = { 0, 8, 3, 10 };

static u32 at, step, p_lead, p_bass, d_lead, d_bass, loud;
static short echo[2048];

static u32 note(u32 n) { u32 o = n / 12; return pitch[n % 12] << o; }

void isr(u32 level, u32 sr)
{
    u32 k;
    (void)sr;
    if (level != 6) { COMM(14) = (u16)(0xEE00u | level); for (;;) ; }
    R16(SYS + 0x1C) = 0;                /* clear the PWM interrupt */
    for (k = 0; k < 3; k++) {
        int b, l, e;
        if (at % STEP == 0) {
            u32 t = tune[step & 63];
            if (t != 255) { d_lead = note(t) << 1; loud = 160 << 8; }
            d_bass = note(bass[step >> 4 & 3]);
            if ((step & 15) == 0) COMM(12) = (u16)(step >> 4);
            step++;
        }
        at++;
        p_lead += d_lead;
        p_bass += d_bass;
        loud -= loud >> 12;
        b = (int)(p_bass >> 24);                        /* a triangle, +-96 */
        b = (b < 128 ? b : 255 - b) * 3 / 2 - 96;
        l = (int)(loud >> 8);                           /* a square that dies away */
        if (p_lead & 0x80000000u) l = -l;
        e = echo[at & 2047];
        echo[at & 2047] = (short)l;
        PWM(4) = (u16)(CYCLE / 2 + b + l);
        PWM(6) = (u16)(CYCLE / 2 + b + e * 3 / 4);
    }
    (void)R16(SYS + 0x1C);              /* the clear is done before the interrupt ends */
}

static void slave(void)
{
    u32 n = 0;
    for (n = 0; n < 2048; n++) echo[n] = 0;     /* not 0 after the reset button */
    at = step = p_lead = p_bass = d_lead = d_bass = loud = n = 0;
    PWM(2) = CYCLE;
    PWM(0) = 0x0305;                    /* left and right, an interrupt every 3 samples */
    R8(SYS + 1) = 0x01;                 /* the PWM's only */
    __asm__ volatile ("ldc %0, sr" : : "r" (0x50));
    for (;;) {
        while (UNCACHED(job.number) == n) ;
        n = UNCACHED(job.number);
        draw(112);
        UNCACHED(slave_did) = n;
    }
}

int main(u32 cpu, u32 again)
{
    if (again) {                        /* the reset button: the 68000 starts again too */
        if (cpu) UNCACHED(slave_did) = 0; else UNCACHED(job.number) = 0;
        COMM(4 * cpu + 2) = 'O' << 8 | 'K';
        COMM(4 * cpu) = (u16)((cpu ? 'S' : 'M') << 8 | '_');
    }
    __asm__ volatile ("ldc %0, sr" : : "r" (0xD0));     /* VRES only */
    while (COMM(4 * cpu) != 0) ;        /* the 68000 has seen "M_OK" or "S_OK" */
    CCR = 0x10; CCR = 0x01;
    if (cpu == 0) master();
    slave();
    return 0;
}
