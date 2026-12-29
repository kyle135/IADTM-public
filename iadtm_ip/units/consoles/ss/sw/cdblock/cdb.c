/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * The Saturn CD block's logic: see cdb.h. Section numbers are 162's unless marked.
 */
#include "cdb.h"

u16 cdb_hirq;

/* ==== Slots: how many hold on to each. A copied sector shares its slot. ==================== */
static u8 s_ref[CDB_SLOTS];

static int slot_new(void)
{
    for (int i = 0; i < CDB_SLOTS; i++) if (!s_ref[i]) { s_ref[i] = 1; return i; }
    return -1;
}

/* ==== The buffer: up to 200 sectors, each partition a list of them (5.3.2) ================= */
typedef struct { u32 fad; u8 slot, next, mode, fn, cn, sm, ci; } entry;
static entry e[CDB_BUF];
static u8  e_free;                              /* The first free one; CDB_NUL ends a list */
static struct { u8 head, tail; u16 n; } part[CDB_SEL];
static u16 b_used;                              /* In partitions, kept for a transfer, reserved for a put */

u16 cdb_free(void) { return CDB_BUF - b_used; }

static void append(u8 p, u8 i)
{
    e[i].next = CDB_NUL;
    if (part[p].n++) e[part[p].tail].next = i; else part[p].head = i;
    part[p].tail = i;
}

/* Take entry number pos out of the partition's list */
static u8 unlink_at(u8 p, u16 pos)
{
    u8 i = part[p].head, prev = CDB_NUL;
    while (pos--) { prev = i; i = e[i].next; }
    if (prev == CDB_NUL) part[p].head = e[i].next; else e[prev].next = e[i].next;
    if (part[p].tail == i) part[p].tail = prev;
    part[p].n--;
    return i;
}

static u8 at(u8 p, u16 pos)
{
    u8 i = part[p].head;
    while (pos--) i = e[i].next;
    return i;
}

static u8 e_new(void) { u8 i = e_free; e_free = e[i].next; return i; }

/* A transfer to the host. A sector of it that is deleted meanwhile keeps its room until the
 * transfer ends (VERIFY), so the slots can't run out: 200, those asked for and the audio. */
static enum { X_NONE, X_GET, X_PUT } x_kind;
static u8  x_slot[CDB_BUF], x_len[CDB_BUF], x_ofs[CDB_BUF];     /* 0: 2048 ... 3: 2352, 4: 2324 */
static u8  x_e[CDB_BUF];                        /* Its entry; CDB_NUL: deleted */
static u16 x_n, x_held;

static void e_drop(u8 i)                        /* Out of its partition for good */
{
    b_used--;
    if (x_kind == X_GET)
        for (u16 k = 0; k < x_n; k++) if (x_e[k] == i) { x_e[k] = CDB_NUL; x_held++; b_used++; }
    s_ref[e[i].slot]--; e[i].next = e_free; e_free = i;
}

/* A range of sectors (5.3.4 (4)): what isn't there is WAIT */
static cdb_ret range(u8 p, u16 *pos, u16 *num)
{
    if (p >= CDB_SEL) return CDB_REJECT;
    u16 n = part[p].n;
    if (!n) return CDB_WAIT;
    if (*pos == CDB_END) *pos = n - 1;
    if (*pos >= n) return CDB_WAIT;
    if (*num == CDB_END) *num = n - *pos;
    if (!*num || *num > n - *pos) return CDB_WAIT;
    return CDB_OK;
}

/* ==== The selectors (5.3) =================================================================== */
typedef struct { u32 fad, num; cdb_subh s; u8 mode, yes, no; } filter;
static filter f[CDB_SEL];
static u8 cd_con, last_buf;

/* The partition that a sector entering filter i ends in, or CDB_NUL: it is deleted */
static u8 route(u8 i, const entry *x)
{
    for (int hops = 0; i != CDB_NUL && hops < CDB_SEL; hops++) {
        const filter *q = &f[i];
        int sub = !((q->mode & 1) && x->fn != q->s.fn) && !((q->mode & 2) && x->cn != q->s.cn) &&
                  !((q->mode & 4) && (x->sm & q->s.smmsk) != q->s.smval) &&
                  !((q->mode & 8) && (x->ci & q->s.cimsk) != q->s.cival);
        if (q->mode & 0x10) sub = !sub;
        int in = !(q->mode & 0x40) || (x->fad >= q->fad && x->fad - q->fad < q->num);
        if (sub && in) return q->yes;
        i = q->no;
    }
    return CDB_NUL;
}

