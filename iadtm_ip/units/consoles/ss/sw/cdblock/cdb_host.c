/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * cdb.c on the host, for sw/tools/cdb_test.py: a command a line on stdin (a name and decimal
 * numbers), its answer and the whole visible state a line on stdout. The hardware is a list
 * of the sectors asked for; `sector` hands the first over. The disc comes with `disc`. After
 * each command the books are checked: every slot held as often as it is used.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cdb.c"

static struct { u32 fad; u8 h[8]; } slot[CDB_SLOTS];
static struct { u32 fad; u8 slot; } q[64];
static int qn, on, spd, aud[4], an;
static u32 aud_last;
static u32 trk[99], ind[600];
static cdb_disc dsc;

/* A sector's header from its FAD: cdb_test.py has the same */
static void make(u32 a, u8 *h)
{
    memset(h, 0, 8);
    h[3] = a % 3 ? 2 : 1;
    if (h[3] == 2) { h[4] = a % 4; h[5] = a / 2 % 3; h[6] = (a * 37) & 255; h[7] = a / 5 % 7; }
    else { h[4] = 0x55; h[5] = 0x66; h[6] = 0x77; h[7] = 0x88; }     /* User data, no subheader */
}
void hal_read(u32 fad, u8 s) { q[qn].fad = fad; q[qn++].slot = s; }
void hal_flush(void) { qn = 0; }
void hal_pace(int o, int f) { on = o; spd = f; }
void hal_audio(u8 s) { aud_last = slot[s].fad; aud[an++] = s; if (an > 2) { u8 x = aud[0]; aud[0] = aud[1]; aud[1] = aud[2]; an = 2; cdb_audio_done(x); } }
void hal_header(u8 s, u8 h[8]) { memcpy(h, slot[s].h, 8); }

static void books(const char *line)
{
    int ref[CDB_SLOTS] = { 0 }, n = 0, used = 0;
    for (int p = 0; p < CDB_SEL; p++) {
        int k = 0;
        for (u8 i = part[p].head; k < part[p].n; i = e[i].next, k++) { ref[e[i].slot]++; if (k == part[p].n - 1 && (e[i].next != CDB_NUL || part[p].tail != i)) used = 1000; }
        n += k;
    }
    used += n + x_held;
    for (u8 i = e_free; i != CDB_NUL; i = e[i].next) n++;
    for (int i = 0; i < x_n; i++) ref[x_slot[i]]++;
    for (int i = 0; i < ring_n; i++) ref[ring[i]]++;
    for (int i = 0; i < an; i++) ref[aud[i]]++;
    int bad = n != CDB_BUF || used != b_used || ring_n != qn;
    for (int i = 0; i < CDB_SLOTS; i++) bad |= ref[i] != s_ref[i];
    if (bad) { printf("BOOKS after %s\n", line); exit(1); }
}

