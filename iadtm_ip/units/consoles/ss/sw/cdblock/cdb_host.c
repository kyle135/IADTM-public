/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * cdb.c for sw/tools/cdb_test.py, commands on stdin and answers on stdout (cdb_cmd.h). The
 * hardware is a list of the sectors asked for; `sector` hands the first over. The disc comes
 * with `disc`, and what is in some of its sectors with `fs FAD OFFSET HEX`. After each command the books are checked: every slot held as often as it is
 * used. `cr A B` is a host's command, CR1-CR2 and CR3-CR4 as two numbers (cdb_cr.h), and gives
 * the response; `own` the words of our own that it gave. The same is compiled for mips32_1 (cdb_bare.h), to run in simulation.
 */
#include "cdb.c"
#include "cdb_cr.h"
#include "cdb_cmd.h"
#ifdef __mips__
#include "cdb_bare.h"
enum { BOOKS = 16 };                            /* They take most of the time there */
#else
enum { BOOKS = 1 };
#endif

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
static struct { u32 fad; u8 b[2048]; } fs[24];  /* User data; other sectors have zeros */
static int fs_n;
void hal_words(u8 s, u16 first, u32 *w, u16 n)
{
    int k = 0, at_ = (first - (slot[s].h[3] == 2 ? 6 : 4)) * 4;
    while (k < fs_n && fs[k].fad != slot[s].fad) k++;
    for (; n--; at_ += 4) {
        const u8 *b = fs[k].b + at_;
        *w++ = k < fs_n && at_ >= 0 && at_ < 2048 ? (u32)b[0] << 24 | b[1] << 16 | b[2] << 8 | b[3] : 0;
    }
}

/* The data port: what runs, and how many words the host will have moved */
static enum { H_NONE, H_GET, H_PUT, H_OWN } hw;
static u32 hw_words, hw_own[762];
static void cr_get(void) { hw = hw ? 9 : H_GET; }
static void cr_put(void) { hw = hw ? 9 : H_PUT; }
static void cr_own(const u32 *w, u16 n) { hw = hw ? 9 : H_OWN; memcpy(hw_own, w, (n + 1) / 2 * 4); }
static u32  cr_stop(void) { hw = H_NONE; return hw_words; }

static u32 t_name(u8 i) { return slot[e[i].slot].fad; }
static u32 t_piece(u8 s, u16 ofs, u16 words) { (void)ofs; (void)words; return slot[s].fad; }
static void t_filled(u32 first)
{
    for (u32 i = 0; i < x_n; i++) {
        u8 *h = slot[x_slot[i]].h;
        slot[x_slot[i]].fad = 1000000 + first + i;
        memset(h, 0, 8);
        if (x_putlen >= 1) make(first + i, h);
        if (x_putlen == 1) memset(h, 0, 4);
        if (x_putlen >= 2) { h[0] = 0x12; h[1] = 0x34; h[2] = (i / 10 % 7) * 16 + i % 10; }
    }
}
static int t_own(const char *c, const long *a, long *r, char *x)
{
    if (IS("power")) { hw = H_NONE; own_n = 0; qn = on = an = 0; aud_last = 0; cdb_power_on(); }
    else if (IS("lid")) cdb_lid(a[0], a[1] ? &dsc : 0);
    else if (IS("sector")) {
        *r = on && qn;
        if (*r) {
            u32 fd = q[0].fad; u8 s = q[0].slot;
            memmove(q, q + 1, --qn * sizeof q[0]);
            slot[s].fad = fd; make(fd, slot[s].h);
            sprintf(x, "%lu@%d", (long)fd, spd);
            cdb_sector(a[0]);
        }
    }
    else if (IS("cr")) {                        /* a[2]: a put's first sector; the words for command 06 */
        u8 b[8], v[8];
        for (int i = 0; i < 4; i++) { b[i] = a[0] >> (24 - 8 * i); b[4 + i] = a[1] >> (24 - 8 * i); }
        hw_words = a[2];
        cr_command(b, v);
        if (hw == H_PUT && b[0] == 0x64 && !(v[0] & 0x80)) t_filled(a[2]);
        for (int i = 0; i < 8; i++) sprintf(x + 2 * i, "%02x", v[i]);
        *r = hw;
    }
    else if (IS("own")) for (int i = 0; i < own_n; i += 2) x += sprintf(x, i + 1 < own_n ? "%08lx" : "%04lx", (long)(i + 1 < own_n ? hw_own[i / 2] : hw_own[i / 2] >> 16));
    else if (IS("audio")) sprintf(x, "%lu", (long)aud_last);
    else if (IS("period")) cdb_period();
    else if (IS("second")) for (long i = 0; i < a[0]; i++) cdb_second();
    else return 0;
    return 1;
}

static int books(void)
{
    static int ref[CDB_SLOTS];
    int n = 0, used = 0;
    memset(ref, 0, sizeof ref);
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
    for (int i = 0; i < CDB_SLOTS; i++) bad |= ref[i] != s_ref[i] || (i > 215 && ref[i]);
    return !bad;
}

int main(void)
{
    static char line[4000];
    unsigned n = 0;
    cdb_power_on();
    while (fgets(line, sizeof line, stdin)) {
        if (!strncmp(line, "disc ", 5)) {       /* first last leadout n_index, tracks, index */
            long v[4];
            strtok(line, " \n");
            for (int i = 0; i < 4; i++) v[i] = atol(strtok(0, " \n"));
            memset(trk, 0, sizeof trk);
            for (int i = v[0]; i <= v[1]; i++) trk[i - 1] = strtoul(strtok(0, " \n"), 0, 10);
            for (int i = 0; i < v[3]; i++) ind[i] = strtoul(strtok(0, " \n"), 0, 10);
            fs_n = 0;
            dsc = (cdb_disc){ v[0], v[1], v[2], trk, ind, v[3] };
            fputs("disc\n", stdout);
            continue;
        }
        if (!strncmp(line, "fs ", 3)) {
            strtok(line, " \n");
            u32 fd = strtoul(strtok(0, " \n"), 0, 10), of = strtoul(strtok(0, " \n"), 0, 10);
            const char *h = strtok(0, " \n");
            int k = 0;
            while (k < fs_n && fs[k].fad != fd) k++;
            if (k == fs_n) { fs_n++; fs[k].fad = fd; memset(fs[k].b, 0, 2048); }
            for (; *h > ' '; h += 2) fs[k].b[of++] = (h[0] % 32 + 9 * (h[0] > '9')) % 16 << 4 | (h[1] % 32 + 9 * (h[1] > '9')) % 16;
            fputs("fs\n", stdout);
            continue;
        }
        fputs(run_line(line), stdout);
        if (++n % BOOKS == 0 && !books()) { fputs("BOOKS\n", stdout); return 1; }
    }
    return 0;
}