static void conditions(u8 i)
{
    static const cdb_subh none;
    f[i].fad = f[i].num = 0; f[i].s = none; f[i].mode = 0;
}

/* A filter's input has one source (table 5.1): a new connection ends the old one. VERIFY */
static void input_to(u8 i)
{
    if (i == CDB_NUL) return;
    if (cd_con == i) cd_con = CDB_NUL;
    for (int k = 0; k < CDB_SEL; k++) if (f[k].no == i) f[k].no = CDB_NUL;
}

static void header(entry *x)
{
    u8 h[8];
    hal_header(x->slot, h);
    x->mode = h[3];
    /* No subheader but in mode 2: 0 (5.4) */
    x->fn = h[3] == 2 ? h[4] : 0; x->cn = h[3] == 2 ? h[5] : 0;
    x->sm = h[3] == 2 ? h[6] : 0; x->ci = h[3] == 2 ? h[7] : 0;
}

/* ==== The drive (4) ========================================================================= */
enum { D_INIT, D_PLAY, D_SEEK, D_SCAN };
typedef struct { u8 op, mode, rev; cdb_pos a, b; } command;
static const cdb_disc *disc;
static u8  st, next, after;                     /* Now; when the timer ends; then after a seek */
static u8  timer, home, full, check, scan_rev, tries;
static enum { W_NONE, W_OPEN, W_CLOSE } wait;   /* BUSY until the lid is moved by hand */
static command pend; static u8 have_pend;
static u32 fad;                                 /* The current FAD: the sector being read (4.2) */
static u32 r_start, r_end; static u8 r_atype, r_btype;  /* The play range, and how it was given */
static u8  rep, rep_max;
static u32 seconds;
static u8  i_flags, i_ecc, i_retry; static u16 i_standby;
static u8  ring[CDB_AHEAD], ring_n; static u32 rd_fad;  /* Asked for ahead */

/* The track and index at a FAD: the index table's entry before it */
static void place(u32 a, u8 *ctl, u8 *tno, u8 *idx)
{
    if (a >= disc->leadout) { *ctl = disc->track[disc->last - 1] >> 24; *tno = 0xAA; *idx = 1; return; }
    u8 t = disc->first - 1, x = 1, prev = 1;
    for (int i = 0; i < disc->n_index; i++) {
        u8 n = disc->index[i] >> 24;
        if ((disc->index[i] & 0xFFFFFF) + CDB_FAD0 > a && i) break;
        if (n == 0 || (n == 1 && (prev != 0 || i == 0))) t++;
        x = prev = n;
    }
    *tno = t; *idx = x; *ctl = disc->track[t - 1] >> 24;
}
static int is_data(u32 a) { u8 c, t, x; place(a, &c, &t, &x); return (c & 0x40) != 0; }

/* Where index x of track t starts; 0 if there is none. x = 100: where the next track begins,
 * its pause included. */
static u32 index_at(u8 t, u8 x)
{
    u8 k = disc->first - 1, prev = 1;
    for (int i = 0; i < disc->n_index; i++) {
        u8 n = disc->index[i] >> 24;
        if (n == 0 || (n == 1 && (prev != 0 || i == 0))) k++;
        prev = n;
        if ((k == t && n == x) || k > t) return k > t && x != 100 ? 0 : (disc->index[i] & 0xFFFFFF) + CDB_FAD0;
    }
    return x == 100 ? disc->leadout : 0;
}

