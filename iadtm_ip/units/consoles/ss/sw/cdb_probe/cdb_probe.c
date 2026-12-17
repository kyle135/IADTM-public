/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   cdb_probe.c

  Saturn Gate 3 step 6 (doc/SS_GATE3.md): measures the CD block's host interface on a
  real Saturn, so that ss_cdblock's no-disc answers and ss_cdblock_tb's expectations
  come from the machine itself. Runs on the master SH-2 from WRAM-H (crt0.S, loaded at
  H'0600_4000), with interrupts off. Writes every result to the log (cdb_log.h) and
  shows it on screen through VDP2 NBG0 as an 8-bit bitmap; the pages change every five
  seconds once all steps are done.

  The registers probed are those ss_cdblock decodes (CS2 H'90000 + H'08 HIRQ, H'0C
  HMASK, H'18-H'24 CR1-CR4). Which addresses to look at is all that is taken on trust;
  every value shown is read from the machine. Steps, with their tags (H'SIP):
    0  000      the clock: TVSTAT, FRT ticks per frame over 16 frames
    A  A00/A01  the block as the loader left it, without and then with a CR4 read
    B  B0n      SMPC CDOFF, 100 ms, CDON, then HIRQ/HMASK/CR1-CR3 (no CR4 read) for
                2 s: one record per change, time from CDON
    C  C0n      one CR4 read, then all six for 1 s: one record per change
    D  Dn0-2    commands (n: 0 get status without clearing CMOK first, 1 get status,
                2 hardware info, 3 TOC, 4 end transfer, 5 session info, 6 auth
                status, 7 code H'0F): HIRQ before, after the clear, just after CR4,
                at the end; the response; 50 ms later
    E  E00/E01  HIRQ written H'FFFF then H'0000; HMASK written H'0000 then H'FFFF;
                50 ms later
    F  F00/F01  the other words of the H'90000 page, and HIRQ at two other addresses
---------------------------------------------------------------------------------------*/
#include "cdb_log.h"

#define REG8(a)    (*(volatile uint8_t  *)(uintptr_t)(a))
#define REG16(a)   (*(volatile uint16_t *)(uintptr_t)(a))

/* CD block, A-bus CS2, cache-through */
#define CDB        0x25890000u
#define CDB_HIRQ   (CDB + 0x08)
#define CDB_HMASK  (CDB + 0x0C)
#define CDB_CR1    (CDB + 0x18)
#define CDB_CR2    (CDB + 0x1C)
#define CDB_CR3    (CDB + 0x20)
#define CDB_CR4    (CDB + 0x24)
#define CMOK       0x0001u

/* SMPC (SMPC User's Manual, figure 1.3) */
#define SMPC_COMREG 0x2010001Fu
#define SMPC_SF     0x20100063u
#define SMPC_CDON   0x08
#define SMPC_CDOFF  0x09

/* SH7604 FRT (hardware manual, section 11) */
#define FRT_TIER   0xFFFFFE10u
#define FRT_FTCSR  0xFFFFFE11u
#define FRT_FRCH   0xFFFFFE12u
#define FRT_FRCL   0xFFFFFE13u
#define FRT_TCR    0xFFFFFE16u

/* VDP2 */
#define VDP2_VRAM  0x25E00000u
#define VDP2_CRAM  0x25F00000u
#define VDP2_REG   0x25F80000u
#define TVSTAT     (VDP2_REG + 0x004)
#define VBLANK     0x0008u

#define TICKS_MS   3356u                /* FRT ticks per ms at 26.8465 MHz / 8 */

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

/* A 32-bit tick count; call at least every 19 ms (the FRC wraps in 19.5 ms). */
static uint32_t now(void)
{
    uint16_t f = frc();
    clk_acc += (uint16_t)(f - clk_last);
    clk_last = f;
    return clk_acc;
}

static void wait_ms(uint32_t ms)
{
    uint32_t t0 = now();
    while (now() - t0 < ms * TICKS_MS)
        ;
}

static void clock_init(void)
{
    REG8(FRT_TIER)  = 0x01;                     /* no FRT interrupts */
    REG8(FRT_TCR)   = 0x00;                     /* internal clock / 8 */
    REG8(FRT_FTCSR) = 0x00;                     /* free running, flags cleared */
    clk_last = frc();
    clk_acc = 0;
}

/*---------------------------------------------------------------- log */
static struct cdb_rec *rec(uint16_t tag, uint16_t valid, uint32_t t)
{
    if (LOG->count >= CDB_MAXREC)
        return 0;
    struct cdb_rec *r = &LOG->r[LOG->count++];
    r->tag = tag;
    r->valid = valid;
    r->t = t;
    for (int k = 0; k < 6; k++)
        r->v[k] = 0;
    return r;
}

static void rec6(uint16_t tag, uint16_t valid, uint32_t t, const uint16_t v[6])
{
    struct cdb_rec *r = rec(tag, valid, t);
    if (r)
        for (int k = 0; k < 6; k++)
            r->v[k] = v[k];
}

/*---------------------------------------------------------------- screen */
static void vdp2_init(void)
{
    for (uint32_t a = 0x002; a <= 0x11E; a += 2)
        if (a != 0x004 && a != 0x006 && a != 0x008 && a != 0x00A)   /* TVSTAT ... VCNT */
            REG16(VDP2_REG + a) = 0;
    REG16(VDP2_REG + 0x010) = 0x4444;          /* CYCA0L: every slot NBG0 */
    REG16(VDP2_REG + 0x012) = 0x4444;          /* CYCA0U */
    for (uint32_t a = 0x014; a <= 0x01E; a += 2)
        REG16(VDP2_REG + a) = 0xFFFF;          /* CYCA1, CYCB0, CYCB1: no access */
    REG16(VDP2_REG + 0x020) = 0x0001;          /* BGON: NBG0 */
    REG16(VDP2_REG + 0x028) = 0x0012;          /* CHCTLA: bitmap, 512x256, 256 colours */
    REG16(VDP2_REG + 0x078) = 0x0001;          /* ZMXIN0: x step 1.0 */
    REG16(VDP2_REG + 0x07C) = 0x0001;          /* ZMYIN0: y step 1.0 */
    REG16(VDP2_REG + 0x0AC) = 0x0003;          /* BKTAU/BKTAL: back colour word at H'7FFFE */
    REG16(VDP2_REG + 0x0AE) = 0xFFFF;
    REG16(VDP2_REG + 0x0F8) = 0x0007;          /* PRINA: NBG0 on top */
    REG16(VDP2_VRAM + 0x7FFFE) = 0x0000;        /* back colour: black */
    REG16(VDP2_CRAM + 0) = 0x0000;              /* colour 0: black */
    REG16(VDP2_CRAM + 2) = 0x7FFF;              /* colour 1: white */
    REG16(VDP2_CRAM + 4) = 0x03FF;              /* colour 2: yellow */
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

/* Waits for the start of the next V-blank, keeping the clock running. */
static void vblank_edge(void)
{
    while (REG16(TVSTAT) & VBLANK)
        now();
    while (!(REG16(TVSTAT) & VBLANK))
        now();
}

/*---------------------------------------------------------------- SMPC */
static void smpc(uint8_t cmd)
{
    while (REG8(SMPC_SF) & 1)
        now();
    REG8(SMPC_SF) = 1;
    REG8(SMPC_COMREG) = cmd;
    while (REG8(SMPC_SF) & 1)
        now();
}

/*---------------------------------------------------------------- CD block */
/* Reads HIRQ, HMASK, CR1-CR3 and (if with_cr4) CR4, in that order. */
static uint16_t snap(uint16_t v[6], int with_cr4)
{
    v[0] = REG16(CDB_HIRQ);
    v[1] = REG16(CDB_HMASK);
    v[2] = REG16(CDB_CR1);
    v[3] = REG16(CDB_CR2);
    v[4] = REG16(CDB_CR3);
    v[5] = with_cr4 ? REG16(CDB_CR4) : 0;
    return with_cr4 ? 0x3F : 0x1F;
}

static int same(const uint16_t a[6], const uint16_t b[6])
{
    for (int k = 0; k < 6; k++)
        if (a[k] != b[k])
            return 0;
    return 1;
}

/* Records a snapshot each time one changes, for ms milliseconds, at most max records. */
static void watch(uint16_t tag0, int with_cr4, uint32_t t0, uint32_t ms, unsigned max,
                  const uint16_t first[6])
{
    uint16_t last[6], v[6];
    unsigned n = 0;
    for (int k = 0; k < 6; k++)
        last[k] = first[k];
    while (now() - t0 < ms * TICKS_MS && n < max) {
        uint16_t valid = snap(v, with_cr4);
        if (!same(v, last)) {
            rec6((uint16_t)(tag0 + n), valid, now() - t0, v);
            for (int k = 0; k < 6; k++)
                last[k] = v[k];
            n++;
        }
        uint32_t t1 = now();                    /* about 100 us between looks */
        while (now() - t1 < TICKS_MS / 10)
            ;
    }
}

static void command(unsigned n, int clear, uint16_t c1, uint16_t c2, uint16_t c3,
                    uint16_t c4)
{
    uint16_t tag = (uint16_t)(0xD00 + (n << 4));
    uint16_t a[6], v[6];

    a[0] = REG16(CDB_HIRQ);                     /* before */
    if (clear)
        REG16(CDB_HIRQ) = (uint16_t)~CMOK;      /* write 0 to CMOK only */
    a[1] = REG16(CDB_HIRQ);                     /* after the clear */
    uint32_t t0 = now();
    REG16(CDB_CR1) = c1;
    REG16(CDB_CR2) = c2;
    REG16(CDB_CR3) = c3;
    REG16(CDB_CR4) = c4;
    a[2] = REG16(CDB_HIRQ);                     /* just after CR4 */
    uint16_t h;
    uint32_t dt;
    do {
        h = REG16(CDB_HIRQ);
        dt = now() - t0;
    } while (!(h & CMOK) && dt < 200 * TICKS_MS);
    a[3] = h;                                   /* at the end (CMOK, or the timeout) */
    a[4] = c1;
    a[5] = (h & CMOK) ? 0 : 0xFFFF;             /* H'FFFF: no CMOK within 200 ms */
    rec6(tag, 0x3F, dt, a);

    snap(v, 1);                                 /* the response */
    rec6((uint16_t)(tag + 1), 0x3F, now() - t0, v);

    wait_ms(50);
    snap(v, 1);
    rec6((uint16_t)(tag + 2), 0x3F, now() - t0, v);
}

/*---------------------------------------------------------------- main */
int main(void)
{
    uint16_t v[6];

    LOG->magic = CDB_MAGIC;
    LOG->version = CDB_VERSION;
    LOG->count = 0;
    clock_init();
    vdp2_init();

    /* 0: the clock, against the frame rate */
    step(0);
    vblank_edge();
    uint32_t t0 = now();
    for (int i = 0; i < 16; i++)
        vblank_edge();
    uint32_t per = (now() - t0) / 16;
    v[0] = REG16(TVSTAT);
    v[1] = (uint16_t)per;
    v[2] = (uint16_t)(per >> 16);
    rec6(0x000, 0x07, per, v);

    /* A: as the loader left it */
    step(0xA);
    rec6(0xA00, snap(v, 0), 0, v);
    rec6(0xA01, snap(v, 1), 0, v);

    /* B: CDOFF, CDON, then no CR4 read for 2 s */
    step(0xB);
    smpc(SMPC_CDOFF);
    wait_ms(100);
    smpc(SMPC_CDON);
    t0 = now();
    rec6(0xB00, snap(v, 0), now() - t0, v);
    watch(0xB01, 0, t0, 2000, 15, v);

    /* C: one CR4 read, then everything for 1 s */
    step(0xC);
    rec6(0xC00, snap(v, 1), now() - t0, v);
    watch(0xC01, 1, now(), 1000, 15, v);

    /* D: commands */
    step(0xD);
    command(0, 0, 0x0000, 0x0000, 0x0000, 0x0000);  /* get status, CMOK not cleared */
    command(1, 1, 0x0000, 0x0000, 0x0000, 0x0000);  /* get status */
    command(2, 1, 0x0100, 0x0000, 0x0000, 0x0000);  /* hardware info */
    command(3, 1, 0x0200, 0x0000, 0x0000, 0x0000);  /* TOC */
    command(4, 1, 0x0600, 0x0000, 0x0000, 0x0000);  /* end transfer */
    command(5, 1, 0x0300, 0x0000, 0x0000, 0x0000);  /* session info, session 0 */
    command(6, 1, 0xE100, 0x0000, 0x0000, 0x0000);  /* authentication status */
    command(7, 1, 0x0F00, 0x0000, 0x0000, 0x0000);  /* a code not in our list */

    /* E: HIRQ and HMASK writes */
    step(0xE);
    v[0] = REG16(CDB_HIRQ);
    REG16(CDB_HIRQ) = 0xFFFF;
    v[1] = REG16(CDB_HIRQ);
    REG16(CDB_HIRQ) = 0x0000;
    v[2] = REG16(CDB_HIRQ);
    v[3] = REG16(CDB_HMASK);
    REG16(CDB_HMASK) = 0x0000;
    v[4] = REG16(CDB_HMASK);
    REG16(CDB_HMASK) = 0xFFFF;
    v[5] = REG16(CDB_HMASK);
    REG16(CDB_HMASK) = v[3];
    rec6(0xE00, 0x3F, 0, v);
    t0 = now();
    wait_ms(50);
    rec6(0xE01, snap(v, 1), now() - t0, v);

    /* F: the other words of the page (shown before each read, in case one hangs) */
    step(0xF);
    static const uint16_t ofs0[6] = {0x00, 0x04, 0x10, 0x14, 0x28, 0x2C};
    static const uint16_t ofs1[4] = {0x30, 0x34, 0x38, 0x3C};
    struct cdb_rec *r = rec(0xF00, 0, 0);
    for (int k = 0; r && k < 6; k++) {
        show(cdb_pages(LOG) - 1);
        r->v[k] = REG16(CDB + ofs0[k]);
        r->valid |= (uint16_t)(1u << k);
    }
    r = rec(0xF01, 0, 0);
    for (int k = 0; r && k < 4; k++) {
        show(cdb_pages(LOG) - 1);
        r->v[k] = REG16(CDB + ofs1[k]);
        r->valid |= (uint16_t)(1u << k);
    }
    if (r) {
        show(cdb_pages(LOG) - 1);
        r->v[4] = REG16(CDB + 0x1008);          /* HIRQ's address + H'1000 */
        r->valid |= 0x10;
        show(cdb_pages(LOG) - 1);
        r->v[5] = REG16(0x25880008u);           /* HIRQ's offset in the H'80000 page */
        r->valid |= 0x20;
    }

    /* Done: show the pages in turn, five seconds each */
    LOG->step = 0xFF;
    for (unsigned page = 0;; page = (page + 1) % cdb_pages(LOG)) {
        show(page);
        for (int i = 0; i < 300; i++)
            vblank_edge();
    }
}
