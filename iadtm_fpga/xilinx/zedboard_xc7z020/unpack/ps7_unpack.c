/* Author: Kyle D. Gilsdorf
   Unpacks what ps7_pack.py has packed, in the PS DDR of a Zynq. tcl/ps7_program.tcl writes this program into the OCM and
   the packed data into the DDR, and lets the A9 run it before the PL is loaded. The caches are on meanwhile, and
   ps7_unpack_start.S cleans them and turns them off at the end, since the PL reads the DDR itself.
   On a PC (-DHOST) it is a filter for the test: packed data in, blocks out. */
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
enum { WORKS = 0x57524B53, DONE = 0x444F4E45, BAD_HEAD = 0xBAD00001, BAD_DATA = 0xBAD00002, BAD_BLOCK = 0xBAD00003, FAULT = 0xBAD00004 };
typedef struct { u32 state, block, blocks; } status_t;
#define PACKED          (*(const volatile u32 *)0x2FFF0)     /* Where the data is: from the script, at the end of the OCM */
typedef struct { u32 at, size, begin, packed, crc, zero; } row_t;

static u32 crc_of[256];
static void crc_begin(void) { u32 i, k, c; for (i = 0; i < 256; i++) { for (c = i, k = 0; k < 8; k++) c = c >> 1 ^ (c & 1 ? 0xEDB88320u : 0); crc_of[i] = c; } }
static u32 crc(const u8 *p, u32 n) { u32 c = ~0u; while (n--) c = c >> 8 ^ crc_of[(c ^ *p++) & 255]; return ~c; }

/* ---- LZMA, for lc = lp = pb = 0: its bits come from a range coder, each with its own odds ---- */
typedef struct { const u8 *p, *end; u32 range, code; } coder_t;
typedef struct { u16 choice, choice2, low[8], mid[8], high[256]; } length_t;
static struct { u16 literal[768], match[12], rep[12], rep0[12], rep1[12], rep2[12], rep0_long[12], slot[4][64], special[128], align[16]; length_t len, rep_len; } odds;

#define NORMAL(c)       do { if ((c)->range < 1u << 24) { (c)->range <<= 8; (c)->code = (c)->code << 8 | ((c)->p < (c)->end ? *(c)->p : 0); (c)->p++; } } while (0)
static inline __attribute__((always_inline)) u32 bit(coder_t *c, u16 *odd)
{
    u32 half;
    NORMAL(c); half = (c->range >> 11) * *odd;
    if (c->code < half) { c->range = half; *odd = (u16)(*odd + ((2048 - *odd) >> 5)); return 0; }
    c->range -= half; c->code -= half; *odd = (u16)(*odd - (*odd >> 5)); return 1;
}
static inline u32 tree(coder_t *c, u16 *odd, u32 bits) { u32 m = 1, i; for (i = 0; i < bits; i++) m = m << 1 | bit(c, odd + m); return m - (1u << bits); }
static inline u32 tree_back(coder_t *c, u16 *odd, u32 bits) { u32 m = 1, i, v = 0, b; for (i = 0; i < bits; i++) { b = bit(c, odd + m); m = m << 1 | b; v |= b << i; } return v; }
static u32 length(coder_t *c, length_t *l)
{
    if (!bit(c, &l->choice)) return tree(c, l->low, 3);
    if (!bit(c, &l->choice2)) return 8 + tree(c, l->mid, 3);
    return 16 + tree(c, l->high, 8);
}
static int unpack(u8 *to, u32 size, const u8 *from, u32 packed)
{
    coder_t c = { from + 1, from + packed, ~0u, 0 }; u32 i, at = 0, state = 0, r0 = 0, r1 = 0, r2 = 0, r3 = 0, n, d; u16 *o = (u16 *)&odds;
    for (i = 0; i < sizeof odds / 2; i++) o[i] = 1024;
    if (packed < 5 || from[0]) return 0;
    for (i = 0; i < 4; i++) c.code = c.code << 8 | *c.p++;
    while (at < size) {
        if (c.p > c.end + 4) return 0;              /* Past its end: it is damaged */
        if (!bit(&c, &odds.match[state])) {
            u32 m = 1;
            if (state >= 7) {                       /* After a match: the byte at the last distance helps */
                u32 b = to[at - r0 - 1];
                do { u32 k = b >> 7 & 1, v; b <<= 1; v = bit(&c, &odds.literal[((1 + k) << 8) + m]); m = m << 1 | v; if (k != v) break; } while (m < 256);
            }
            while (m < 256) m = m << 1 | bit(&c, &odds.literal[m]);
            to[at++] = (u8)m; state = state < 4 ? 0 : state < 10 ? state - 3 : state - 6; continue;
        }
        if (bit(&c, &odds.rep[state])) {
            if (!at) return 0;
            if (!bit(&c, &odds.rep0[state])) {
                if (!bit(&c, &odds.rep0_long[state])) { if (r0 >= at) return 0; to[at] = to[at - r0 - 1]; at++; state = state < 7 ? 9 : 11; continue; }
            } else {
                if (!bit(&c, &odds.rep1[state])) d = r1; else { if (!bit(&c, &odds.rep2[state])) d = r2; else { d = r3; r3 = r2; } r2 = r1; }
                r1 = r0; r0 = d;
            }
            n = length(&c, &odds.rep_len) + 2; state = state < 7 ? 8 : 11;
        } else {
            u32 slot;
            r3 = r2; r2 = r1; r1 = r0; n = length(&c, &odds.len) + 2; state = state < 7 ? 7 : 10;
            slot = tree(&c, odds.slot[n - 2 < 4 ? n - 2 : 3], 6); r0 = slot;
            if (slot >= 4) {
                u32 bits = (slot >> 1) - 1; r0 = (2 | (slot & 1)) << bits;
                if (slot < 14) r0 += tree_back(&c, odds.special + r0 - slot, bits);
                else {
                    for (d = 0, i = bits - 4; i; i--) { NORMAL(&c); c.range >>= 1; d <<= 1; if (c.code >= c.range) { c.code -= c.range; d |= 1; } }
                    r0 += d << 4; r0 += tree_back(&c, odds.align, 4);
                }
                if (r0 == ~0u) return 0;            /* An end mark before the end */
            }
        }
        if (r0 >= at || n > size - at) return 0;
        { const u8 *q = to + at - r0 - 1; u8 *t = to + at; at += n; do *t++ = *q++; while (--n); }
    }
    return c.p <= c.end + 4;
}