/* The exceptions of 7.2.3 (6.4) 4) and 5) */
static u32 start_of(cdb_pos p)
{
    if (p.type == POS_DFL) return CDB_FAD0;
    if (p.type == POS_FAD) return p.v;          /* Held to the disc when used */
    u8 t = p.v >> 8, x = p.v;
    if (!t) t = disc->first;
    if (t < disc->first) { t = disc->first; x = 0; }
    if (t > disc->last)  { t = disc->last; x = 0; }
    u32 a = index_at(t, x ? x : 1);
    return a ? a : t < disc->last ? index_at(t + 1, 1) : disc->leadout;
}
static u32 end_of(cdb_pos p)
{
    if (p.type == POS_DFL) return CDB_NOFAD;
    if (p.type == POS_FAD) return (r_start < CDB_FAD0 ? CDB_FAD0 : r_start) + p.v - 1;
    u8 t = p.v >> 8, x = p.v;
    if (!t) t = disc->last;
    if (t < disc->first) { t = disc->first; x = 0; }
    if (t > disc->last)  { t = disc->last; x = 0; }
    if (!x || !index_at(t, x)) return index_at(t, 100) - 1;
    for (u8 y = x + 1; y < 100; y++) { u32 a = index_at(t, y); if (a) return a - 1; }
    return index_at(t, 100) - 1;
}
static u32 hold(u32 a) { return a < CDB_FAD0 ? CDB_FAD0 : a > disc->leadout ? disc->leadout : a; }
static u32 first_fad(void) { return hold(r_start); }
static u32 last_fad(void)  { return r_end >= disc->leadout ? disc->leadout - 1 : r_end; }
static int inside(void)    { return fad >= first_fad() && fad <= last_fad(); }

static void pace(int on) { hal_pace(on, on && is_data(fad) && !(i_flags & 0x10)); }

static void fill(void)
{
    while (ring_n < CDB_AHEAD && rd_fad <= last_fad()) {
        int s = slot_new();
        if (s < 0) break;
        ring[ring_n++] = s;
        hal_read(rd_fad++, s);
    }
}

static void stop_reading(void)
{
    pace(0); hal_flush();
    while (ring_n) s_ref[ring[--ring_n]]--;
    full = 0;
}

/* With no room for a data sector the drive pauses until there is (4.2) */
static int no_room(void)
{
    if (!is_data(fad) || cdb_free()) return 0;
    st = ST_PAUSE; full = 1; seconds = 0; cdb_hirq |= H_BFUL; pace(0);
    return 1;
}
static void go_on(void)                         /* Read on from fad */
{
    st = ST_PLAY;
    fill();
    if (!no_room()) pace(1);
}
static void room(void) { if (full && cdb_free()) { full = 0; go_on(); } }

static void enter(u8 to)
{
    timer = 0;
    switch (to) {
    case ST_SEEK: st = ST_SEEK; timer = CDB_SEEK_PERIODS; next = after; break;
    case ST_PLAY:
        if (inside()) { rd_fad = fad; tries = 0; go_on(); break; }
        check = 1;                              /* fall through */
    case ST_PAUSE:
        st = ST_PAUSE; seconds = 0;
        if (check && !inside()) cdb_hirq |= H_PEND;
        break;
    default: st = to;
    }
}

static void begin(const command *c)
{
    u32 was_a = r_start, was_b = r_end;
    int moved = 0;
    stop_reading();
    if (home) { fad = CDB_FAD0; home = 0; moved = 1; }  /* From home: to the disc's start (4.2) */
    st = ST_BUSY; timer = 1; next = after = ST_PAUSE; check = 0;
    switch (c->op) {
    case D_PLAY:
        if (c->a.type != POS_NOCHG) { r_start = start_of(c->a); r_atype = c->a.type; }
        if (c->b.type != POS_NOCHG) { r_end = end_of(c->b); r_btype = c->b.type; }
        if ((c->mode & 0x7F) != 0x7F) {
            if ((c->mode & 15) != rep_max) rep = 0;
            rep_max = c->mode & 15;
        }
        if (r_start != was_a || r_end != was_b) rep = 0;
        if (c->a.type != POS_NOCHG && !(c->mode & 0x80)) { fad = first_fad(); moved = 1; }
        after = ST_PLAY; check = 1;
        break;
    case D_SEEK:
        if (c->a.type == POS_NOCHG) break;
        if (c->a.type == POS_DFL || (c->a.type == POS_TNO && !(c->a.v & 0xFFFF))) {
            next = ST_STANDBY; home = 1; return;
        }
        fad = hold(start_of(c->a)); moved = 1; check = 1;
        break;
    case D_SCAN: after = ST_SCAN; scan_rev = c->rev; break;
    }
    next = moved ? ST_SEEK : after;
}

