/* Author: Kyle D. Gilsdorf */
/* Plays a scene's sound on a PC: sw/greek_sound.h as the SH-2 runs it, and a model of the sample engine
   that is right to the bit.

     greek_sound_host <scene.bin> wav <file> [<first picture> <pictures>]
     greek_sound_host <scene.bin> writes <file> <first picture> <pictures>    each write as "offset value", for greek_scene_tb */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef unsigned int u32;
typedef int s32;
typedef long long s64;
static u32 *scene, words;
static FILE *out;
static int log_writes;
static void put(u32 offset, u32 value);
static const u32 *at(u32 a) { if (a < 0x04000000u || (a - 0x04000000u) / 4 >= words) { fprintf(stderr, "address %08x\n", a); exit(1); } return scene + (a - 0x04000000u) / 4; }
#define SM_PUT(o, v) put(o, v)
#define AT(a) at(a)
#include "greek_sound.h"

static u32 r[16][5], slide_by, late;
static struct { int on, leaving; s64 pos; u32 l, r; } vo[16];
static void put(u32 o, u32 v)
{
    if (log_writes) fprintf(out, "%03x %08x\n", o, v);
    if (o >= 0x100) r[(o - 0x100) / 32][o % 32 / 4] = v;
    else if (o == SM_SLIDE) slide_by = v;
    else if (o == SM_KEY_ON)  { for (u32 i = 0; i < 16; i++) if (v >> i & 1) { late += vo[i].on && !vo[i].leaving && i > 12; vo[i].on = 1; vo[i].leaving = 0; vo[i].pos = 0; vo[i].l = r[i][2] >> 30 & 1 ? 0 : r[i][4] >> 16; vo[i].r = r[i][2] >> 30 & 1 ? 0 : r[i][4] & 0xFFFF; } }
    else if (o == SM_KEY_OFF) { for (u32 i = 0; i < 16; i++) if (v >> i & 1) vo[i].leaving = 1; }
}
static u32 toward(u32 a, u32 b) { return a < b ? (b - a > slide_by ? a + slide_by : b) : (a - b > slide_by ? a - slide_by : b); }
static int limit(s64 x, u32 *n) { x >>= 15; if (x > 32767) { ++*n; return 32767; } if (x < -32768) { ++*n; return -32768; } return (int)x; }
int main(int c, char **a)
{
    FILE *f; u32 first = 0, many, n, i, limited = 0, pairs = 0; long size; double due = 0, sum = 0; int peak = 0;
    if (c < 4 || !(f = fopen(a[1], "rb"))) return 1;
    fseek(f, 0, SEEK_END); size = ftell(f); rewind(f); scene = malloc((size_t)size + 4); words = (u32)size / 4;
    if (fread(scene, 1, (size_t)size, f) != (size_t)size || scene[0] != 0x47524B33u || !scene[16]) { fprintf(stderr, "no scene with sound\n"); return 1; }
    many = scene[1]; if (c > 5) { first = (u32)atoi(a[4]); many = (u32)atoi(a[5]); }
    log_writes = !strcmp(a[2], "writes"); out = fopen(a[3], "wb");
    if (!log_writes) for (i = 0; i < 11; i++) fwrite((u32[]){0x46464952, 0, 0x45564157, 0x20746D66, 16, 0x20001, 48828, 195312, 0x100004, 0x61746164, 0} + i, 4, 1, out);
    sound_begin(at(scene[16]), first); (void)sound_jump; (void)sound_stop;
    for (n = 0; n < many; n++) {
        sound_picture((first + n) % scene[1]);
        if (log_writes) continue;
        for (due += 820.3125; due >= 1; due--) {
            s64 l = 0, q = 0; short s[2];
            for (i = 0; i < 16; i++) if (vo[i].on) {
                const short *x = (const short *)at(r[i][0] & ~3u); u32 p = (u32)(vo[i].pos >> 16), loop = r[i][2] >> 31, len = r[i][1];
                s64 y0 = x[p], y1 = p + 1 < len ? x[p + 1] : loop ? x[r[i][2] & 0xFFFFFF] : 0, y = y0 + (((y1 - y0) * (vo[i].pos & 0xFFFF)) >> 16);
                l += y * vo[i].l; q += y * vo[i].r;
                vo[i].l = toward(vo[i].l, vo[i].leaving ? 0 : r[i][4] >> 16); vo[i].r = toward(vo[i].r, vo[i].leaving ? 0 : r[i][4] & 0xFFFF);
                vo[i].pos += r[i][3];
                if (vo[i].pos >> 16 >= len) { if (loop) vo[i].pos -= (s64)(len - (r[i][2] & 0xFFFFFF)) << 16; else vo[i].on = 0; }
                if (vo[i].leaving && !vo[i].l && !vo[i].r) vo[i].on = 0;
            }
            s[0] = (short)limit(l, &limited); s[1] = (short)limit(q, &limited); fwrite(s, 2, 2, out); pairs++; sum += (double)s[0] * s[0] + (double)s[1] * s[1];
            if (abs(s[0]) > peak) peak = abs(s[0]);
        }
    }
    if (!log_writes) {
        size = 4L * pairs; fseek(out, 40, SEEK_SET); i = (u32)size; fwrite(&i, 4, 1, out); fseek(out, 4, SEEK_SET); i += 36; fwrite(&i, 4, 1, out);
        printf("%u pictures, %u pairs, mean square %.0f, peak %d, %u limited, %u effects cut short by the next, %u effects in all\n", many, pairs, sum / 2 / pairs, peak, limited, late, snd.many);
    }
    fclose(out); return 0;
}
