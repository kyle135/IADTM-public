/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   scu_probe.c

  Saturn Gate 4 step 7 (doc/SS_GATE4.md): measures, on the user's Saturn, the SCU
  choices that came from an emulator or that the manual leaves open (decisions D, G, H
  and I), so that ss_scu, ss_scu_dsp and their benches can follow the machine. Runs on
  the master SH-2 from WRAM-H (../cdb_probe/crt0.S, loaded at H'0600_4000), interrupts
  masked; IST is polled, never taken. Every result goes to the log (../cdb_probe/
  cdb_log.h, magic "SCUP") in WRAM-H at H'060C_0000 and to the screen (VDP2 NBG0, the
  CD block probe's pages). A 32-bit value takes two of a record's six 16-bit columns,
  high half first. Steps and tags (H'SIP):

    0  000      the clock: TVSTAT, FRT ticks per frame over 16 frames
    1  1xx      decision D: DSTA and H'60. 100 idle; 11n DSTA as it changes during a
                64 KB level 0 transfer (WRAM-H to VDP1 VRAM), 11F its end; 12n two
                levels at once, 12F their ends; 130-132 DSTP written mid-transfer
    2  2n0/2n1  decision G: transfers our SCU calls illegal or that DxWA leaves open
                (table below); what IST shows and where the bytes went
    3  3n0/3n1  decision H: indirect tables: IST, DxW and DxR after, what moved
    4  4n0/4n1  decision I: the DSP programs of mk_scu_probe.py, compared word for word
                with scu_dsp_ref.py's prediction (scu_probe_expect.txt)
    5  5xx      the DSP's speed, a stop by EX = 0, port writes while it runs, T0 as the
                CPU sees it during a DSP DMA
    6  600      last, as it may hang the DMA: a DMA read from VDP2 VRAM

  Which registers to look at comes from the SCU manual; every value shown is read from
  the machine. Ticks are FRT ticks (the SH-2's clock / 8); step 0 measures them.
---------------------------------------------------------------------------------------*/
#include "cdb_log.h"
#include "scu_probe_dsp.h"

#define REG8(a)    (*(volatile uint8_t  *)(uintptr_t)(a))
#define REG16(a)   (*(volatile uint16_t *)(uintptr_t)(a))
#define REG32(a)   (*(volatile uint32_t *)(uintptr_t)(a))
#define CPU(a)     ((a) | 0x20000000u)          /* an SCU address as the CPU's, cache-through */

#define SCU_MAGIC  0x53435550u                  /* "SCUP" */
#define SCU_VER    1u

/* SCU registers (SCU manual 3.1) */
#define SCU        0x25FE0000u
#define DXR(l)     (SCU + 0x20 * (l) + 0x00)
#define DXW(l)     (SCU + 0x20 * (l) + 0x04)
#define DXC(l)     (SCU + 0x20 * (l) + 0x08)
#define DXAD(l)    (SCU + 0x20 * (l) + 0x0C)
#define DXEN(l)    (SCU + 0x20 * (l) + 0x10)
#define DXMD(l)    (SCU + 0x20 * (l) + 0x14)
#define DSTP       (SCU + 0x60)
#define DSTA       (SCU + 0x7C)
#define PPAF       (SCU + 0x80)
#define PPD        (SCU + 0x84)
#define PDA        (SCU + 0x88)
#define PDD        (SCU + 0x8C)
#define IST        (SCU + 0xA4)
#define IST_DSP    0x0020u
#define IST_END2   0x0200u
#define IST_END1   0x0400u
#define IST_END0   0x0800u
#define IST_ILL    0x1000u
#define IST_DMA    (IST_END0 | IST_END1 | IST_END2 | IST_ILL)
#define AD(ra, wa) (((ra) << 8) | (wa))         /* DxAD: DxRA, DxWA */
#define MD_GO      0x00000007u                  /* DxMD: start by DxGO */
#define MD_RUP     0x00010000u
#define MD_WUP     0x00000100u
#define MD_IND     0x01000000u
#define EN_GO      0x00000101u                  /* DxEN: DxEN and DxGO */
#define PPAF_T0    (1u << 23)
#define PPAF_E     (1u << 18)
#define PPAF_EX    (1u << 16)

/* Memory (SCU addresses) */
#define VSRC       0x05C48000u                  /* VDP1 VRAM, 8 KB the CPU fills */
#define V64        0x05C40000u                  /* VDP1 VRAM, 64 KB: step 1's transfers */
#define V4K        0x05C70000u                  /* VDP1 VRAM, step 1's level 1 */
#define WLSRC      0x002F0000u                  /* WRAM-L, 8 KB the CPU fills */
#define V2DST      0x05E60000u                  /* VDP2 VRAM above the screen */
#define TABLE      0x0607E000u                  /* indirect tables */
#define DUMP       0x260D0000u                  /* the DSP's RAMs as read back, per program */
#define WIN8       8192u                        /* bytes compared after a transfer */

/* SH7604 FRT, VDP1, VDP2 */
#define FRT_TIER   0xFFFFFE10u
#define FRT_FTCSR  0xFFFFFE11u
#define FRT_FRCH   0xFFFFFE12u
#define FRT_FRCL   0xFFFFFE13u
#define FRT_TCR    0xFFFFFE16u
#define VDP1_PTMR  0x25D00004u
#define VDP2_VRAM  0x25E00000u
#define VDP2_CRAM  0x25F00000u
#define VDP2_REG   0x25F80000u
#define TVSTAT     (VDP2_REG + 0x004)
#define VBLANK     0x0008u

#define TICKS_MS   3356u                        /* FRT ticks per ms at 26.8465 MHz / 8 */
#define NONE       0xFFFFFFFFu
#define QUICK      0x260CFFF0u                  /* a bench writes "QUIC" here: step 0 short */

static struct cdb_log *const LOG = (struct cdb_log *)CDB_LOG_ADR;

/*---------------------------------------------------------------- time */
static uint32_t clk_acc;
static uint16_t clk_last;

static uint16_t frc(void)
{
    uint8_t h = REG8(FRT_FRCH);                 /* the high byte first: it latches the low */
    uint8_t l = REG8(FRT_FRCL);
    return (uint16_t)((h << 8) | l);
}

static uint32_t now(void)                       /* call at least every 19 ms */
{
    uint16_t f = frc();
    clk_acc += (uint16_t)(f - clk_last);
    clk_last = f;
    return clk_acc;
}

static void wait_ticks(uint32_t t)
{
    uint32_t t0 = now();
    while (now() - t0 < t)
        ;
}

static void clock_init(void)
{
    REG8(FRT_TIER)  = 0x01;
    REG8(FRT_TCR)   = 0x00;                     /* internal clock / 8 */
    REG8(FRT_FTCSR) = 0x00;
    clk_last = frc();
    clk_acc = 0;
}

/*---------------------------------------------------------------- log */
static void rec(uint16_t tag, uint32_t t, uint32_t a, uint32_t b, uint32_t c)
{
    if (LOG->count >= CDB_MAXREC)
        return;
    struct cdb_rec *r = &LOG->r[LOG->count++];
    r->tag = tag;
    r->valid = 0x3F;
    r->t = t;
    r->v[0] = (uint16_t)(a >> 16); r->v[1] = (uint16_t)a;
    r->v[2] = (uint16_t)(b >> 16); r->v[3] = (uint16_t)b;
    r->v[4] = (uint16_t)(c >> 16); r->v[5] = (uint16_t)c;
}

static uint32_t hw(uint32_t hi, uint32_t lo) { return (hi << 16) | (lo & 0xFFFF); }

/*---------------------------------------------------------------- screen */
static void vdp2_init(void)
{
    for (uint32_t a = 0x002; a <= 0x11E; a += 2)
        if (a != 0x004 && a != 0x006 && a != 0x008 && a != 0x00A)
            REG16(VDP2_REG + a) = 0;
    REG16(VDP2_REG + 0x010) = 0x4444;          /* CYCA0: every slot NBG0 */
    REG16(VDP2_REG + 0x012) = 0x4444;
    for (uint32_t a = 0x014; a <= 0x01E; a += 2)
        REG16(VDP2_REG + a) = 0xFFFF;
    REG16(VDP2_REG + 0x020) = 0x0001;          /* BGON: NBG0 */
    REG16(VDP2_REG + 0x028) = 0x0012;          /* CHCTLA: bitmap, 512x256, 256 colours */
    REG16(VDP2_REG + 0x078) = 0x0001;
    REG16(VDP2_REG + 0x07C) = 0x0001;
    REG16(VDP2_REG + 0x0AC) = 0x0003;          /* back colour word at H'7FFFE */
    REG16(VDP2_REG + 0x0AE) = 0xFFFF;
    REG16(VDP2_REG + 0x0F8) = 0x0007;          /* PRINA: NBG0 on top */
    REG16(VDP2_VRAM + 0x7FFFE) = 0x0000;
    REG16(VDP2_CRAM + 0) = 0x0000;
    REG16(VDP2_CRAM + 2) = 0x7FFF;
    REG16(VDP2_CRAM + 4) = 0x03FF;
    REG16(VDP2_REG + 0x000) = 0x8000;           /* TVMD: display on, 320 x 224 */
}

static void show(unsigned page)
{
    cdb_draw((volatile uint16_t *)VDP2_VRAM, LOG, page);
    now();
}

static void step(unsigned s)
{
    LOG->step = s;
    show(cdb_pages(LOG) - 1);
}

static void vblank_edge(void)
{
    while (REG16(TVSTAT) & VBLANK)
        now();
    while (!(REG16(TVSTAT) & VBLANK))
        now();
}

/*---------------------------------------------------------------- memory */
static uint32_t pattern(uint32_t a)             /* as mk_scu_probe.py's ext_pattern */
{
    return ((a * 0x9E3779B1u) ^ 0x5A5A5A5Au) | 0x00010001u;
}

static void fill(uint32_t a, uint32_t bytes)    /* 16-bit writes: B-bus safe */
{
    for (uint32_t o = 0; o < bytes; o += 4) {
        uint32_t v = pattern(a + o);
        REG16(CPU(a + o)) = (uint16_t)(v >> 16);
        REG16(CPU(a + o + 2)) = (uint16_t)v;
    }
}

static void clear(uint32_t a, uint32_t bytes)
{
    for (uint32_t o = 0; o < bytes; o += 2)
        REG16(CPU(a + o)) = 0;
}

static uint32_t rd32(uint32_t a)
{
    return hw(REG16(CPU(a)), REG16(CPU(a + 2)));
}

/* Halfwords not 0 in [a, a + bytes); mask: which of the first 16 */
static uint32_t changed(uint32_t a, uint32_t bytes, uint32_t *mask)
{
    uint32_t n = 0, m = 0;
    for (uint32_t o = 0; o < bytes; o += 2)
        if (REG16(CPU(a + o))) {
            n++;
            if (o < 32)
                m |= 0x8000u >> (o / 2);
        }
    if (mask)
        *mask = m;
    return n;
}

/* The end of the last non-zero halfword in [a, a + bytes), as an offset */
static uint32_t extent(uint32_t a, uint32_t bytes)
{
    for (uint32_t o = bytes; o > 0; o -= 2)
        if (REG16(CPU(a + o - 2)))
            return o;
    return 0;
}

/*---------------------------------------------------------------- DMA */
static void ist_clear(uint32_t bits) { REG32(IST) = ~bits; }

/* Waits for any of the bits in IST: the ticks taken, or NONE after ms. */
static uint32_t wait_ist(uint32_t bits, uint32_t t0, uint32_t ms)
{
    while (!(REG32(IST) & bits))
        if (now() - t0 >= ms * TICKS_MS)
            return NONE;
    return now() - t0;
}

static void idle(void)                          /* nothing left running or waiting */
{
    uint32_t t0 = now();
    while (REG32(DSTA) != 0 && now() - t0 < 100 * TICKS_MS)
        ;
}

static void dma_set(int l, uint32_t r, uint32_t w, uint32_t c, uint32_t ad, uint32_t md)
{
    REG32(DXEN(l)) = 0;
    REG32(DXR(l)) = r;
    REG32(DXW(l)) = w;
    REG32(DXC(l)) = c;
    REG32(DXAD(l)) = ad;
    REG32(DXMD(l)) = md;
}

static void dma_go(int l) { REG32(DXEN(l)) = EN_GO; }

/* Records each new DSTA value (tags tag0, tag0 + 1, ... up to max) until the bits come
   in IST or ms pass; returns the ticks to the bits, or NONE. */
static uint32_t watch_dsta(uint16_t tag0, unsigned max, uint32_t bits, uint32_t t0,
                           uint32_t ms, uint32_t *t_end1, uint32_t *t_end0)
{
    uint32_t last = NONE, n = 0, done = NONE;
    *t_end1 = *t_end0 = NONE;
    for (;;) {
        uint32_t d = REG32(DSTA), ist = REG32(IST), t = now() - t0;
        if (d != last && n < max) {
            rec((uint16_t)(tag0 + n), t, d, ist, 0);
            n++;
            last = d;
        }
        if ((ist & IST_END1) && *t_end1 == NONE) *t_end1 = t;
        if ((ist & IST_END0) && *t_end0 == NONE) *t_end0 = t;
        if ((ist & bits) == bits && done == NONE) done = t;
        if (done != NONE && d == 0)
            return done;
        if (t >= ms * TICKS_MS)
            return done;
    }
}

/*---------------------------------------------------------------- step 1: DSTA */
static void step_dsta(void)
{
    uint32_t t0, t, e1, e0;
    step(1);
    idle();
    uint32_t d0 = REG32(DSTA), h60 = REG32(DSTP);
    REG32(DSTP) = 1;
    rec(0x100, 0, d0, h60, REG32(DSTA));

    /* 11n: one 64 KB transfer */
    clear(V64, 0x10000);
    ist_clear(IST_DMA);
    dma_set(0, SP_SRC, V64, 0x10000, AD(1, 1), MD_GO | MD_RUP | MD_WUP);
    t0 = now();
    dma_go(0);
    t = watch_dsta(0x110, 14, IST_END0, t0, 100, &e1, &e0);
    uint32_t t64 = t;
    rec(0x11F, t, REG32(IST), REG32(DXR(0)), REG32(DXW(0)));

    /* 12n: level 0 (64 KB) and level 1 (4 KB) started together */
    idle();
    ist_clear(IST_DMA);
    dma_set(0, SP_SRC, V64, 0x10000, AD(1, 1), MD_GO);
    dma_set(1, SP_SRC, V4K, 0x1000, AD(1, 1), MD_GO);
    t0 = now();
    dma_go(0);
    dma_go(1);
    t = watch_dsta(0x120, 14, IST_END0 | IST_END1, t0, 100, &e1, &e0);
    rec(0x12F, t, e1, e0, REG32(IST));

    /* 13x: DSTP a quarter of the way through */
    idle();
    clear(V64, 0x10000);
    ist_clear(IST_DMA);
    dma_set(0, SP_SRC, V64, 0x10000, AD(1, 1), MD_GO | MD_RUP | MD_WUP);
    uint32_t w = (t64 == NONE) ? TICKS_MS : t64 / 4;
    t0 = now();
    dma_go(0);
    wait_ticks(w);
    REG32(DSTP) = 1;
    uint32_t a = REG32(DSTA);
    wait_ticks(TICKS_MS);
    uint32_t b = REG32(DSTA);
    wait_ticks(10 * TICKS_MS);
    rec(0x130, w, a, b, REG32(IST));
    rec(0x131, 0, REG32(DXR(0)), REG32(DXW(0)), extent(V64, 0x10000));
    /* then a short transfer: does the SCU take a start after DSTP? */
    ist_clear(IST_DMA);
    dma_set(0, SP_SRC, V4K, 256, AD(1, 1), MD_GO);
    t0 = now();
    dma_go(0);
    t = wait_ist(IST_DMA, t0, 50);
    rec(0x132, t, REG32(IST), REG32(DSTP), REG32(DSTA));
}

/*---------------------------------------------------------------- step 2: decision G */
struct xfer { uint32_t r, w, c, ad; uint8_t lvl; };

static const struct xfer G[] = {
    {SP_SRC,  SP_DST,      64,   AD(1, 2), 0},  /* 0 WRAM-H to WRAM-H */
    {VSRC,    SP_DST,      64,   AD(1, 0), 0},  /* 1 VDP1 to WRAM-H, DxWA 0 */
    {VSRC,    SP_DST,      64,   AD(1, 1), 0},  /* 2 ... DxWA 1 (2 bytes) */
    {VSRC,    SP_DST,      64,   AD(1, 2), 0},  /* 3 ... DxWA 2 (4 bytes) */
    {VSRC,    SP_DST,      64,   AD(1, 3), 0},  /* 4 ... DxWA 3 (8 bytes) */
    {WLSRC,   SP_VRAM_DST, 64,   AD(1, 1), 0},  /* 5 WRAM-L to VDP1 */
    {VSRC,    SP_VRAM_DST, 64,   AD(1, 1), 0},  /* 6 VDP1 to VDP1 */
    {SP_SRC,  SP_VRAM_DST, 64,   AD(0, 1), 0},  /* 7 WRAM-H to VDP1, DxRA 0 */
    {SP_SRC,  SP_VRAM_DST, 64,   AD(1, 2), 0},  /* 8 ... DxWA 2 */
    {SP_SRC,  SP_VRAM_DST, 64,   AD(1, 0), 0},  /* 9 ... DxWA 0 */
    {SP_SRC,  SP_VRAM_DST, 64,   AD(1, 3), 0},  /* A ... DxWA 3 */
    {SP_SRC,  SP_VRAM_DST, 0,    AD(1, 1), 1},  /* B level 1, a count of 0 */
    {SP_SRC,  V2DST,       64,   AD(1, 1), 0},  /* C WRAM-H to VDP2 VRAM */
    {SP_SRC + 2, SP_VRAM_DST + 6, 61, AD(1, 1), 0}, /* D unaligned both ends */
};

static uint32_t wbase(uint32_t w) { return w & ~0x7FFu; }

static void step_illegal(void)
{
    step(2);
    fill(VSRC, WIN8);
    fill(WLSRC, WIN8);
    for (unsigned k = 0; k < sizeof G / sizeof G[0]; k++) {
        const struct xfer *x = &G[k];
        uint32_t base = wbase(x->w), m;
        idle();
        clear(base, WIN8);
        ist_clear(IST_DMA);
        dma_set(x->lvl, x->r, x->w, x->c, x->ad, MD_GO | MD_RUP | MD_WUP);
        uint32_t t0 = now();
        dma_go(x->lvl);
        uint32_t t = wait_ist(IST_DMA, t0, 50);
        wait_ticks(TICKS_MS);                   /* anything still to come */
        uint32_t ist = REG32(IST), n = changed(base, WIN8, &m);
        uint16_t tag = (uint16_t)(0x200 + (k << 4));
        rec(tag, t, ist, hw(n, m), REG32(DXW(x->lvl)));
        rec((uint16_t)(tag + 1), extent(base, WIN8), REG32(DXR(x->lvl)), rd32(base),
            rd32(base + 4));
    }
}

/*---------------------------------------------------------------- step 3: decision H */
static void table(uint32_t at, const uint32_t *e, unsigned n)
{
    for (unsigned i = 0; i < 3 * n; i++)
        REG32(CPU(at + 4 * i)) = e[i];
}

static void indirect(unsigned k, uint32_t md, const uint32_t *e, unsigned n)
{
    uint32_t mv, md2;
    idle();
    clear(SP_VRAM_DST, WIN8);
    clear(SP_DST, WIN8);
    table(TABLE, e, n);
    ist_clear(IST_DMA);
    dma_set(0, 0x06061230u, TABLE, 0, AD(1, 1), MD_GO | MD_IND | md);
    uint32_t t0 = now();
    dma_go(0);
    uint32_t t = wait_ist(IST_DMA, t0, 50);
    wait_ticks(TICKS_MS);
    uint16_t tag = (uint16_t)(0x300 + (k << 4));
    rec(tag, t, REG32(IST), REG32(DXW(0)), REG32(DXR(0)));
    uint32_t nv = changed(SP_VRAM_DST, WIN8, &mv), nd = changed(SP_DST, WIN8, &md2);
    rec((uint16_t)(tag + 1), 0, hw(nv, nd), hw(mv, md2), rd32(SP_DST));
}

static void step_indirect(void)
{
    step(3);
    /* entry: count, write address, read address (bit 31: the last) */
    static const uint32_t t0[] = {64, SP_VRAM_DST, SP_SRC,
                                  64, SP_DST, VSRC | 0x80000000u};
    static const uint32_t t1[] = {64, SP_VRAM_DST, SP_SRC,
                                  64, SP_DST, SP_SRC | 0x80000000u};
    static const uint32_t t2[] = {64, SP_VRAM_DST, SP_SRC | 0x80000000u};
    static const uint32_t t3[] = {32, SP_VRAM_DST, SP_SRC,
                                  32, SP_VRAM_DST + 64, SP_SRC + 64,
                                  32, SP_DST, VSRC | 0x80000000u};
    indirect(0, MD_RUP | MD_WUP, t0, 2);        /* two legal entries */
    indirect(1, MD_RUP | MD_WUP, t1, 2);        /* the second WRAM-H to WRAM-H */
    indirect(2, 0, t2, 1);                      /* one entry, no DxWUP */
    indirect(3, MD_WUP, t3, 3);                 /* three entries */
}

/*---------------------------------------------------------------- step 4: the DSP */
static void dsp_load(const uint32_t *w, unsigned n)
{
    REG32(PPAF) = 0;                            /* stopped */
    REG32(PPAF) = 0x8000;                       /* LE: program address 0 */
    for (unsigned i = 0; i < 256; i++)
        REG32(PPD) = i < n ? w[i] : 0;
}

static void dsp_preset(const struct sp_idx *o, unsigned no)
{
    for (unsigned r = 0; r < 4; r++) {
        REG32(PDA) = r << 6;
        for (unsigned i = 0; i < 64; i++) {
            unsigned x = r * 64 + i;
            uint32_t v = 0xC0DE0000u | (x * 0x0101u);
            for (unsigned k = 0; k < no; k++)
                if (o[k].i == x)
                    v = o[k].v;
            REG32(PDD) = v;
        }
    }
}

/* Starts at 0 and waits for IST's DSP end (ms at most): the ticks, or NONE */
static uint32_t dsp_run(uint32_t ms)
{
    (void)REG32(PPAF);                          /* clears V and E */
    ist_clear(IST_DSP);
    uint32_t t0 = now();
    REG32(PPAF) = 0x18000;                      /* EX, LE: from 0 */
    return wait_ist(IST_DSP, t0, ms);
}

static void step_dsp(void)
{
    step(4);
    for (unsigned k = 0; k < SP_NPROG; k++) {
        const struct sp_prog *p = &sp_prog[k];
        dsp_load(p->words, p->nwords);
        dsp_preset(p->ovr, p->novr);
        for (unsigned i = 0; i < p->nprsrc; i++)
            REG32(CPU(SP_PRSRC + 4 * i)) = p->prsrc[i];
        clear(SP_DST, SP_WIN);
        clear(SP_VRAM_DST, SP_WIN);
        uint32_t t = dsp_run(100);
        uint32_t ppaf = REG32(PPAF), ist = REG32(IST);
        REG32(PPAF) = 0;                        /* stop it if it did not end */

        /* the RAMs, against the model; kept for a RAM dump */
        uint32_t bad = 0, first = 0xFFFF, got = 0;
        volatile uint32_t *dump = (volatile uint32_t *)(DUMP + 1024 * k);
        for (unsigned r = 0; r < 4; r++) {
            REG32(PDA) = r << 6;
            for (unsigned i = 0; i < 64; i++) {
                unsigned x = r * 64 + i;
                uint32_t v = REG32(PDD);
                dump[x] = v;
                if (v != p->ram[x]) {
                    if (!bad++) { first = x; got = v; }
                }
            }
        }
        uint16_t tag = (uint16_t)(0x400 + (k << 4));
        rec(tag, t, ppaf, hw(bad, first), got);

        /* DST and VRAM_DST, against the model */
        uint32_t ebad = 0, efirst = 0xFFFF, egot = 0;
        unsigned j = 0;
        for (unsigned i = 0; i < 2 * SP_WIN / 4; i++) {
            uint32_t a = (i < SP_WIN / 4) ? SP_DST + 4 * i : SP_VRAM_DST + 4 * (i - SP_WIN / 4);
            uint32_t want = 0;
            if (j < p->next && p->ext[j].i == i)
                want = p->ext[j++].v;
            uint32_t v = rd32(a);
            if (v != want && !ebad++) { efirst = i; egot = v; }
        }
        rec((uint16_t)(tag + 1), 0, hw(ebad, efirst), egot, ist);
    }
}

/*---------------------------------------------------------------- step 5: DSP timing */
static void step_dsp_time(void)
{
    step(5);
    static const uint32_t speed[] = {0xA8000FFFu,   /* MVI #4095,LOP */
                                     0xE8000000u,   /* LPS */
                                     0x00000000u,   /* NOP, 4096 times */
                                     0xF8000000u};  /* ENDI */
    dsp_load(speed, 4);
    uint32_t t = dsp_run(100);
    rec(0x500, t, REG32(PPAF), REG32(IST), 0);

    /* EX = 0 half-way */
    dsp_load(speed, 4);
    (void)REG32(PPAF);
    ist_clear(IST_DSP);
    REG32(PPAF) = 0x18000;
    wait_ticks(t == NONE ? 100 : t / 2);
    REG32(PPAF) = 0;
    uint32_t a = REG32(PPAF);
    wait_ticks(TICKS_MS);
    rec(0x501, t / 2, a, REG32(PPAF), REG32(IST));

    /* PDA and PDD written while it runs */
    dsp_load(speed, 4);
    REG32(PDA) = 0;
    REG32(PDD) = 0x11111111u;
    REG32(PDD) = 0x22222222u;
    (void)REG32(PPAF);
    ist_clear(IST_DSP);
    uint32_t t0 = now();
    REG32(PPAF) = 0x18000;
    REG32(PDA) = 0;
    REG32(PDD) = 0xCAFEBABEu;
    uint32_t t2 = wait_ist(IST_DSP, t0, 100);
    REG32(PDA) = 0;
    uint32_t r0 = REG32(PDD), r1 = REG32(PDD);
    rec(0x502, t2, r0, r1, REG32(PPAF));

    /* T0 as the CPU sees it while the DSP's DMA reads 256 longwords */
    static const uint32_t dma[] = {0x98000000u | (SP_SRC >> 2), /* MVI #SRC>>2,RA0 */
                                   0xC0008000u,                 /* DMA D0,M0,#0 (256) */
                                   0xF8000000u};                /* ENDI */
    dsp_load(dma, 3);
    (void)REG32(PPAF);
    ist_clear(IST_DSP);
    uint32_t polls = 0, with_t0 = 0, first = 0, last_t0 = 0;
    t0 = now();
    REG32(PPAF) = 0x18000;
    for (;;) {
        uint32_t v = REG32(PPAF);
        polls++;
        if (v & PPAF_T0) {
            if (!with_t0++) first = v;
            last_t0 = now() - t0;
        }
        if ((v & PPAF_E) || !(v & PPAF_EX) || now() - t0 > 100 * TICKS_MS)
            break;
    }
    rec(0x503, now() - t0, hw(polls, with_t0), first, last_t0);
}

/*---------------------------------------------------------------- step 6: VDP2 read */
static void step_vdp2_read(void)
{
    step(6);
    show(cdb_pages(LOG) - 1);
    idle();
    fill(V2DST, 64);
    clear(SP_DST, WIN8);
    ist_clear(IST_DMA);
    dma_set(0, V2DST, SP_DST, 64, AD(1, 2), MD_GO | MD_RUP | MD_WUP);
    uint32_t t0 = now();
    dma_go(0);
    uint32_t t = wait_ist(IST_DMA, t0, 50);
    wait_ticks(TICKS_MS);
    uint32_t m, n = changed(SP_DST, WIN8, &m);
    rec(0x600, t, REG32(IST), hw(n, m), REG32(DSTA));
    if (REG32(DSTA) != 0)
        REG32(DSTP) = 1;
}

/*---------------------------------------------------------------- main */
int main(void)
{
    LOG->magic = SCU_MAGIC;
    LOG->version = SCU_VER;
    LOG->count = 0;
    clock_init();
    REG16(VDP1_PTMR) = 0;                       /* VDP1 draws nothing */
    vdp2_init();
    fill(SP_SRC, 0x10000);

    /* 0: the clock */
    step(0);
    int frames = (REG32(QUICK) == 0x51554943u) ? 1 : 16;   /* "QUIC" */
    vblank_edge();
    uint32_t t0 = now();
    for (int i = 0; i < frames; i++)
        vblank_edge();
    uint32_t per = (now() - t0) / (uint32_t)frames;
    rec(0x000, per, REG16(TVSTAT), per, (uint32_t)frames);

    step_dsta();
    step_illegal();
    step_indirect();
    step_dsp();
    step_dsp_time();
    step_vdp2_read();

    LOG->step = 0xFF;
    for (unsigned page = 0;; page = (page + 1) % cdb_pages(LOG)) {
        show(page);
        for (int i = 0; i < 300; i++)
            vblank_edge();
    }
}