/* 4.1: a command is answered BUSY and done later; a new one takes the last one's place */
static cdb_ret drive(command c)
{
    if (st == ST_OPEN || wait == W_CLOSE) { pend = c; have_pend = 1; st = ST_BUSY; wait = W_CLOSE; }
    else if (st == ST_NODISC || wait == W_OPEN) { st = ST_BUSY; wait = W_OPEN; }    /* Table 4.4 */
    else if (disc) begin(&c);
    else { pend = c; have_pend = 1; }           /* The disc is still being looked at */
    return CDB_OK;
}

cdb_ret cdb_open(void)
{
    if (st == ST_OPEN) return CDB_OK;
    if (disc) stop_reading();
    have_pend = 0; timer = 0; st = ST_BUSY; wait = W_OPEN;
    return CDB_OK;
}

void cdb_lid(int open, const cdb_disc *d)
{
    if (open) {
        if (disc) stop_reading();
        if (wait != W_CLOSE) have_pend = 0;
        disc = 0; timer = 0; wait = W_NONE; st = ST_OPEN; home = 0;
        cdb_hirq |= H_DCHG | H_EFLS;
        return;
    }
    disc = d; wait = W_NONE; timer = 0;
    if (!d) { st = ST_NODISC; have_pend = 0; return; }
    fad = CDB_FAD0;
    if (!have_pend) pend.op = D_INIT;
    have_pend = 0;
    begin(&pend);
}

void cdb_period(void)
{
    cdb_hirq |= H_SCDQ;
    if (timer) { if (!--timer) enter(next); return; }
    if (st != ST_SCAN) return;
    if (scan_rev) fad = fad < first_fad() + CDB_SCAN_STEP ? first_fad() - 1 : fad - CDB_SCAN_STEP;
    else fad += CDB_SCAN_STEP;
    if (!inside()) { fad = hold(scan_rev ? first_fad() : last_fad() + 1); st = ST_PAUSE; seconds = 0; cdb_hirq |= H_PEND; }
}

void cdb_second(void)
{
    if (st == ST_PAUSE && !full && ++seconds >= i_standby) st = ST_STANDBY;
}

void cdb_sector(int err)
{
    if (!ring_n || (st != ST_PLAY && st != ST_RETRY)) return;
    if (is_data(fad) && !cdb_free()) {          /* A put or a copy took the last room: read it again later */
        s_ref[ring[0]]--;
        ring[0] = ring[--ring_n];
        stop_reading(); rd_fad = fad; no_room();
        return;
    }
    u8 slot = ring[0];
    ring_n--;
    for (int i = 0; i < ring_n; i++) ring[i] = ring[i + 1];
    if (err && !(i_retry & 0x40 && !(i_retry & 0x80) && tries >= (i_retry & 15))) {
        s_ref[slot]--;
        stop_reading();
        if (!(i_retry & 0x80) && tries >= (i_retry & 15)) { st = ST_ERROR; return; }
        if (tries < 255) tries++;
        st = ST_RETRY; rd_fad = fad; fill(); pace(1);
        return;
    }
    tries = 0; st = ST_PLAY;
    if (is_data(fad)) {
        entry x;
        x.fad = fad; x.slot = slot; header(&x);
        last_buf = route(cd_con, &x);
        if (last_buf != CDB_NUL) { u8 i = e_new(); e[i] = x; append(last_buf, i); b_used++; }
        else s_ref[slot]--;
        cdb_hirq |= H_CSCT;
    }
    else hal_audio(slot);
    if (++fad > last_fad()) {                   /* Repeat (4.2) */
        stop_reading();
        if (rep < rep_max) {
            if (rep < 14) rep++;
            fad = first_fad(); after = ST_PLAY; check = 1; enter(ST_SEEK);
        }
        else { st = ST_PAUSE; seconds = 0; cdb_hirq |= H_PEND; }
    }
    else go_on();
}

void cdb_audio_done(u8 slot) { s_ref[slot]--; if (st == ST_PLAY) fill(); }

