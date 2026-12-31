/* Author: Kyle D. Gilsdorf */
/* sw/greek_game.c on a PC, right to the bit as on the SH-2: what it draws, and a long demonstration to see that all goes well.

     greek_game_host <art.bin> list <file> <unseen> <room> <first> <pictures> [<pad> <sound file>]
                                each list as words, 1 word with their number first; and each write to the sample engine
     greek_game_host <art.bin> rules                                              buttons, health, the bill, the end: each tried
     greek_game_host <art.bin> soak <pictures> [<seed of a wild pad>]            what happened, and whether anything was wrong */
#define _DEFAULT_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#define HOST
static unsigned int host_pads, host_option[2], host_sound;
#define IMAGES          ((const u32 *)0x04040000ul)
#define OPTION(n)       host_option[n]
static FILE *host_log;
#define SM_PUT(o, v)    do { host_sound += (o) ^ (v); if (host_log) fprintf(host_log, "%03x %08x\n", (u32)(o), (u32)(v)); } while (0)
#define AT(a)           ((const u32 *)(unsigned long)(a))
typedef unsigned int u32;
#include "greek_game.c"
static void frames(u32 pad, int n) { while (n--) { host_pads = 0x8000 | pad; game_picture(list[0]); game_sound(); } }
static int wrong;
#define T(what, ok) do { int o_ = (ok); wrong += !o_; printf("%s  %s\n", o_ ? "ok  " : "FAIL", what); } while (0)
static int rules(void)                              /* What a person can do, tried */
{
    u32 s, t;
    setup(); sound_begin(SOUND, 0); snd.moods = &mood;
    frames(0, 200); T("the demonstration plays without a button", g.demo);
    frames(PAD_START, 1); frames(0, 2); T("a button starts the game", !g.demo && g.mode == PLAYS && !g.paused && g.score == 0 && g.health == HEALTH);
    s = (u32)g.x; frames(PAD_RIGHT, 20); T("right goes right", g.x > (s32)s + F(20)); frames(PAD_Y, 20); T("Y shoots left", g.aim == 6 && shot[0].vx < 0);
    frames(PAD_START, 1); frames(0, 1); t = g.t; frames(PAD_RIGHT, 30); T("Start holds it", g.paused && g.t == t); frames(PAD_START, 1); frames(0, 5); T("and lets it go on", !g.paused && g.t > t);
    g.score = 7000; g.safe = 0; hurt_him(4); T("a hit takes health", g.health == 8); frames(0, 46); hurt_him(4); frames(0, 46); hurt_him(4); T("the last one ends him", g.mode == FALLS);
    frames(0, 115); T("the bill comes", g.mode == BILL); frames(0, 300); T("and waits for Start", g.mode == BILL); frames(PAD_START, 1); frames(0, 2); T("paid: he lives, 5,000 less, the next costs 10,000", g.mode == PLAYS && g.score == 2000 && g.cost == 10000 && g.health == HEALTH);
    g.safe = 0; hurt_him(12); frames(0, 115); T("no money: declined", g.mode == OVER); frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("Start begins again", g.mode == PLAYS && g.score == 0 && g.cost == 5000 && !g.beaten);
    g.x = F(878); g.y = F(84); g.safe = 1 << 20; frames(PAD_UP, 200); T("the street is shut", g.mode == PLAYS && g.y > F(68)); g.beaten = 3; g.x = F(878); g.y = F(84); frames(PAD_UP, 200); T("both bosses beaten: it opens, and the level is clear", g.mode == CLEAR);
    frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("Start begins again after that", g.mode == PLAYS && g.score == 0);
    frames(0, 1801); T("nobody there for half a minute: the demonstration", g.demo); return wrong;
}
int main(int c, char **a)
{
    FILE *f; long size, i, n; u32 *art;
    if (c < 3 || (c < 4 && strcmp(a[2], "rules")) || !(f = fopen(a[1], "rb"))) return 1;
    fseek(f, 0, SEEK_END); size = ftell(f); rewind(f);
    art = mmap((void *)0x04040000ul, (size_t)size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (art != (void *)0x04040000ul || fread(art, 1, (size_t)size, f) != (size_t)size) { perror("art"); return 1; }
    fclose(f); (void)list;
    (void)sound_jump;
    if (!strcmp(a[2], "rules")) return rules();
    if (!strcmp(a[2], "list")) {
        if (c > 9) { host_pads = (u32)strtoul(a[8], 0, 16); host_log = fopen(a[9], "w"); }
        host_option[0] = (u32)atoi(a[4]); host_option[1] = (u32)atoi(a[5]); setup(); sound_begin(SOUND, 0); snd.moods = &mood; f = fopen(a[3], "wb"); n = atoi(a[6]) + atoi(a[7]);
        for (i = 0; i < n; i++) { u32 k = 0; game_picture(list[0]); game_sound(); if (i < atoi(a[6])) continue; while (list[0][k].ctrl != SPR_END) k++; fwrite(&k, 4, 1, f); fwrite(list[0], 64, k, f); }
        fclose(f); printf("him %d,%d health %d score %u mode %u, %u left out\n", g.x >> 16, g.y >> 16, g.health, g.score, g.mode, g.dropped); return 0;
    }
    {
        u32 wild = c > 4 ? (u32)atoi(a[4]) : 0, most = 0, over = 0, stuck = 0, stay = 0, modes[5] = { 0 }, last = 9, longest = 0, runs = 0; s32 lx = 0, ly = 0, line = 0, late = 0; long line_at = 0;
        setup(); sound_begin(SOUND, 0); snd.moods = &mood; n = atoi(a[3]);
        for (i = 0; i < n; i++) {
            u32 k = 0, d = g.dropped; s32 j;
            if (wild) { if (i % 23 == 0) { wild = wild * 1664525u + 1013904223u; host_pads = 0x8000 | (wild >> 12 & 0xFF) | (wild >> 24 & 63 ? 0 : PAD_START); } }
            game_picture(list[0]); game_sound();
            while (list[0][k].ctrl != SPR_END) k++;
            if (k > most) most = k;
            if (g.dropped >= d + 1000) over++;
            {                                       /* A clock a dot, or the time to read its texels, and 12 a sprite: as greek_scene_image.py */
                static s32 clocks[481]; u32 q; memset(clocks, 0, sizeof clocks);
                for (q = 0; q < k; q++) { s32 w = (s32)(list[0][q].box & 0xFFFF) + 1, y = (s32)(list[0][q].xy >> 16), h = (s32)(list[0][q].box >> 16) + 1; clocks[y] += w + 12; clocks[y + h] -= w + 12; }
                for (j = 1; j < 480; j++) clocks[j] += clocks[j - 1];
                for (j = 0; j < 480; j++) { if (clocks[j] > line) { line = clocks[j]; line_at = i; } late += clocks[j] > 3200; }
            }
            if (g.mode != last) { if (n < 100000 && !wild) printf("%6ld mode %u at %d,%d score %u health %d lit %08x%08x beaten %u\n", i, g.mode, g.x >> 16, g.y >> 16, g.score, g.health, g.lit_rooms[1], g.lit_rooms[0], g.beaten); if (g.mode < 5) modes[g.mode]++; last = g.mode; }
            if (g.mode == PLAYS && wall(SIGHT, g.x, g.y)) { stuck++; if (stuck == 1) printf("in a wall at %d,%d, picture %ld\n", g.x >> 16, g.y >> 16, i); }
            if (far(g.x - lx, g.y - ly) > F(20)) { lx = g.x; ly = g.y; stay = 0; } else if (++stay > longest) { longest = stay; }
            runs += alive() > 0;
        }
        printf("%ld pictures: at most %u sprites, %u pictures with too many, busiest line %d clocks (picture %ld), %d lines over 3200, %u extras left out; in a wall %u times; stood %u pictures at the longest; %u%% of the time with somebody; times it was play %u, fall %u, bill %u, over %u, clear %u; score %u\n", n, most, over, line, line_at, late, g.dropped, stuck, longest, (u32)(100ul * runs / (u32)n), modes[0], modes[1], modes[2], modes[3], modes[4], g.score);
        return stuck || over;
    }
}