#ifndef HOST
extern volatile status_t status;
void ps7_unpack(void)
{
    const u32 from = PACKED; const u8 *d = (const u8 *)from; const u32 *head = (const u32 *)d; const row_t *row = (const row_t *)(d + 20); u32 i;
    crc_begin();
    if (head[0] != 0x5A444149 || head[2] != from || head[3] > 0x10000000 || head[1] > 4096) { status.state = BAD_HEAD; return; }
    status.blocks = head[1];
    if (crc(d + 20, head[3] - 20) != head[4]) { status.state = BAD_DATA; return; }      /* The cable */
    for (i = 0; i < head[1]; i++) {
        status.block = i;
        if (!unpack((u8 *)row[i].at, row[i].size, d + row[i].begin, row[i].packed) || crc((const u8 *)row[i].at, row[i].size) != row[i].crc) { status.state = BAD_BLOCK; return; }
    }
    status.block = i; status.state = DONE;
}
#else
#include <stdio.h>
#include <stdlib.h>
int main(int n, char **a)
{
    FILE *f = fopen(a[1], "rb"); u8 *d, *to; long size; const u32 *head; const row_t *row; u32 i; int bad = 0; (void)n;
    fseek(f, 0, SEEK_END); size = ftell(f); rewind(f); d = malloc((size_t)size); if (fread(d, 1, (size_t)size, f) != (size_t)size) return 2;
    head = (const u32 *)d; row = (const row_t *)(d + 20); crc_begin();
    if (head[0] != 0x5A444149 || head[3] != (u32)size) return 3;
    if (n < 3 && crc(d + 20, head[3] - 20) != head[4]) { puts("the data is damaged"); return 4; }     /* A third word: see what the blocks' own checks find */
    for (i = 0; i < head[1]; i++) {
        to = malloc(row[i].size); if (!unpack(to, row[i].size, d + row[i].begin, row[i].packed) || crc(to, row[i].size) != row[i].crc) { printf("block %u is damaged\n", i); bad++; } free(to);
    }
    printf("%u blocks, %d damaged\n", head[1], bad); return bad != 0;
}
#endif