/* ==== Transfers (3.4, 8.2.7) ================================================================ */
static u8  x_filter, x_putlen, len_get, len_put;
static u32 act_size;
static u8  q_buf; static u16 q_pos; static u32 q_fad;           /* The last search */
static const u16 WORDS[5] = { 1024, 1168, 1170, 1176, 1162 };

static u8 length(const entry *x, u8 *ofs)       /* 5.4 */
{
    static const u8 from[4] = { 24, 16, 12, 0 };
    *ofs = len_get == 0 && x->mode == 1 ? 16 : from[len_get];
    return len_get == 0 && x->mode == 2 && (x->sm & 0x20) ? 4 : len_get;
}

static void x_drop(void)                        /* What the transfer held on to */
{
    for (u16 i = 0; i < x_n; i++) s_ref[x_slot[i]]--;
    b_used -= x_held;
    x_n = x_held = 0; x_kind = X_NONE;
}

cdb_ret cdb_get(u8 p, u16 pos, u16 num, int del)
{
    cdb_ret r = range(p, &pos, &num);
    if (r) return r;
    if (x_kind) return CDB_WAIT;                                /* VERIFY: one at a time */
    for (x_n = 0; x_n < num; x_n++) {
        entry *x = &e[x_e[x_n] = at(p, pos + x_n)];
        x_slot[x_n] = x->slot; s_ref[x->slot]++;
        x_len[x_n] = length(x, &x_ofs[x_n]);
    }
    x_kind = X_GET;
    if (del) for (u16 i = 0; i < num; i++) e_drop(unlink_at(p, pos));
    cdb_hirq |= H_DRDY;
    return CDB_OK;
}

cdb_ret cdb_put(u8 i, u16 num)
{
    if (i >= CDB_SEL || !num || num > CDB_BUF) return CDB_REJECT;
    if (x_kind) return CDB_WAIT;
    if (num > cdb_free()) return CDB_WAIT;                      /* 8.2.7 7.5 */
    x_n = 0;
    for (int s; x_n < num && (s = slot_new()) >= 0; x_n++) {
        x_slot[x_n] = s; x_len[x_n] = len_put; x_ofs[x_n] = len_put == 0 ? 24 : len_put == 1 ? 16 : len_put == 2 ? 12 : 0;
    }
    if (x_n < num) { x_drop(); cdb_hirq |= H_EHST; return CDB_OK; }     /* Table 3.3 */
    x_held = num; b_used += num; x_filter = i; x_putlen = len_put; x_kind = X_PUT;
    cdb_hirq |= H_DRDY;
    return CDB_OK;
}

u16 cdb_xfer_n(void) { return x_kind ? x_n : 0; }
void cdb_xfer_piece(u16 i, u8 *slot, u16 *ofs, u16 *words) { *slot = x_slot[i]; *ofs = x_ofs[i]; *words = WORDS[x_len[i]]; }

int32_t cdb_xfer_end(u32 host)
{
    u32 all = 0;
    if (!x_kind) return -1;
    for (u16 i = 0; i < x_n; i++) all += WORDS[x_len[i]];
    if (x_kind == X_PUT)                        /* All of them, also if it was cut short */
        for (u16 i = 0; i < x_n; i++) {
            entry x;
            static const u8 dec[2] = { 10, 1 };
            u8 h[8];
            x.slot = x_slot[i]; x.fad = 0; x.mode = x.fn = x.cn = x.sm = x.ci = 0;
            if (x_putlen >= 2) {                /* A header came with it: its address, BCD */
                u32 v[3];
                hal_header(x.slot, h);
                for (int k = 0; k < 3; k++) v[k] = (h[k] >> 4) * dec[0] + (h[k] & 15) * dec[1];
                x.fad = (v[0] * 60 + v[1]) * 75 + v[2];
                header(&x);
            }
            else if (x_putlen == 1) {           /* A subheader, no mode: mode 2 (5.4 (c)). VERIFY */
                hal_header(x.slot, h);
                x.mode = 2; x.fn = h[4]; x.cn = h[5]; x.sm = h[6]; x.ci = h[7];
            }
            u8 to = route(x_filter, &x);
            if (to != CDB_NUL) { u8 n = e_new(); s_ref[x.slot]++; e[n] = x; append(to, n); b_used++; }
        }
    x_drop();
    cdb_hirq |= H_EHST;
    room();
    return host < all ? host : all;
}

