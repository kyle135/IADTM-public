/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * fw.c by hand (sw/tools/cdb_fw_test.py), on the real sector buffer: cdb_cmd.h's commands, and
 *   run N    the firmware goes on for N clocks, and only then takes the next command;
 *            gives the interrupt causes that came meanwhile, and sectors late so far
 *   wait S N until the status is S, N clocks at most (0: it was)
 *   hw       the processor's memory and the flush, straight: 1 a load right behind a store is
 *            wrong, 2 a delivery that waits outlives a flush, 4 the first audio sector does not
 *            wait half a sector
 * A sector is called by its FAD; a transfer's piece is the CRC-32 of its words, read from the slot.
 */
#include "cdb_cmd.h"
#include "cdb_bare.h"

static u32 t_until, t_for = 255;

static u32 t_name(u8 i) { return e[i].fad; }
static void t_filled(u32 first) { (void)first; }
static u32 t_piece(u8 slot, u16 ofs, u16 n)
{
    static u32 tab[256];
    u32 crc = ~0u;
    if (!tab[1]) for (u32 i = 0; i < 256; i++) { u32 c = i; for (int k = 0; k < 8; k++) c = c >> 1 ^ (c & 1 ? 0xEDB88320 : 0); tab[i] = c; }
    for (u32 at_ = ofs / 4, left = (n + 1) / 2, odd = n & 1; left; ) {     /* n: 16-bit words */
        u32 k = left < 64 ? left : 64;
        words(slot, at_, k);
        at_ += k; left -= k;
        while (k--) {
            u32 w = word();
            for (int s = 24; s >= (odd && !left && !k ? 16 : 0); s -= 8) crc = crc >> 8 ^ tab[(crc ^ w >> s) & 255];
        }
    }
    return ~crc;
}
static u16 t_causes;
static int t_hw(void)
{
    static volatile u32 m[4];
    int bad = 0;
    for (u32 i = 1; i < 200; i++) {
        u32 a, b, c;
        m[0] = ~i; m[1] = i * 3; m[2] = 0;
        asm volatile(".set push\n.set noreorder\nsw %3,0(%4)\nlw %0,4(%4)\nsw %0,8(%4)\nlw %1,0(%4)\n"
                     "sb %3,4(%4)\nlw %2,8(%4)\n.set pop" : "=&r"(a), "=&r"(b), "=&r"(c) : "r"(i), "r"(m) : "memory");
        if (a != i * 3 || b != i || c != i * 3 || m[1] != (i * 3 & ~255u) + i) bad |= 1;
    }
    ask(0xC0000000, 0, MY_SLOT);
    while (!(REG(R_ST) & S_DL)) ;
    hal_flush();
    (void)REG(R_CLOCK);
    if (REG(R_ST) & S_DL) bad |= 2;
    u32 from = REG(R_CLOCK), t;
    hal_audio(MY_SLOT);
    while (!(REG(R_AUDIO) & 0x80000000)) ;
    t = (REG(R_CLOCK) - from) / (PERIOD / 588);         /* Samples: 294 + 588 */
    if (t < 878 || t > 886) bad |= 4;
    return bad;
}
static int t_own(const char *c, const long *a, long *r, char *x)
{
    (void)a;
    if (IS("hw")) { *r = t_hw(); return 1; }
    if (IS("run") || IS("wait")) { *r = t_for != 255 && t_for != st; cdb_hirq = t_causes; sprintf(x, "%lu", (long)(REG(R_ST) >> 24)); return 1; }
    return 0;
}
static void test(void)
{
    static char line[200];
    static int waiting;
    if (waiting) {
        if ((int32_t)(REG(R_CLOCK) - t_until) < 0 && t_for != st) return;
        waiting = 0;
        if (cdb_hirq) answer(0, 0);             /* To the host, before run_line clears them */
        t_causes = t_sum;
        t_puts(run_line(line));
        cdb_hirq = 0;                           /* It printed them only */
        t_for = 255;
        return;
    }
    if (!(REG(R_ST) & S_IN) || !fgets(line, sizeof line, stdin)) return;
    if (!strncmp(line, "run ", 4) || !strncmp(line, "wait ", 5)) {
        char *n = strchr(line, ' ');
        if (line[0] == 'w') { t_for = strtoul(n, &n, 10); }
        t_until = REG(R_CLOCK) + strtoul(n, 0, 10);
        if (cdb_hirq) answer(0, 0);
        t_sum = 0; waiting = 1;
        return;
    }
    if (cdb_hirq) answer(0, 0);
    t_puts(run_line(line));
}
