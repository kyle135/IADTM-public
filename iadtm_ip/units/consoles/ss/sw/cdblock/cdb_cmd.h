/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * cdb.c by hand, for the tests: a command a line (a name and decimal numbers), its answer and the
 * whole visible state a line back. In cdb_host.c (on the host, and the same on mips32_1) with
 * hardware made up; in fw.c with CDB_TEST, on the real sector buffer. They give:
 *   t_own    their own commands; 0 if it is none of them
 *   t_name   what a sector in the buffer is called; t_piece the same for a transfer's piece
 *   t_filled a put's sectors have slots now
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef __mips__                                 /* newlib's without floating point */
#define sprintf siprintf
#endif

static int  t_own(const char *c, const long *a, long *r, char *x);
static u32  t_name(u8 i);
static u32  t_piece(u8 slot, u16 ofs, u16 words);
static void t_filled(u32 first);

static char t_out[8000];

static char *put_num(char *o, u32 v)            /* v and a comma; on mips32_1 much faster than sprintf */
{
    char d[10];
    int n = 0;
    do { d[n++] = '0' + v % 10; v /= 10; } while (v);
    while (n) *o++ = d[--n];
    *o++ = ',';
    return o;
}

static const char *run_line(char *line)
{
    char c[32], *t = strtok(line, " \n"), *o = t_out;
    static char x[6200];
    long a[8] = { 0 }, r = 0;
    int n = 0;
    if (!t) return "\n";
    sprintf(c, "%.31s", t);
    while (n < 8 && (t = strtok(0, " \n"))) a[n++] = atol(t);
    x[0] = 0;
    cdb_hirq = 0;
#define IS(s) (!strcmp(c, s))
    if (t_own(c, a, &r, x)) ;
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
        sprintf(x, "%lu %lu %d %d %d %d %d %d %d %d %d", (long)fa, (long)nu, s.fn, s.cn, s.smmsk, s.smval, s.cimsk, s.cival, m, y, no);
    }
    else if (IS("resetsel")) r = cdb_reset_sel(a[0], a[1]);
    else if (IS("calc")) r = cdb_calc_size(a[0], a[1], a[2]);
    else if (IS("info")) { cdb_sct s; r = cdb_info(a[0], a[1], &s); if (!r) sprintf(x, "%lu %d %d %d %d", (long)s.fad, s.fn, s.cn, s.sm, s.ci); }
    else if (IS("search")) { u8 p; u16 q; u32 fd; r = cdb_search(a[0], a[1], a[2]); cdb_get_search(&p, &q, &fd); sprintf(x, "%d %d %lu", p, q, (long)fd); }
    else if (IS("len")) r = cdb_set_len(a[0], a[1]);
    else if (IS("get")) r = cdb_get(a[0], a[1], a[2], a[3]);
    else if (IS("put")) { r = cdb_put(a[0], a[1]); if (!r && x_kind == X_PUT) t_filled(a[2]); }
    else if (IS("end")) {
        char *p = x;
        for (int i = 0; i < cdb_xfer_n(); i++) {
            u8 s; u16 of, w;
            cdb_xfer_piece(i, &s, &of, &w);
            p += sprintf(p, "%lu:%d:%d ", (long)t_piece(s, of, w), of, w);
        }
        r = cdb_xfer_end(a[0]);
    }
    else if (IS("del")) r = cdb_del(a[0], a[1], a[2]);
    else if (IS("copy")) r = cdb_copy(a[0], a[1], a[2], a[3], a[4]);
    else if (IS("toc")) {
        static u32 tc[102]; u32 s0 = 0, s1 = 0; char *p = x;
        r = cdb_toc(tc);
        if (!r) for (int i = 0; i < 102; i++) if (tc[i] != 0xFFFFFFFF) p += sprintf(p, "%d=%08lx ", i, (long)tc[i]);
        if (!r) { cdb_session(0, &s0); cdb_session(1, &s1); sprintf(p, "%08lx %08lx", (long)s0, (long)s1); }
    }
    else if (IS("subq")) { u8 b[10]; char *p = x; cdb_subq(b); for (int i = 0; i < 10; i++) p += sprintf(p, "%02x", b[i]); }
    else if (IS("chdir")) r = cdb_chg_dir(a[0], a[1]);
    else if (IS("rddir")) r = cdb_read_dir(a[0], a[1]);
    else if (IS("rdfile")) r = cdb_read_file(a[0], a[1], a[2]);
    else if (IS("abort")) r = cdb_abort_file();
    else if (IS("check")) r = cdb_check();
    else if (IS("checked")) sprintf(x, "%d", cdb_checked());
    else if (IS("scope")) { u32 s = 0; u16 k = 0; u8 q = 0; r = cdb_file_scope(&s, &k, &q); if (!r) sprintf(x, "%lu %d %d", (long)s, k, q); }
    else if (IS("finfo")) {
        const u32 *w; u16 k; char *p = x;
        r = cdb_file_info(a[0], &w, &k);
        if (!r) for (int i = 0; i < 3 * k; i++) for (int b = 28; b >= 0; b -= 4) *p++ = "0123456789abcdef"[w[i] >> b & 15];
        *p = 0;
    }
    else { sprintf(o, "unknown %s\n", c); return o; }
    cdb_report p;
    cdb_get_report(&p);
    o += sprintf(o, "%s %ld [%s] h%x s%d %02x %02x %d %d %lu free%d cd%d last%d size%lu", c, r, x, cdb_hirq, p.status, p.flgrep,
                 p.ctladr, p.tno, p.idx, (long)p.fad, cdb_free(), cdb_get_cd(), cdb_last_buf(), (long)cdb_get_size());
    for (int i = 0; i < CDB_SEL; i++) {
        u16 k; cdb_count(i, &k);
        if (!k) continue;
        o += sprintf(o, " |%d:", i);
        for (u8 j = part[i].head; k--; j = e[j].next) o = put_num(o, t_name(j));
    }
    sprintf(o, "\n");
    return t_out;
}