cdb_ret cdb_del(u8 p, u16 pos, u16 num)
{
    cdb_ret r = range(p, &pos, &num);
    if (r) return r;
    for (u16 i = 0; i < num; i++) e_drop(unlink_at(p, pos));
    cdb_hirq |= H_EHST;
    room();
    return CDB_OK;
}

cdb_ret cdb_copy(u8 p, u16 pos, u16 num, u8 to, int move)
{
    u8 list[CDB_BUF];
    cdb_ret r = range(p, &pos, &num);
    if (r) return r;
    if (to >= CDB_SEL) return CDB_REJECT;
    if (!move && num > cdb_free()) return CDB_WAIT;             /* 8.2.7 7.6 */
    /* A partition copied to itself grows only at its end, behind the range */
    for (u16 i = 0; i < num; i++) list[i] = move ? unlink_at(p, pos) : at(p, pos + i);
    for (u16 i = 0; i < num; i++) {
        u8 k = list[i], b = route(to, &e[k]);
        if (move) { if (b != CDB_NUL) append(b, k); else e_drop(k); }
        else if (b != CDB_NUL) {
            u8 n = e_new();
            e[n] = e[k]; s_ref[e[k].slot]++; append(b, n); b_used++;
        }
    }
    cdb_hirq |= H_ECPY;
    room();
    return CDB_OK;
}

cdb_ret cdb_set_len(u8 g, u8 p)
{
    if ((g > 3 && g != 0xFF) || (p > 3 && p != 0xFF)) return CDB_REJECT;
    if (g != 0xFF) len_get = g;
    if (p != 0xFF) len_put = p;
    cdb_hirq |= H_ESEL;
    return CDB_OK;
}

/* ==== What the buffer has (8.2.6) =========================================================== */
cdb_ret cdb_count(u8 p, u16 *n) { if (p >= CDB_SEL) return CDB_REJECT; *n = part[p].n; return CDB_OK; }

cdb_ret cdb_calc_size(u8 p, u16 pos, u16 num)
{
    cdb_ret r = range(p, &pos, &num);
    if (r) return r;
    u8 o;
    act_size = 0;
    for (u8 i = at(p, pos); num--; i = e[i].next) act_size += WORDS[length(&e[i], &o)];
    cdb_hirq |= H_ESEL;
    return CDB_OK;
}
u32 cdb_get_size(void) { return act_size; }

cdb_ret cdb_info(u8 p, u16 pos, cdb_sct *s)
{
    u16 one = 1;
    cdb_ret r = range(p, &pos, &one);
    if (r) return r;
    const entry *x = &e[at(p, pos)];
    s->fad = x->fad; s->fn = x->fn; s->cn = x->cn; s->sm = x->sm; s->ci = x->ci;
    return CDB_OK;
}

cdb_ret cdb_search(u8 p, u16 pos, u32 want)
{
    u16 num = CDB_END;
    cdb_ret r = range(p, &pos, &num);
    if (r) return r;
    q_buf = p; q_pos = CDB_END; q_fad = 0;
    for (u8 i = at(p, pos); num--; i = e[i].next, pos++)
        if (e[i].fad <= want && (q_pos == CDB_END || e[i].fad > q_fad)) { q_pos = pos; q_fad = e[i].fad; }
    cdb_hirq |= H_ESEL;
    return CDB_OK;
}
void cdb_get_search(u8 *p, u16 *pos, u32 *a) { *p = q_buf; *pos = q_pos; *a = q_fad; }

/* ==== Setting the selectors (8.2.4, 8.2.5) ================================================== */
static cdb_ret set_done(void) { cdb_hirq |= H_ESEL; return CDB_OK; }

cdb_ret cdb_set_cd(u8 i)
{
    if (i >= CDB_SEL && i != CDB_NUL) return CDB_REJECT;
    input_to(i); cd_con = i;
    return set_done();
}
u8 cdb_get_cd(void) { return cd_con; }
u8 cdb_last_buf(void) { return last_buf; }

