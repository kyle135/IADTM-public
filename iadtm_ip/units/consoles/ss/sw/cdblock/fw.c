/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * The Saturn CD block's firmware (Saturn Gate 10 step 4, doc/SS_GATE10.md), on mips32_1 in
 * ss_qk7_cdcpu, whose header has the registers. It works the sector buffer for cdb.c, which is
 * the CD block's logic: finds the disc on the card, asks for sectors, hands them over as they
 * are delivered, and keeps the time. It answers the host's commands (step 5, cdb_cr.h). One
 * loop, no interrupts. With CDB_TEST, commands come from the test port too (cdb_cmd.h).
 * No initialised data that changes: a reset doesn't load the memory again (fw.ld checks).
 */
#include "cdb.c"
#include "cdb_cr.h"

#ifndef PERIOD
#define PERIOD 763224u                          /* ss_qk7_cdbuf's: a sector at 1x */
#endif
#define SECOND (75u * PERIOD)
#define REG(n) (((volatile u32 *)0xBF800000)[n])
enum { R_ST, R_CTL, R_DL, R_CLOCK, R_SLOT, R_AUDIO, R_STATUS, R_TEST,
       R_CR12, R_CR34, R_ANSWER, R_PIECE, R_XFER, R_OWN };
enum { S_CARD = 1, S_RQ = 2, S_DL = 4, S_WORD = 8, S_AUD = 16, S_IN = 32, S_OUT = 64, S_CMD = 128 };
enum { A_RESPONSE = 0x80000000, A_REPORT = 0x40000000 };
enum { X_TO_HOST = 1, X_FROM_HOST = 2, X_OWN = 4, X_STOP = 8 };
enum { X_IDLE = 1, X_TAKES = 2 };
enum { C_PLAY = 1, C_FAST = 2, C_FLUSH = 0x100, C_RECHECK = 0x200 };
enum { MY_SLOT = 255, OWN_SLOT = 253, OWN_WORDS = 1024 };       /* And 254. cdb.c takes the lowest free one, never these (215 at most) */
enum { MAX_INDEX = 588 };                       /* What the index table's first sector holds */

static u32 ctl;

static u32 word(void) { while (!(REG(R_ST) & S_WORD)) ; return REG(R_SLOT); }
static void words(u8 slot, u32 first, u32 n) { REG(R_SLOT) = (u32)slot << 20 | first << 10 | n; }
static u32 swap(u32 v) { return v >> 24 | (v >> 8 & 0xFF00) | (v << 8 & 0xFF0000) | v << 24; }

static void ask(u32 how, u32 sector, u8 slot)
{
    while (!(REG(R_ST) & S_RQ)) ;
    REG(R_ST) = how | (u32)slot << 20 | sector;
}

void hal_read(u32 fad, u8 slot) { ask(0, fad - CDB_FAD0, slot); }
void hal_flush(void) { REG(R_CTL) = ctl | C_FLUSH; }
void hal_pace(int on, int fast)
{
    u32 c = (on ? C_PLAY : 0) | (on && fast ? C_FAST : 0);
    if (c != ctl) REG(R_CTL) = ctl = c;
}
void hal_audio(u8 slot) { while (!(REG(R_ST) & S_AUD)) ; REG(R_AUDIO) = slot; }
void hal_header(u8 slot, u8 h[8])
{
    words(slot, 3, 2);
    for (int i = 0; i < 2; i++, h += 4) { u32 w = word(); h[0] = w >> 24; h[1] = w >> 16; h[2] = w >> 8; h[3] = w; }
}
void hal_words(u8 slot, u16 first, u32 *w, u16 n) { words(slot, first, n); while (n--) *w++ = word(); }

/* ==== The host ============================================================================== */
static void piece(u8 slot, u16 ofs, u16 n) { REG(R_PIECE) = (u32)slot << 20 | (u32)ofs / 4 << 10 | n / 2; }
static void pieces(void)
{
    for (u16 i = 0; i < cdb_xfer_n(); i++) {
        u8 s; u16 o, n;
        cdb_xfer_piece(i, &s, &o, &n);
        piece(s, o, n);
    }
}
static void cr_get(void) { pieces(); REG(R_XFER) = X_TO_HOST; }
static void cr_put(void) { pieces(); REG(R_XFER) = X_FROM_HOST; }
static u32 cr_stop(void)
{
    REG(R_XFER) = X_STOP;
    while (!(REG(R_XFER) & X_IDLE)) ;
    return REG(R_ANSWER);
}
/* Our own words go into a slot or two, and from there as a sector does. An odd one more fills the longword */
static void own_pieces(u16 n)
{
    for (u8 s = OWN_SLOT; n; s++) { u16 k = n < OWN_WORDS ? n : OWN_WORDS; piece(s, 0, k); n -= k; }
}
static void cr_own(const u32 *w, u16 n)
{
    u16 even = (n + 1) & ~1;
    own_pieces(even);
    REG(R_XFER) = X_OWN;
    for (u16 i = 0; i < even; i++) {
        while (!(REG(R_XFER) & X_TAKES)) ;
        REG(R_OWN) = i & 1 ? w[i / 2] : w[i / 2] >> 16;
    }
    cr_stop();
    own_pieces(even);
    REG(R_XFER) = X_TO_HOST;
}

