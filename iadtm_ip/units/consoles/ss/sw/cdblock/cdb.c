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
enum { D_INIT, D_PLAY, D_SEEK, D_SCAN, D_FILE };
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
/* A file command at work reads sectors f_from to f_to, whatever the play range is */
static enum { F_NONE, F_VOLUME, F_DIR, F_FILE, F_CHECK } f_op;
static u32 f_from, f_to;
static u8  disc_kind;                           /* The last disc check found: 4, a Saturn disc; else 0 */
static u8  f_held;                              /* The table has a directory's files */
static int  f_sector(const entry *x);
static void f_done(void);
static void f_stop(void);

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
static u32 first_fad(void) { return hold(f_op ? f_from : r_start); }
static u32 last_fad(void)
{
    u32 a = f_op ? f_to : r_end;
    return a >= disc->leadout ? disc->leadout - 1 : a;
}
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
        if (f_op) f_stop(); else check = 1;     /* A file that isn't on this disc */
        /* fall through */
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
    case D_FILE:                                /* The play range becomes the whole disc (6.2) */
        r_start = CDB_FAD0; r_end = CDB_NOFAD; r_atype = r_btype = POS_DFL; rep = rep_max = 0;
        fad = first_fad(); moved = 1; after = ST_PLAY;
        break;
    }
    next = moved ? ST_SEEK : after;
}

/* 4.1: a command is answered BUSY and done later; a new one takes the last one's place */
static cdb_ret drive(command c)
{
    f_stop();                                   /* The drive is wanted for something else. VERIFY */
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
    f_stop();
    have_pend = 0; timer = 0; st = ST_BUSY; wait = W_OPEN;
    return CDB_OK;
}