cdb_ret cdb_set_range(u8 i, u32 a, u32 n)
{
    if (i >= CDB_SEL) return CDB_REJECT;
    f[i].fad = a; f[i].num = n;
    return set_done();
}
cdb_ret cdb_get_range(u8 i, u32 *a, u32 *n)
{
    if (i >= CDB_SEL) return CDB_REJECT;
    *a = f[i].fad; *n = f[i].num;
    return CDB_OK;
}
cdb_ret cdb_set_subh(u8 i, const cdb_subh *s) { if (i >= CDB_SEL) return CDB_REJECT; f[i].s = *s; return set_done(); }
cdb_ret cdb_get_subh(u8 i, cdb_subh *s) { if (i >= CDB_SEL) return CDB_REJECT; *s = f[i].s; return CDB_OK; }
cdb_ret cdb_set_mode(u8 i, u8 m)
{
    if (i >= CDB_SEL) return CDB_REJECT;
    if (m & 0x80) conditions(i); else f[i].mode = m & 0x5F;
    return set_done();
}
cdb_ret cdb_get_mode(u8 i, u8 *m) { if (i >= CDB_SEL) return CDB_REJECT; *m = f[i].mode; return CDB_OK; }
cdb_ret cdb_set_con(u8 i, u8 which, u8 buf, u8 other)
{
    if (i >= CDB_SEL || ((which & 1) && buf >= CDB_SEL && buf != CDB_NUL) ||
        ((which & 2) && other >= CDB_SEL && other != CDB_NUL)) return CDB_REJECT;
    if (which & 1) f[i].yes = buf;
    if (which & 2) { input_to(other); f[i].no = other; }
    return set_done();
}
cdb_ret cdb_get_con(u8 i, u8 *buf, u8 *other)
{
    if (i >= CDB_SEL) return CDB_REJECT;
    *buf = f[i].yes; *other = f[i].no;
    return CDB_OK;
}

static void clear(u8 p) { while (part[p].n) e_drop(unlink_at(p, 0)); }

cdb_ret cdb_reset_sel(u8 flags, u8 buf)
{
    if (!flags) { if (buf >= CDB_SEL) return CDB_REJECT; clear(buf); }
    for (u8 i = 0; i < CDB_SEL; i++) {
        if (flags & 0x04) clear(i);
        if (flags & 0x10) conditions(i);
        if (flags & 0x40) f[i].yes = i;
        if (flags & 0xA0) f[i].no = CDB_NUL;    /* An input without a source has no false output on it */
    }
    if (flags & 0x20) cd_con = CDB_NUL;
    room();
    return set_done();
}

/* ==== Common (8.2.1), and the subcode ======================================================= */
static void defaults(void)                      /* Host information (5.5) */
{
    if (x_kind) x_drop();
    cdb_reset_sel(0xFC, 0);
    last_buf = CDB_NUL;
    r_start = CDB_FAD0; r_end = CDB_NOFAD; r_atype = r_btype = POS_DFL;
    rep = rep_max = 0; len_get = len_put = 0; act_size = 0;
    q_buf = 0; q_pos = 0; q_fad = 0;
    i_flags = i_ecc = i_retry = 0; i_standby = 180;
}

void cdb_power_on(void)
{
    for (int i = 0; i < CDB_SLOTS; i++) s_ref[i] = 0;
    for (int i = 0; i < CDB_BUF; i++) e[i].next = i + 1 < CDB_BUF ? i + 1 : CDB_NUL;
    for (int i = 0; i < CDB_SEL; i++) part[i].n = 0;
    e_free = 0; b_used = 0; ring_n = 0; x_kind = X_NONE; x_n = x_held = 0;
    disc = 0; st = ST_BUSY; wait = W_NONE; have_pend = timer = home = full = 0; seconds = 0; fad = CDB_FAD0;
    defaults();
    cdb_hirq = 0;
}

cdb_ret cdb_init(u8 flags, u16 standby, u8 ecc, u8 retry)
{
    static const command pause = { .op = D_INIT };
    if ((flags & 0x81) == 1) {                  /* Soft reset: the rest is ignored, no drive command */
        full = 0;
        defaults();
        if (disc && wait == W_NONE && st != ST_PAUSE && st != ST_STANDBY && st != ST_ERROR) begin(&pause);  /* VERIFY */
        else if (disc && wait == W_NONE) stop_reading();
        cdb_hirq |= H_ESEL;
        return CDB_OK;
    }
    if (!(flags & 0x80)) i_flags = flags;
    if (standby != 0xFFFF) i_standby = standby ? standby : 180;
    if (ecc != 0xFF) i_ecc = ecc;
    if (retry != 0xFF) i_retry = retry;
    return drive(pause);
}