#ifdef CDB_TEST
static u16 t_sum;                               /* Every cause so far */
#endif
static void answer(u32 how, const u8 r[8])      /* With the causes that came up to now */
{
    if (r) {
        REG(R_CR12) = (u32)r[0] << 24 | cr24(r + 1);
        REG(R_CR34) = (u32)r[4] << 24 | cr24(r + 5);
    }
    REG(R_ANSWER) = how | cdb_hirq;
#ifdef CDB_TEST
    t_sum |= cdb_hirq;
#endif
    cdb_hirq = 0;
}

static u32 t_period, t_second;

static void serve(void)                         /* The time, and the host. Also while a disc is looked at */
{
    u8 c[8], r[8];
    u32 now = REG(R_CLOCK), p = !(ctl & C_PLAY) ? SECOND / 60 : ctl & C_FAST ? PERIOD / 2 : PERIOD;
    if (now - t_period >= p) {
        t_period = now - t_period >= 2 * p ? now : t_period + p;
        cdb_period();
        cr_report(r, 0x20);
        answer(A_REPORT, r);
    }
    if (now - t_second >= SECOND) { t_second += SECOND; cdb_second(); }
    if (REG(R_ST) & S_CMD) {
        u32 a = REG(R_CR12), b = REG(R_CR34);
        for (int i = 0; i < 4; i++) { c[i] = a >> (24 - 8 * i); c[4 + i] = b >> (24 - 8 * i); }
        cr_command(c, r);
        answer(A_RESPONSE, r);
    }
    if (cdb_hirq) answer(0, 0);
}

/* The disc on the card, from its image's header and index table (sw/tools/ss_disc_image.py) */
static u32 track[99], indexes[MAX_INDEX];
static cdb_disc found;

static int get(u32 how, u32 sector)             /* Into MY_SLOT; 0: the card failed */
{
    u32 d, from = REG(R_CLOCK);
    ask(how | 0x80000000, sector, MY_SLOT);
    while (!((d = REG(R_DL)) & 0x80000000)) {
        if (REG(R_CLOCK) - from > SECOND) { REG(R_CTL) = ctl | C_FLUSH; return 0; }
        serve();                                /* There is no disc yet: no command reads or stops */
    }
    return !(d & 0x20000000);
}

static const cdb_disc *look(void)
{
    u32 w[5], n;
    if (!get(0x40000000, 0)) return 0;
    words(MY_SLOT, 0, 5);
    for (int i = 0; i < 5; i++) w[i] = word();
    if (w[0] != 0x49414454 || w[1] != 0x4D534154 || w[2] >> 24 != 1) return 0;  /* "IADTMSAT", version 1 */
    found.first = w[2] >> 16; found.last = w[2] >> 8;
    n = (w[4] >> 16 & 0xFF) | (w[4] & 0xFF00);
    if (!found.first || found.first > found.last || found.last > 99 || !n) return 0;
    if (n > MAX_INDEX) n = MAX_INDEX;
    found.leadout = swap(w[3]) + CDB_FAD0;
    found.n_index = n; found.track = track; found.index = indexes;
    for (u32 t = 0; t < 99; t += 33) { words(MY_SLOT, 8 + t, 33); for (int i = 0; i < 33; i++) track[t + i] = swap(word()); }
    if (!get(0, found.leadout - CDB_FAD0)) return 0;
    for (u32 i = 0; i < n; ) {
        u32 k = n - i < 64 ? n - i : 64;
        words(MY_SLOT, i, k);
        while (k--) indexes[i++] = swap(word());
    }
    return &found;
}

/* There is no lid to see: a card that comes is a lid that closes, one that goes a lid that opens.
 * After an error the card is set up anew, so it has gone only when it doesn't come back. */
static void card(void)
{
    static u32 seen;
    if (REG(R_ST) & S_CARD) {
        seen = REG(R_CLOCK);
        if (!disc && st != ST_NODISC && wait != W_OPEN) {
            REG(R_CTL) = (ctl = 0) | C_FLUSH;
            const cdb_disc *d = 0;
            for (int i = 0; i < 3 && !d; i++) d = look();
            cdb_lid(0, d);
        }
    }
    else if (REG(R_CLOCK) - seen > 2 * SECOND) {
        seen = REG(R_CLOCK);
        if (st != ST_OPEN && wait != W_CLOSE) cdb_lid(1, 0);
        REG(R_CTL) = ctl | C_RECHECK;
    }
}

static void work(void)                          /* Once round everything */
{
    u32 d;
    card();
    while ((d = REG(R_DL)) & 0x80000000) cdb_sector(d >> 29 & 1);
    while ((d = REG(R_AUDIO)) & 0x80000000) cdb_audio_done(d);
    serve();
    REG(R_STATUS) = (u32)st << 24 | fad;
}

#ifdef CDB_TEST
#include "fw_test.h"
#endif

int main(void)
{
    ctl = 0; found.first = 0;
    REG(R_CTL) = C_FLUSH;
    cr_stop();
    cdb_power_on();
    t_period = t_second = REG(R_CLOCK);
    for (;;) {
#ifdef CDB_TEST
        test();
#endif
        work();
    }
}