int main(void)
{
    char line[4000], c[32];
    long a[8];
    cdb_power_on();
    while (fgets(line, sizeof line, stdin)) {
        char *t = strtok(line, " \n");
        int n = 0;
        long r = 0;
        if (!t) continue;
        snprintf(c, sizeof c, "%s", t);
#define IS(x) (!strcmp(c, x))
        if (IS("disc")) {                       /* first last leadout n_index, tracks, index */
            long v[4];
            for (int i = 0; i < 4; i++) v[i] = atol(strtok(0, " \n"));
            memset(trk, 0, sizeof trk);
            for (int i = v[0]; i <= v[1]; i++) trk[i - 1] = strtoul(strtok(0, " \n"), 0, 10);
            for (int i = 0; i < v[3]; i++) ind[i] = strtoul(strtok(0, " \n"), 0, 10);
            dsc = (cdb_disc){ v[0], v[1], v[2], trk, ind, v[3] };
            printf("disc\n");
            continue;
        }
        memset(a, 0, sizeof a);
        while (n < 8 && (t = strtok(0, " \n"))) a[n++] = atol(t);
        char x[4000] = "";
        cdb_hirq = 0;
        if (IS("power")) { qn = on = an = 0; aud_last = 0; cdb_power_on(); }
        else if (IS("lid")) cdb_lid(a[0], a[1] ? &dsc : 0);
        else if (IS("sector")) {
            r = on && qn;
            if (r) {
                u32 fd = q[0].fad; u8 s = q[0].slot;
                memmove(q, q + 1, --qn * sizeof q[0]);
                slot[s].fad = fd; make(fd, slot[s].h);
                sprintf(x, "%u@%d", fd, spd);
                cdb_sector(a[0]);
            }
        }
        else if (IS("period")) cdb_period();
        else if (IS("second")) for (long i = 0; i < a[0]; i++) cdb_second();
        else if (IS("init")) r = cdb_init(a[0], a[1], a[2], a[3]);
        else if (IS("open")) r = cdb_open();
        else if (IS("play")) r = cdb_play((cdb_pos){ a[0], a[1] }, (cdb_pos){ a[2], a[3] }, a[4]);
        else if (IS("seek")) r = cdb_seek((cdb_pos){ a[0], a[1] });
        else if (IS("scan")) r = cdb_scan(a[0]);
        else if (IS("setcd")) r = cdb_set_cd(a[0]);
        else if (IS("range")) r = cdb_set_range(a[0], a[1], a[2]);
        else if (IS("subh")) { cdb_subh s = { a[1], a[2], a[3], a[4], a[5], a[6] }; r = cdb_set_subh(a[0], &s); }
        else if (IS("mode")) r = cdb_set_mode(a[0], a[1]);
        else if (IS("con")) r = cdb_set_con(a[0], a[1], a[2], a[3]);
        else if (IS("filter")) {
            u32 fa = 0, nu = 0; cdb_subh s = { 0 }; u8 m = 0, y = 0, no = 0;
            r = cdb_get_range(a[0], &fa, &nu) | cdb_get_subh(a[0], &s) | cdb_get_mode(a[0], &m) | cdb_get_con(a[0], &y, &no);
            sprintf(x, "%u %u %d %d %d %d %d %d %d %d %d", fa, nu, s.fn, s.cn, s.smmsk, s.smval, s.cimsk, s.cival, m, y, no);
        }
        else if (IS("resetsel")) r = cdb_reset_sel(a[0], a[1]);
        else if (IS("calc")) r = cdb_calc_size(a[0], a[1], a[2]);
        else if (IS("info")) { cdb_sct s; r = cdb_info(a[0], a[1], &s); if (!r) sprintf(x, "%u %d %d %d %d", s.fad, s.fn, s.cn, s.sm, s.ci); }
        else if (IS("search")) { u8 p; u16 o; u32 fd; r = cdb_search(a[0], a[1], a[2]); cdb_get_search(&p, &o, &fd); sprintf(x, "%d %d %u", p, o, fd); }
        else if (IS("len")) r = cdb_set_len(a[0], a[1]);
        else if (IS("get")) r = cdb_get(a[0], a[1], a[2], a[3]);
        else if (IS("put")) {
            r = cdb_put(a[0], a[1]);
            for (int i = 0; x_kind == X_PUT && r == 0 && i < x_n; i++) {
                u8 *h = slot[x_slot[i]].h;
                slot[x_slot[i]].fad = 1000000 + a[2] + i;
                memset(h, 0, 8);
                if (x_putlen >= 1) make(a[2] + i, h);
                if (x_putlen == 1) memset(h, 0, 4);
                if (x_putlen >= 2) { h[0] = 0x12; h[1] = 0x34; h[2] = (i / 10 % 7) * 16 + i % 10; }
            }
        }
        else if (IS("end")) {
            char *o = x;
            for (int i = 0; i < cdb_xfer_n(); i++) {
                u8 s; u16 of, w;
                cdb_xfer_piece(i, &s, &of, &w);
                if (o < x + 3900) o += sprintf(o, "%u:%d:%d ", slot[s].fad, of, w);
            }
            r = cdb_xfer_end(a[0]);
        }
        else if (IS("del")) r = cdb_del(a[0], a[1], a[2]);
        else if (IS("copy")) r = cdb_copy(a[0], a[1], a[2], a[3], a[4]);
        else if (IS("toc")) {
            static u32 tc[102]; u32 s0 = 0, s1 = 0; char *o = x;
            r = cdb_toc(tc);
            if (!r) for (int i = 0; i < 102; i++) if (tc[i] != 0xFFFFFFFF) o += sprintf(o, "%d=%08x ", i, tc[i]);
            if (!r) { cdb_session(0, &s0); cdb_session(1, &s1); sprintf(o, "%08x %08x", s0, s1); }
        }
        else if (IS("subq")) { u8 b[10]; char *o = x; cdb_subq(b); for (int i = 0; i < 10; i++) o += sprintf(o, "%02x", b[i]); }
        else { printf("unknown %s\n", c); return 1; }
        books(c);
        cdb_report p;
        cdb_get_report(&p);
        printf("%s %ld [%s] h%x s%d %02x %02x %d %d %u free%d cd%d last%d err%d size%u aud%u", c, r, x, cdb_hirq, p.status, p.flgrep,
               p.ctladr, p.tno, p.idx, p.fad, cdb_free(), cdb_get_cd(), cdb_last_buf(), cdb_copy_err(), cdb_get_size(), aud_last);
        for (int i = 0; i < CDB_SEL; i++) {
            u16 k; cdb_count(i, &k);
            if (!k) continue;
            printf(" |%d:", i);
            for (u16 j = 0; j < k; j++) { printf("%u,", slot[e[at(i, j)].slot].fad); }
        }
        printf("\n");
    }
    return 0;
}