cdb_ret cdb_play(cdb_pos a, cdb_pos b, u8 mode)
{
    /* Track and frame address don't mix, held ones included (6.5 3)) */
    u8 ta = a.type == POS_NOCHG ? r_atype : a.type, tb = b.type == POS_NOCHG ? r_btype : b.type;
    if (a.type > POS_NOCHG || b.type > POS_NOCHG) return CDB_REJECT;
    if ((ta == POS_FAD && tb == POS_TNO) || (ta == POS_TNO && tb == POS_FAD)) return CDB_REJECT;
    return drive((command){ .op = D_PLAY, .mode = mode, .a = a, .b = b });
}
cdb_ret cdb_seek(cdb_pos p) { return p.type > POS_NOCHG ? CDB_REJECT : drive((command){ .op = D_SEEK, .a = p }); }
cdb_ret cdb_scan(int rev) { return drive((command){ .op = D_SCAN, .rev = rev != 0 }); }

void cdb_get_report(cdb_report *r)              /* 7.2.4 4) */
{
    r->status = st;
    if (!disc || st == ST_ERROR || home) {
        r->flgrep = r->ctladr = r->tno = r->idx = 0xFF; r->fad = CDB_NOFAD;
        return;
    }
    place(fad, &r->ctladr, &r->tno, &r->idx);
    r->fad = fad;
    r->flgrep = rep | ((r->ctladr & 0x40) && st != ST_SEEK && st != ST_SCAN ? 0x80 : 0);
}

cdb_ret cdb_subq(u8 q[10])                      /* 7.2.5 1) */
{
    cdb_report r;
    cdb_get_report(&r);
    u32 p = CDB_NOFAD;
    if (r.tno != 0xFF) {
        u32 a = r.tno == 0xAA ? disc->leadout : (disc->track[r.tno - 1] & 0xFFFFFF) + CDB_FAD0;
        p = r.fad >= a ? r.fad - a : a - r.fad;     /* A pause counts down to the track */
    }
    q[0] = r.ctladr; q[1] = r.tno; q[2] = r.idx;
    q[3] = p >> 16; q[4] = p >> 8; q[5] = p; q[6] = 0;
    q[7] = r.fad >> 16; q[8] = r.fad >> 8; q[9] = r.fad;
    return CDB_OK;
}

/* While the disc is looked at: WAIT. With the tray open or no disc all of it is FFh (8.2.1 1.5, 1.6) */
static int looking(void) { return !disc && wait == W_NONE && st != ST_OPEN && st != ST_NODISC; }

cdb_ret cdb_toc(u32 toc[102])                   /* 7.2.3 1) */
{
    if (looking()) return CDB_WAIT;
    if (!disc) { for (int t = 0; t < 102; t++) toc[t] = 0xFFFFFFFF; return CDB_OK; }
    for (int t = 1; t <= 99; t++) toc[t - 1] = t < disc->first || t > disc->last ? 0xFFFFFFFF : disc->track[t - 1] + CDB_FAD0;
    u32 c1 = disc->track[disc->first - 1] & 0xFF000000, c2 = disc->track[disc->last - 1] & 0xFF000000;
    toc[99]  = c1 | (u32)disc->first << 16;     /* PSEC and PFRAME: 0. VERIFY */
    toc[100] = c2 | (u32)disc->last << 16;
    toc[101] = c2 | disc->leadout;
    return CDB_OK;
}

cdb_ret cdb_session(u8 n, u32 *s)               /* 7.2.3 2): one session */
{
    if (looking()) return CDB_WAIT;
    *s = !disc ? 0xFFFFFFFF : n == 0 ? 1u << 24 | disc->leadout : n == 1 ? (u32)disc->first << 24 | CDB_FAD0 : 0xFFFFFFFF;
    return CDB_OK;
}