void cdb_lid(int open, const cdb_disc *d)
{
    f_op = F_NONE; f_held = 0; disc_kind = 0;   /* Another disc's */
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
        if (!(i_retry & 0x80) && tries >= (i_retry & 15)) { f_stop(); st = ST_ERROR; return; }
        if (tries < 255) tries++;
        st = ST_RETRY; rd_fad = fad; fill(); pace(1);
        return;
    }
    tries = 0; st = ST_PLAY;
    int enough = 0;                             /* A directory needs to be read no further */
    if (is_data(fad)) {
        entry x;
        x.fad = fad; x.slot = slot; header(&x);
        cdb_hirq |= H_CSCT;
        if (f_op && f_op != F_FILE) { enough = f_sector(&x); s_ref[slot]--; }
        else {
            last_buf = route(cd_con, &x);
            if (last_buf != CDB_NUL) { u8 i = e_new(); e[i] = x; append(last_buf, i); b_used++; }
            else s_ref[slot]--;
        }
    }
    else hal_audio(slot);
    if (enough == 2) return;                    /* It has begun to read the root */
    if (++fad > last_fad() || enough) {         /* Repeat (4.2) */
        stop_reading();
        if (f_op) { st = ST_PAUSE; seconds = 0; f_done(); }
        else if (rep < rep_max) {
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
    u8 i = at(p, pos);
    for (x_n = 0; x_n < num; x_n++, i = e[i].next) {
        entry *x = &e[x_e[x_n] = i];
        x_slot[x_n] = x->slot; s_ref[x->slot]++;
        x_len[x_n] = length(x, &x_ofs[x_n]);
    }
    if (del) for (u16 k = 0; k < num; k++) {    /* They keep their room, as in e_drop, which would look for each */
        e_drop(unlink_at(p, pos));
        x_e[k] = CDB_NUL; x_held++; b_used++;
    }
    x_kind = X_GET;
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

/* ==== The disc's files (6, 8.2.8): ISO 9660 ================================================= */
static u32 f_tab[CDB_FILES + 2][3];             /* As the host gets them (7.2.6 6.7): FAD, bytes, unit | gap | FN | attributes */
static u32 f_first, f_at; static u16 f_n; static u8 f_end;      /* fid of the third entry; the record's now; held; the last is */

static u32 sectors(u32 bytes) { return bytes / 2048 + (bytes % 2048 != 0); }
static void f_begin(u8 op, u32 from, u32 n)
{
    static const command file = { .op = D_FILE };
    f_op = op; f_from = from > disc->leadout ? disc->leadout : from;
    f_to = f_from + n - 1;
    begin(&file);
}
static void f_done(void)                        /* The end of what there was to read */
{
    if (f_op == F_DIR) f_held = f_at >= 2;      /* A volume not found leaves nothing held */
    f_op = F_NONE; cdb_hirq |= H_EFLS;
}
static void f_stop(void)
{
    if (!f_op) return;                          /* A directory's leaves nothing held (8.6) */
    f_op = F_NONE; cdb_hirq |= H_EFLS;
}

static u32 f_buf[16]; static u16 f_line;        /* 64 bytes of the sector */
static u8 byte(const entry *x, u32 a)
{
    if (a / 64 != f_line) { f_line = a / 64; hal_words(x->slot, (x->mode == 2 ? 6 : 4) + f_line * 16, f_buf, 16); }
    return f_buf[a / 4 % 16] >> (24 - a % 4 * 8);
}
static u32 four(const entry *x, u32 a)
{
    u32 v = 0;
    for (int i = 0; i < 4; i++) v = v << 8 | byte(x, a + i);
    return v;
}
/* The directory record (ECMA-119 9.1) at byte a, as the host gets it */
static void record(const entry *x, u32 a, u32 w[3])
{
    u8 len = byte(x, a), name = byte(x, a + 32), atr = byte(x, a + 25) & 2, fn = 0;
    u32 xa = 33 + name + (~name & 1);
    w[0] = four(x, a + 6) + byte(x, a + 1) + CDB_FAD0;
    w[1] = four(x, a + 14);
    w[2] = byte(x, a + 26) << 8 | byte(x, a + 27);
    if (xa + 14 <= len && byte(x, a + xa + 6) == 'X' && byte(x, a + xa + 7) == 'A') {   /* CD-ROM XA's system use */
        atr |= byte(x, a + xa + 4) & 0xF8; fn = byte(x, a + xa + 8);
    }
    w[2] = w[2] << 16 | fn << 8 | atr;
}
static int is_dir(const u32 w[3]) { return (w[2] & 0xF8 ? w[2] & 0x80 : w[2] & 2) != 0; }

static int f_sector(const entry *x)             /* 1: no more of them are needed */
{
    f_line = 0xFFFF;
    if (f_op == F_CHECK) {                      /* "SEGA SEGASATURN " */
        if (four(x, 0) == 0x53454741 && four(x, 4) == 0x20534547 && four(x, 8) == 0x41534154 && four(x, 12) == 0x55524E20)
            disc_kind = 4;
        return 1;
    }
    if (f_op == F_VOLUME) {
        if (four(x, 0) != 0x01434430 || byte(x, 4) != '0' || byte(x, 5) != '1') return 1;
        record(x, 156, f_tab[0]);
        f_first = 2; f_at = f_n = 0;
        if (cd_con != CDB_NUL) { f[cd_con].fad = f_tab[0][0]; f[cd_con].num = sectors(f_tab[0][1]); }
        f_begin(F_DIR, f_tab[0][0], sectors(f_tab[0][1]));
        return 2;
    }
    for (u32 a = 0, n; a + 34 <= 2048 && (n = byte(x, a)) >= 34 && a + n <= 2048; a += n, f_at++) {
        if (f_at < 2) record(x, a, f_tab[f_at]);
        else if (f_at < f_first) ;
        else if (f_n == CDB_FILES) { f_end = 0; return 1; }
        else record(x, a, f_tab[2 + f_n++]);
    }
    return 0;
}

/* The filter gets the CD, and gives to the partition of its number (6.2, table 6.1) */
static void f_select(u8 i, u32 from, u32 n, u8 fn, u8 mode)
{
    input_to(i); cd_con = i;
    f[i].yes = i; f[i].no = CDB_NUL;
    f[i].fad = from; f[i].num = n; f[i].mode = mode;
    if (mode & 1) f[i].s.fn = fn;
}
static cdb_ret f_ready(u8 i)
{
    if (i >= CDB_SEL) return CDB_REJECT;
    return !disc || wait != W_NONE || f_op ? CDB_WAIT : CDB_OK;         /* One at a time. VERIFY */
}
static const u32 *f_get(u32 fid)
{
    if (!f_held) return 0;
    if (fid < 2) return f_tab[fid];
    return fid >= f_first && fid - f_first < f_n ? f_tab[2 + fid - f_first] : 0;
}
static cdb_ret f_dir(u8 i, u32 from, u32 bytes, u32 first)
{
    u32 n = sectors(bytes);
    f_select(i, from, n, 0, 0x40);
    f_first = first < 2 ? 2 : first; f_at = f_n = 0; f_end = 1; f_held = 0;
    if (n) f_begin(F_DIR, from, n); else cdb_hirq |= H_EFLS;
    return CDB_OK;
}

cdb_ret cdb_chg_dir(u8 i, u32 fid)
{
    cdb_ret r = f_ready(i);
    if (r) return r;
    if (fid == CDB_NOFID) {
        f_select(i, CDB_FAD0 + 16, 1, 0, 0x40);
        f_end = 1; f_held = 0;
        if (is_data(CDB_FAD0 + 16)) f_begin(F_VOLUME, CDB_FAD0 + 16, 1);
        else cdb_hirq |= H_EFLS;                /* An audio disc has no files */
        return CDB_OK;
    }
    const u32 *w = f_get(fid);
    return w && is_dir(w) ? f_dir(i, w[0], w[1], 2) : CDB_REJECT;
}
cdb_ret cdb_read_dir(u8 i, u32 fid)
{
    cdb_ret r = f_ready(i);
    if (r) return r;
    return f_held && fid != CDB_NOFID ? f_dir(i, f_tab[0][0], f_tab[0][1], fid) : CDB_REJECT;
}
cdb_ret cdb_file_scope(u32 *first, u16 *n, u8 *end)
{
    if (f_op == F_VOLUME || f_op == F_DIR) return CDB_WAIT;
    if (!f_held) return CDB_REJECT;             /* 6.2 */
    *first = f_first; *n = f_n; *end = f_end;
    return CDB_OK;
}
cdb_ret cdb_file_info(u32 fid, const u32 **w, u16 *files)
{
    if (f_op == F_VOLUME || f_op == F_DIR) return CDB_WAIT;
    *files = fid == CDB_NOFID ? f_n : 1;
    *w = fid == CDB_NOFID ? f_held && f_n ? f_tab[2] : 0 : f_get(fid);
    return *w ? CDB_OK : CDB_REJECT;
}
cdb_ret cdb_read_file(u8 i, u32 fid, u32 offset)
{
    cdb_ret r = f_ready(i);
    if (r) return r;
    const u32 *w = f_get(fid);
    if (!w) return CDB_REJECT;
    u32 n = sectors(w[1]), unit = w[2] >> 24, gap = w[2] >> 16 & 0xFF;
    if (offset >= n && (offset || n)) return CDB_REJECT;                /* VERIFY */
    if (unit && gap && n) {                     /* Interleaved: its sectors come in units with gaps between */
        n += (n - 1) / unit * gap;
        offset += offset / unit * gap;
    }
    f_select(i, w[0] + offset, n - offset, w[2] >> 8, 0x41);
    if (n) f_begin(F_FILE, w[0] + offset, n - offset); else cdb_hirq |= H_EFLS;
    return CDB_OK;
}
cdb_ret cdb_abort_file(void)                    /* 8.6 */
{
    static const command pause = { .op = D_INIT };
    if (f_op) { f_stop(); begin(&pause); }
    cdb_hirq |= H_EFLS;
    return CDB_OK;
}

/* The disc check (commands E0, E1; no manual has it). A real one reads what an image doesn't have, so
 * ours reads the disc's first sector, which begins with the system's name on a Saturn disc. VERIFY: its
 * time, and the values other than 4 */
static int looking(void);
cdb_ret cdb_check(void)
{
    if (looking() || f_op) return CDB_WAIT;
    disc_kind = 0;
    if (disc && wait == W_NONE && is_data(CDB_FAD0)) f_begin(F_CHECK, CDB_FAD0, 1);
    else cdb_hirq |= H_EFLS;
    return CDB_OK;
}
u8 cdb_checked(void) { return disc_kind; }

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
    e_free = 0; b_used = 0; ring_n = 0; f_op = F_NONE; f_held = 0; disc_kind = 0; x_kind = X_NONE; x_n = x_held = 0;
    disc = 0; st = ST_BUSY; wait = W_NONE; have_pend = timer = home = full = 0; seconds = 0; fad = CDB_FAD0;
    defaults();
    cdb_hirq = 0;
}

cdb_ret cdb_init(u8 flags, u16 standby, u8 ecc, u8 retry)
{
    static const command pause = { .op = D_INIT };
    if ((flags & 0x81) == 1) {                  /* Soft reset: the rest is ignored, no drive command */
        f_stop(); f_held = 0;                   /* 5.5 */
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

/* One session (7.2.3 2)): its first track and its start, counted from FAD 150 (the BIOS adds the
 * 150 itself before it plays the first sectors); 0: how many there are, and the lead-out's FAD
 * (VERIFY: the BIOS uses the number alone). */
cdb_ret cdb_session(u8 n, u32 *s)
{
    if (looking()) return CDB_WAIT;
    *s = !disc ? 0xFFFFFFFF : n == 0 ? 1u << 24 | disc->leadout : n == 1 ? (u32)disc->first << 24 : 0xFFFFFFFF;
    return CDB_OK;
}
