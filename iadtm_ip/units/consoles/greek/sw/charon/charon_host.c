/* Author: Kyle D. Gilsdorf */
/* sw/charon/charon.c on a PC, right to the bit as on the SH-2: what it draws, and a long demonstration to see that all goes well.

     greek_game_host <art.bin> list <file> <unseen> <room> <first> <pictures> [<pad> <sound file>]
                                each list as words, 1 word with their number first; and each write to the sample engine
     greek_game_host <art.bin> rgb <file> <unseen> <room> <pictures> [<pad>]              what the screen shows, drawn by both engines' models: 640 x 480 dots of 3 bytes a picture
     greek_game_host <art.bin> styx <crossings> [asleep]                          each played, by somebody who aims and steers, or not
     greek_game_host <art.bin> rules                                              buttons, health, the bill, the end: each tried
     greek_game_host <art.bin> behind                                             what is behind the road, from wherever the camera gets
     greek_game_host <art.bin> city                                               what is behind the walkway, the same
     greek_game_host <art.bin> dawn                                               what stands in the water on each ride, the same
     greek_game_host <art.bin> soak <pictures> [<seed of a wild pad> [road]]     what happened, and whether anything was wrong */
#define _DEFAULT_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#define HOST
static unsigned int host_sticks = 0x9D630000u /* As in greek_game_tb: up and right */, host_pads, host_option[2], host_sound;
#define IMAGES          ((const u32 *)0x04040000ul)
#define OPTION(n)       host_option[n]
static FILE *host_log;
#define SM_PUT(o, v)    do { host_sound += (o) ^ (v); if (host_log) fprintf(host_log, "%03x %08x\n", (u32)(o), (u32)(v)); } while (0)
#define AT(a)           ((const u32 *)(unsigned long)(a))
typedef unsigned int u32;
/* The models: hvl/c_model/..._dpi.cpp of units/graphics/triangle_engine and sprite_engine */
void triangle_engine_write(u32 adr, u32 data), triangle_engine_frame_go(int ready), triangle_engine_reset(void), triangle_engine_poke(u32 adr, u32 data);
int triangle_engine_on(void), triangle_engine_budget(int y), triangle_engine_expected(int y, int way), triangle_engine_width(void), triangle_engine_line(int y, int limit), triangle_engine_kept(void);
u32 triangle_engine_dot(int x);
void *sprite_engine_new(int max_sprites, int line_sprites, int line_width, int cache_kb, int bg_in);
int sprite_engine_write(void *h, u32 adr, u32 data, u32 strobes);
void sprite_engine_poke(void *h, u32 adr, u32 data), sprite_engine_frame_go(void *h, int descriptors), sprite_engine_line_go(void *h, int line);
void sprite_engine_background_on(void *h, int on), sprite_engine_background(void *h, int x, int y, u32 rgb, int pri);
u32 sprite_engine_shown(void *h, int x);
unsigned triangle_engine_cut(int part); int triangle_engine_lost(void);
static int host_draws, host_handed;                 /* host_handed: triangles that the program has given the engine */
static void *host_sprites;
static int host_line, host_wave[480];               /* The line table, for the rules */
static void host_se(u32 o, u32 v)
{
    if (o == 0x74) host_line = (int)v;
    if (o == 0x78 && host_line < 480) host_wave[host_line++] = (int)v;
    if (host_sprites) sprite_engine_write(host_sprites, o, v, 15);
}
#define SE_PUT(o, v)    host_se(o, v)
#define TE_PUT(o, v)    do { if (host_draws) triangle_engine_write(o, v); if ((o) == 0x34u) host_handed++; } while (0)
static u32 host_get(u32 o)                          /* What the program reads of the triangle engine: it is never busy here, and has the list of what is to be cut */
{
    u32 v;
    if (o == 0x24) return 1;                        /* TE_FREE */
    if (!host_draws) return 0;
    if (o == 0x80) return triangle_engine_cut(0);
    v = triangle_engine_cut(o == 0x84 ? 1 : 2); if (o == 0x88) triangle_engine_cut(3);
    return v;
}
#define TE_GET(o)       host_get(o)
#include "charon.c"
static u32 host_colors[1024]; static void *host_engine;     /* The palette as it is now: the road has its own */
static void colors_to(u32 at, const u32 *from, u32 n)
{
    u32 i; if (host_engine) sprite_engine_write(host_engine, 0x6C, at, 15);
    for (i = 0; i < n; i++) { host_colors[at + i] = from[i]; if (host_engine) sprite_engine_write(host_engine, 0x70, from[i], 15); }
}
static void textures(const u32 *art, const u32 *t, u32 n)      /* Only these: the triangle engine's model has 4 MB, and what lies further on would come to lie over them */
{
    for (; n--; t++) { u32 at = *t & ~63u, i, bytes = 64u << (*t >> 3 & 7) << (*t & 7); for (i = 0; i < bytes; i += 4) triangle_engine_poke(at + i, art[(at - 0x04040000u + i) / 4]); }
}
static int drawn(const u32 *art, long size, const char *name, int n)
{
    static unsigned char dots[480][640][3]; void *m = sprite_engine_new(256, 128, 640, 16, 1); FILE *f = fopen(name, "wb"); long i; int x, y, k, most = 0, line = 0, busy; u32 corners = 0, lost = 0; int wide;
    if (!f) return 1;
    host_sprites = m; triangle_engine_reset(); host_draws = 1; behind.tables = 0;
    for (i = 0; i < size / 4; i++) sprite_engine_poke(m, 0x04040000u + 4 * (u32)i, art[i]);
    textures(art, RIDE_TEXTURE, N(RIDE_TEXTURE)); textures(art, BEHIND_TEXTURE, N(BEHIND_TEXTURE)); textures(art, CITY_TEXTURE, N(CITY_TEXTURE)); for (k = 0; k < (int)N(DAWN); k++) textures(art, DAWN[k].texture, DAWN[k].textures);
    sprite_engine_write(m, 0x6C, 0, 15); for (i = 0; i < COLORS; i++) sprite_engine_write(m, 0x70, (ON_ROAD && i >= 16 * DYE_ROAD && i < 16 * DYE_ROAD + 256) || (ON_WORKS && i >= 16 * DYE_WORKS && i < 16 * DYE_WORKS + 256) || ((g.mode == SPANS || g.mode == ROWS) && i >= 16 * DYE_WALKWAY && i < 16 * DYE_WALKWAY + 256) ? host_colors[i] : PALETTE[i], 15);
    host_engine = m;
    sprite_engine_write(m, 0x20, SE_CTRL_ON, 15); sprite_engine_write(m, 0x24, 0x03000000, 15); sprite_engine_write(m, 0x28, SIZE(640, 480), 15); sprite_engine_write(m, 0x2C, 0x06060A, 15);
    while (n--) {
        game_picture(list[0]); game_sound(); TE_PUT(TE_CTRL, THREE_HOW); wide = three() > 1;
        if (THREE) { k = triangle_engine_kept(); if (k > most) most = k; if (eye.corner > corners) corners = eye.corner; lost += eye.lost + (u32)triangle_engine_lost(); }
        triangle_engine_frame_go(THREE);
        for (i = 0; i < (long)(sizeof list[0] / 4); i++) sprite_engine_poke(m, 0x03000000 + 4 * (u32)i, ((const u32 *)list[0])[i]);
        behind_colors(); dawn_sky(); waves(); sprite_engine_background_on(m, triangle_engine_on()); sprite_engine_frame_go(m, -1);
        for (y = -2; y < 480; y++) {
            if (y >= 0 && triangle_engine_on()) { if (wide || y % 2 == 0) { triangle_engine_line(wide ? y : y / 2, -1); busy = triangle_engine_expected(wide ? y : y / 2, -1) * (wide ? 2 : 1); if (busy > line) line = busy; } for (x = 0; x < 640; x++) { u32 d = triangle_engine_dot(wide ? x : x / 2); sprite_engine_background(m, x, y, d & 0xFFFFFF, (int)(d >> 24)); } }
            sprite_engine_line_go(m, y);
            if (y >= 0) for (x = 0; x < 640; x++) for (k = 0; k < 3; k++) dots[y][x][k] = (unsigned char)(sprite_engine_shown(m, x) >> (16 - 8 * k));
        }
        fwrite(dots, 1, sizeof dots, f);
    }
    printf("ride picture %d, at most %d triangles kept, %u corners, %u shapes had no room, %u had to be cut behind the road; a line takes %d of 6400\n", g.ride, most, corners, lost, behind.wrong, line); if (lost || behind.wrong) return 1; return fclose(f) != 0;
}
/* What is behind the road from wherever the camera gets: nothing has to be cut, nothing is lost, and a line has time for it */
static int seen_from_everywhere(const u32 *art)
{
    int k, y, busy, line = 0, most = 0, n = 0, missing = 0, handed = 0; long i; s32 cx, cy, z, t, at[4] = { 0, 0, 0, 0 };
    triangle_engine_reset(); host_draws = 1; behind_begin();
    for (k = 0; k < (int)N(BEHIND_TEXTURE); k++) { u32 a = BEHIND_TEXTURE[k] & ~63u, bytes = 64u << (BEHIND_TEXTURE[k] >> 3 & 7) << (BEHIND_TEXTURE[k] & 7); for (i = 0; i < (long)bytes; i += 4) triangle_engine_poke(a + (u32)i, art[(a - 0x04040000u + (u32)i) / 4]); }
    for (z = F(1); z <= F(1.5); z += F(.125)) for (cx = 0; cx <= 1040; cx += 52) for (cy = 0; cy <= ROAD_HIGH; cy += 25) {
        g.z = z; g.y = U(ROAD_Y + 200); g.cx = U(cx); g.cy = U(ROAD_Y + cy); g.shake = 0; view(); if (cx % 104) g.shake = F(4);
        for (t = 0; t < 2; t++) {
            now_ = (u32)(cx * 7 + cy * 3 + t * 460) % 920; g.t = now_; behind_all = 1; behind_triangles(0x808080); k = triangle_engine_kept(); triangle_engine_frame_go(1);          /* All of it, and then only what the table says: as many have to be seen */
            host_handed = 0; behind_all = 0; behind_triangles(0x808080); if (triangle_engine_kept() != k) missing++; if (host_handed > handed) handed = host_handed; if (k > most) most = k; triangle_engine_frame_go(1); n++;
            for (y = 0; y < 480; y += 3) if ((busy = triangle_engine_budget(y)) > line) { line = busy; at[0] = cx; at[1] = cy; at[2] = z; at[3] = y; }
        }
    }
    printf("behind the road, %d pictures: %u had to be cut, at most %d of %d triangles handed over and %d kept, %d pictures in which one is missing, a line takes %d of 3200: line %d at %d, %d, %.3f times\n", n, behind.wrong, handed, BEHIND_TRIANGLES, most, missing, line, at[3], at[0], at[1], at[2] / 65536.);
    return behind.wrong || missing || triangle_engine_lost() || line > 2550;        /* The engine itself takes up to 430 more: it wipes a line first, 640 clocks, and waits for texels (measured in its RTL, where a read takes 30) */
}
/* The city behind the walkway, from everywhere on it, and on both crossings, with the plane and the clock tower at each place of their fall: the same dots as if all were handed over */
static int city_from_everywhere(const u32 *art)
{
    static u32 dots[480][640]; int k, x, y, n = 0, busy, line = 0, most = 0, handed = 0, missing = 0, wrong = 0; long i; u32 t, back, at[4] = { 0, 0, 0, 0 };
    triangle_engine_reset(); host_draws = 1; city_begin(); triangle_engine_write(TE_CTRL, TE_CTRL_ON);
    for (k = 0; k < (int)N(CITY_TEXTURE); k++) { u32 a = CITY_TEXTURE[k] & ~63u, bytes = 64u << (CITY_TEXTURE[k] >> 3 & 7) << (CITY_TEXTURE[k] & 7); for (i = 0; i < (long)bytes; i += 4) triangle_engine_poke(a + (u32)i, art[(a - 0x04040000u + (u32)i) / 4]); }
    for (back = 0; back < 2; back++) for (x = 0; x <= CITY_DOTS; x += 24) for (t = (u32)(x * 7 % 60); t < CITY_LEAVES + CITY_FLIGHT; t += 60) {
        city_all = 1; city_triangles(x * 256, t, back); triangle_engine_frame_go(1); for (y = 0; y < 480; y += 3) { triangle_engine_line(y, -1); for (k = 0; k < 640; k++) dots[y][k] = triangle_engine_dot(k); }
        host_handed = 0; city_all = 0; city_triangles(x * 256, t, back); wrong += (int)triangle_engine_cut(0); k = triangle_engine_kept(); if (k > most) most = k; if (host_handed > handed) handed = host_handed; triangle_engine_frame_go(1); n++;
        for (y = 0; y < 480; y += 3) { triangle_engine_line(y, -1); for (k = 0; k < 640; k++) missing += (y < 338 || y >= 388) && dots[y][k] != triangle_engine_dot(k); if ((busy = triangle_engine_expected(y, -1)) > line) { line = busy; at[0] = (u32)x; at[1] = t; at[2] = (u32)y; at[3] = back; } }
    }
    printf("behind the walkway, %d pictures: %d had to be cut, at most %d of %d triangles handed over and %d kept, %d dots missing, a line takes %d of 3200: line %u at %u, picture %u, crossing %u\n", n, wrong, handed, CITY_TRIANGLES, most, missing, line, at[2], at[0], at[1], at[3] + 1);
    return wrong || missing > 9 * n || triangle_engine_lost() || line > 2900;
}
/* What stands in the water on a ride, 0 or 1, all the way over: the same dots as if all were handed over, but for a few at an edge */
static int dawn_from_everywhere(const u32 *art, int ride)
{
    static u32 dots[480][640]; int k, x, y, n = 0, busy, line = 0, most = 0, handed = 0, missing = 0, worst = 0, wrong = 0, bad; long i; u32 t, at[3] = { 0, 0, 0 };
    triangle_engine_reset(); host_draws = 1; g.way = ride; dawn_begin(); g.mode = ROWS; behind.tables = 4 + (u32)ride; dawn.want = 128; dawn.is = 0; dawn.flow = dawn.flows = 0; dawn_sky(); triangle_engine_write(TE_CTRL, TE_CTRL_ON);
    textures(art, RIDE->texture, RIDE->textures);
    for (x = 0; x <= DAWN_WAY * 512; x += 64) {
        t = (u32)(x / 64 * 37 % 128); dawn_all = 1; dawn_triangles(x, t); triangle_engine_frame_go(1); for (y = 0; y < 480; y += 2) { triangle_engine_line(y, -1); for (k = 0; k < 640; k++) dots[y][k] = triangle_engine_dot(k); }
        host_handed = 0; dawn_all = 0; dawn_triangles(x, t); wrong += (int)triangle_engine_cut(0); k = triangle_engine_kept(); if (k > most) most = k; if (host_handed > handed) handed = host_handed; triangle_engine_frame_go(1); n++; bad = 0;
        for (y = 0; y < 480; y += 2) { triangle_engine_line(y, -1); for (k = 0; k < 640; k++) bad += dots[y][k] != triangle_engine_dot(k); if ((busy = triangle_engine_expected(y, -1)) > line) { line = busy; at[0] = (u32)x; at[1] = t; at[2] = (u32)y; } }
        missing += bad; if (bad > worst) worst = bad;
    }
    printf("ride %d, %d pictures: %d had to be cut, at most %d of %d triangles handed over and %d kept, %d dots differ, at most %d in one, a line takes %d of 3200: line %u at %u, picture %u\n", ride + 1, n, wrong, handed, RIDE->triangles, most, missing, worst, line, at[2], at[0], at[1]);
    return wrong || worst > 12 || triangle_engine_lost() || line > 2900 || handed > 1024;
}
static void frames(u32 pad, int n) { while (n--) { host_pads = 0x8000 | pad; game_picture(list[0]); game_sound(); } }
static int wrong;
#define T(what, ok) do { int o_ = (ok); wrong += !o_; printf("%s  %s\n", o_ ? "ok  " : "FAIL", what); } while (0)
static void works_rules(void);
static void calm_river(void) { s32 i; for (i = 0; i < AFLOATS; i++) afloat[i].on = 0; for (i = 0; i < DARTS; i++) dart[i].on = 0; river.next = 9999; }
static void busiest(s32 *most, s32 *line, s32 *row) /* The clocks of the picture's lines, as in soak */
{
    static s32 cl[481]; s32 k = 0, j; memset(cl, 0, sizeof cl);
    for (; list[0][k].ctrl != SPR_END; k++) { s32 w = ((s32)(list[0][k].box & 0xFFFF) + 1) * (list[0][k].ctrl & SPR_BLOCK ? 11 : 8) / 8 + 12, y = (s32)(list[0][k].xy >> 16); cl[y] += w; cl[y + (s32)(list[0][k].box >> 16 & 1023) + 1] -= w; }
    if (k > *most) *most = k;
    for (j = 0; j < 480; j++) { if (j) cl[j] += cl[j - 1]; if (cl[j] > *line) { *line = cl[j]; *row = j; } }
}
static void ferry_rules(s32 way)                    /* A ride, the first one or the one after the road: he rows it himself */
{
    s32 x, h = g.health, most = 0, line = 0, row = 0, even = 0; u32 s = g.score, t, left = g.dropped;
    const u32 own = host_colors[16 * DYE_ROAD + 1]; T(way ? "after the road it is the same river" : "the first crossing is the river in the morning", g.mode == ROWS && ferry.x == 0 && g.way == (u32)way); T("and what stands in it is that ride's", behind.tables == 4 + (u32)way); for (t = 0; t < 120; t++) { u32 k = 0; frames(0, 1); if (ferry_light() < 128) for (; list[0][k].ctrl != SPR_END; k++) even += way ? (list[0][k].color & 0xFF) > (u32)ferry_light() || (list[0][k].color >> 8 & 0xFF) > (u32)ferry_light() || (list[0][k].color >> 16 & 0xFF) > (u32)ferry_light() : (list[0][k].color & 0xFFFFFF) != 0x010101 * (u32)ferry_light(); busiest(&most, &line, &row); } printf("      while it gets light, the busiest line %d clocks, row %d\n", line, row); T("it gets light, all of it alike", !even && ferry_light() == 128); T("nobody rows: the boat lies still", ferry.x == 0 && ferry.v == 0);
    frames(PAD_LEFT, 60); T("nor does it go back", ferry.x == 0); frames(PAD_RIGHT, 400); T("right, held: he rows", ferry.v > 1000 && ferry.x > 512 * 256);
    x = ferry.x; frames(0, 72); T("let go, the boat glides on", ferry.x > x + 256 * 256); frames(0, 1500); x = ferry.x; frames(0, 30); T("until it lies still, the oar out of the water", ferry.x == x && ferry.v == 0 && ferry.row == 3 * FERRY_RESTS);
    frames(PAD_RIGHT, 60); frames(PAD_START, 1); frames(0, 1); x = ferry.x; frames(PAD_RIGHT, 60); T("Start holds it", ferry.x == x && g.paused); frames(PAD_START, 1); frames(0, 9); T("and lets it go", ferry.x > x && !g.paused);
    { s32 on = 0, off = 0, j; u32 k; for (j = 0; j < 160; j++) { s32 is = 0, lamp = 0; frames(0, 1); for (k = 0; list[0][k].ctrl != SPR_END; k++) { is += list[0][k].tex_adr == IMAGES[4 * (E_DAWN_SIGN + 1)]; lamp += list[0][k].tex_adr == IMAGES[4 * E_DAWN_LAMP]; } on += is && lamp; off += !is && !lamp; } T("its sign blinks, and lights up what is near it", on > 60 && off > 60 && on + off == 160); }
    for (t = 0; t < 6000 && g.mode == ROWS; t++) { frames(PAD_RIGHT, 1); if (g.mode == ROWS) busiest(&most, &line, &row); }
    printf("      %u pictures from there to the far bank; at most %d sprites, the busiest line %d clocks, row %d\n", t, most, line, row); T("a line has the time for it", line < 3000 && most < MOST && g.dropped == left);
    T("the far bank: the fare, and nothing has happened to him", g.mode == FARE && g.total == (way ? 4000 : 2000) && g.health == h && g.score == s && t > 900 && t < 2700); T("Ara's people have their colours again", host_colors[16 * DYE_DAWN + 1] == PALETTE[16 * DYE_DAWN + 1]); T("and nobody else's have changed", host_colors[16 * DYE_ROAD + 1] == own);
}
static void styx_rules(void)
{
    s32 z, x, h = g.health; u32 s; afloat_t *a;
    ferry_rules(0); g.score = g.shown = 0; to_tunnel(); frames(0, 2);
    calm_river(); s = g.score; frames(0, 60); T("the ferry goes by itself, straight on", styx.z > 40 * STYX_SPEED && styx.x == 0 && g.health == h && g.score == s);
    frames(PAD_LEFT, 40); T("left steers it left", styx.x < -100 * 256); frames(PAD_LEFT, 400); T("as far as the left bank", styx.x >= -STYX_BANK * 256 && styx.x < -STYX_BANK * 200);
    frames(PAD_RIGHT, 500); T("and to the right one", styx.x <= STYX_BANK * 256 && styx.x > STYX_BANK * 200);
    frames(0, 200); x = styx.v; T("let go, it lies still again", abs_(x) < 256 && abs_(styx.lean) < 8);
    frames(PAD_START, 1); frames(0, 1); z = styx.z; frames(PAD_LEFT, 60); T("Start holds it", styx.z == z && g.paused); frames(PAD_START, 1); frames(0, 9); T("and lets it go", styx.z > z && !g.paused);
    g.arm = RIFLE; g.ammo = 0; x = styx.x >> 8; g.health = HEALTH; a = put_in(WADES, NURSE, L_NURSE, x, styx.z + 7000); s = g.score;
    for (z = 0; z < 90 && a->does == WADES; z++) frames(PAD_X, 1);
    T("up shoots ahead: a nurse sinks, and counts", a->does == SINKS && g.score > s && g.health == HEALTH);
    calm_river(); a = put_in(WADES, NURSE, L_NURSE, x + 500, styx.z + BOW - 200); frames(0, 60); T("who gets to the boat strikes once", a->does == HOLDS && g.health == HEALTH - 2); frames(0, 120); T("and goes under", !a->on && g.health == HEALTH - 2);
    for (h = -1; h < 2; h += 2) { calm_river(); g.safe = 0; a = put_in(WADES, INMATE, L_INMATE, x + 500 * h, styx.z + BOW - 200); for (z = 0; z < 60 && a->does != SINKS; z++) frames(h > 0 ? PAD_A : PAD_Y, 1); T(h > 0 ? "A shoots to the right: he is gone before he strikes" : "and Y to the left", a->does == SINKS && g.health == HEALTH - 2); }
    calm_river(); g.safe = 0; a = put_in(DRIFTS, 0, 0, x, styx.z + BOW + 1200); frames(0, 60); T("a crate that he runs into hurts", g.health == HEALTH - 3 && !a->on); frames(0, 60);
    calm_river(); g.safe = 0; x = styx.x >> 8; a = put_in(WADES, DOCTOR, L_DOCTOR, x > 0 ? x - 1500 : x + 1500, styx.z + 9000); a->t = 96; g.hits[1] = 0; frames(0, 100); T("a doctor's needle hits who stays where he is", g.hits[1] == 1 && g.health == HEALTH - 4);
    calm_river(); g.safe = 0; x = styx.x >> 8; a = put_in(FLOATS, LETHE, 0, x, styx.z + BOW + 1500); frames(0, 60); T("Lethe afloat gives health", !a->on && g.health == HEALTH && g.lethe > 0); g.lethe = 0;
    calm_river(); g.arm = PUMP; g.ammo = 9; x = styx.x >> 8; a = put_in(WADES, NURSE, L_NURSE, x, styx.z + 6500); h = (s32)g.heads; for (z = 0; z < 90 && !a->pop; z++) frames(PAD_X, 1);
    put_in(WADES, DOCTOR, L_DOCTOR, x + 700, a->z + 3500); frames(0, 2 * SWELLS + 30); T("the Second Opinion works on the water too, on both", (s32)g.heads == h + 2);
    calm_river(); g.safe = 0; g.health = 1; g.score = 9000; g.cost = 5000; g.lethes = g.effects = 0; z = (s32)(g.t - g.since); hurt_afloat(1, 2); frames(0, 3); T("the last one ends him", river.sinks && g.health == 0); for (x = 0; x < 200 && g.mode == CROSSES; x++) frames(0, 1); T("the bill comes on the river too", g.mode == BILL);
    frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2); T("paid: he is in the boat again, where he was", g.mode == CROSSES && g.health == HEALTH && !river.sinks && g.score < 4000 && fits_in((s32)(g.t - g.since), z, 9));
    g.score = g.shown = 2500; g.since = g.t - STYX_LASTS + 90; for (x = 0; x < 200 && g.mode == CROSSES; x++) { calm_river(); frames(0, 1); }
    T("the far bank: the fare", g.mode == FARE && g.total == 2000); frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2); T("it comes from the score, and the level is clear", g.mode == CLEAR && g.score == 500 && !g.debt);
    frames(0, 70); frames(PAD_START, 1); frames(0, 1); T("Start: the road, with what he has left", g.mode == PLAYS && ON_ROAD && g.score == 500 && host_colors[16 * DYE_ROAD + 1] == ROAD_PALETTE[1]);
    begin(); wake(F(140), F(130)); T("back in the hospital, Ate's people have their colours again", !ON_ROAD && host_colors[16 * DYE_ROAD + 1] == PALETTE[16 * DYE_ROAD + 1]); to_tunnel(); g.since = g.t - STYX_LASTS + 90; for (x = 0; x < 200 && g.mode == CROSSES; x++) { calm_river(); frames(0, 1); } frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2);
    T("no money: he crosses, and it is on the next bill", g.mode == CLEAR && g.score == 0 && g.debt == 2000); s = g.debt; charge(); T("there it is", g.total == g.cost + 1500 + s);
    to_title(); frames(0, 9); frames(PAD_SELECT, 1); frames(0, 2); T("Select on the title: the Styx", g.mode == ROWS && !g.demo); begin(); wake(F(140), F(130)); title(0); frames(0, 2);
}
static foe_t *stands(s32 who, s32 x, s32 y) { s32 i; for (i = 0; i < FOES; i++) foe[i].on = 0; come(who, x, y); foe[0].rest = 999; return &foe[0]; }
static void lab_rules(void)                          /* The boss, from where it drives in */
{
    s32 i, k, n, hp; foe_t *a;
    g.safe = 1 << 20; g.demo = 0; g.x = F(780); g.y = U(ROAD_Y + 210); for (i = 0; i < 400 && lab.state != LAB_STANDS; i++) frames(0, 1); T("it drives in and stands", lab.state == LAB_STANDS && abs_(lab.x - LAB_HOME) < F(70));
    for (i = 0, n = 0; i < 90; i++) { frames(0, 1); for (k = 0; k < (s32)N(shot); k++) n |= shot[k].on && shot[k].side == 2; } T("and shoots needles", n);
    g.x = F(800); g.y = lab.y - F(12); g.aim = 2; g.gun = 0; hp = lab.hp; for (i = 0; i < 40; i++) { g.y = lab.y - F(12); frames(PAD_A, 1); } T("his bullets count", lab.hp < hp);
    g.y = lab.y - F(12); g.x = lab.x; frames(0, 1); T("nobody stands in it", !lab_in(g.x, g.y, F(4)));
    for (i = 0; i < 600 && lab.state != LAB_HORN; i++) { g.x = F(760); g.y = U(ROAD_Y + 270); frames(0, 1); } T("it reverses, and sounds its horn", lab.state == LAB_HORN);
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    come('s', F(700), lab.y - F(10)); a = &foe[0]; g.x = F(740); g.y = lab.y - F(10); g.safe = 0; g.health = HEALTH; g.armour = 0; for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
    for (i = 0; i < 300 && lab.state != LAB_STOPS; i++) { if (a->act != DIE) { a->x = F(700); a->y = lab.y - F(10); } frames(0, 1); } T("it runs him over, for 5", g.health == HEALTH - 5); T("and whoever else is in the way", a->act == DIE);
    g.safe = 1 << 20; for (i = 0; i < 900 && lab.state != LAB_STANDS; i++) { g.x = F(780); g.y = U(ROAD_Y + 210); frames(0, 1); }
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    lab.hp = LAB_DONE + 1; lab_takes(1, lab.x, lab.y); for (i = 0; i < 110; i++) { g.x = F(600); frames(0, 1); } for (i = 0, n = 0; i < FOES; i++) n += foe[i].on && foe[i].kind == HAZMAT; T("nearly done: four come out of its back door", n == 4);
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    n = (s32)g.score; lab_takes(99, lab.x, lab.y); frames(0, 103); T("it blows up, for 5,000 at least", lab.state == LAB_WRECK && g.score >= (u32)n + 5000); frames(0, 420); T("and leaves its plan", lab.plan == 3);
}
static void river2_rules(void)                       /* The second crossing, from its first picture */
{
    s32 i, k, x, z, h; afloat_t *a; u32 s;
    T("the road's people have their colours there", host_colors[16 * DYE_ROAD + 1] == ROAD_PALETTE[1]);
    calm_river(); g.safe = 0; g.health = HEALTH; g.arm = RIFLE; g.ammo = 0; g.lethe = 0; x = styx.x >> 8; set_fire(x, styx.z + BOW + 1500, 9999); frames(0, 90); T("water that burns costs 1, once", g.health == HEALTH - 1);
    calm_river(); g.safe = 0; set_fire(x + 1400, styx.z + BOW + 1500, 9999); frames(0, 90); T("and nothing if he steers round it", g.health == HEALTH - 1); k = 0;
    calm_river(); set_fire(x, styx.z + 7000, 9999); for (i = 0; i < 32; i++) { frames(PAD_X, 1); for (h = 0; h < DARTS; h++) k |= dart[h].on && before(dart[h].z) > 8600; } T("bullets fly through it", k);
    calm_river(); a = put_in(DRIFTS, BARREL, 0, x, styx.z + 9000); a->hp = 2; put_in(WADES, SCRAPPER, L_SCRAPPER, x + 900, a->z); s = g.score; for (i = 0; i < 60 && a->does == DRIFTS && a->on; i++) frames(PAD_X, 1); frames(0, 2);
    for (i = 0, k = h = 0; i < AFLOATS; i++) if (afloat[i].on) { k += afloat[i].does == BURNS; h += afloat[i].does == SINKS; } T("a barrel explodes, takes who is near with it, and the water burns", k == 1 && h == 1 && g.score >= s + 100 + KIND[SCRAPPER].points);
    calm_river(); frames(0, 2); g.safe = 0; h = g.health; x = styx.x >> 8; a = put_in(DRIFTS, BARREL, 0, x, styx.z + BOW + 900); a->hp = 2; for (i = 0; i < 40; i++) frames(0, 1); T("who runs into one pays 1 and no more at once", g.health == h - 1);
    calm_river(); g.safe = 0; a = put_in(WAITS, GHOUL, L_GHOUL, x, styx.z + 7600); a->hp = 3; for (i = 0; i < 30; i++) { frames(PAD_X, 1); } T("nothing hits the tainted under the water", a->on && a->hp == 3); for (i = 0; i < 90 && a->does != WADES; i++) frames(0, 1); T("then it comes up, before he is there", a->does == WADES && before(a->z) > BOW + 400);
    calm_river(); g.safe = 0; g.hits[0] = 0; h = g.health = HEALTH; x = styx.x >> 8; a = put_in(WADES, SOLDIER, L_SOLDIER, x > 0 ? x - 1500 : x + 1500, styx.z + 9000); a->hp = 4; a->t = 79; frames(0, 100); T("a soldier's bullets hit who stays where he is", g.hits[0] >= 1 && g.health < HEALTH);
    calm_river(); a = put_in(WADES, BURNER, L_BURNER, x, styx.z + 7000); a->hp = 1; frames(PAD_X, 30); for (i = 0, k = 0; i < AFLOATS; i++) k += afloat[i].on && afloat[i].does == BURNS; T("where a burner goes under it burns", k == 1);
    calm_river(); frames(0, 2); g.arm = PUMP; g.ammo = 9; x = styx.x >> 8; a = put_in(WADES, SCRAPPER, L_SCRAPPER, x, styx.z + 6000); a->hp = 4; for (i = 0; i < 90 && a->hp == 4; i++) frames(PAD_X, 1); T("the Second Opinion only hurts them", !a->pop && a->hp < 4); g.arm = RIFLE; g.ammo = 0;
    calm_river(); g.safe = 1 << 20; g.since = g.t - OUT_FROM + 2; frames(0, 120); T("the lantern goes out", styx.lamp < 80); calm_river(); g.since = g.t - OUT_TO; frames(0, 60); T("and comes back", styx.lamp == 256);
    g.safe = 0; g.score = 20000; g.cost = 5000; g.health = 1; z = (s32)(g.t - g.since); hurt_afloat(1, 2); for (i = 0; i < 200 && g.mode == CROSSES; i++) frames(0, 1); frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2);
    T("dead and paid: on the same river again, where he was", g.mode == CROSSES && g.way == 1 && styx.way == 1 && fits_in((s32)(g.t - g.since), z, 9));
    g.score = g.shown = 4500; g.since = g.t - styx_lasts() + 90; for (i = 0; i < 200 && g.mode == CROSSES; i++) { calm_river(); frames(0, 1); } T("the far bank: twice the fare", g.mode == FARE && g.total == 4000);
    frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2); T("paid: level 2 is clear", g.mode == CLEAR && g.way == 1 && g.score == 500); frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("Start: the makers' building", g.mode == PLAYS && ON_WORKS && g.score == 500);
    to_title(); frames(0, 9); frames(PAD_L, 1); frames(0, 2); T("L on the title: the second ride", g.mode == ROWS && g.way == 1 && g.health == HEALTH && !g.demo);
}
static void road_rules(void)
{
    s32 i, k, n, x, y; u32 s; foe_t *a;
    to_title(); frames(0, 9); frames(PAD_R, 1); frames(0, 2); T("R on the title: the road", ON_ROAD && g.mode == PLAYS && !g.demo && g.health == HEALTH);
    for (i = 0, n = 0; i < 900; i++) { g.safe = 9; frames(PAD_UP, 1); n |= wall(SIGHT, g.x, g.y); } T("he can't go into the houses", !n && g.y > U(ROAD_Y + 160));
    for (i = 0; i < 300; i++) { g.safe = 9; frames(PAD_DOWN, 1); n |= wall(SIGHT, g.x, g.y); } T("nor off the road", !n && g.y < U(ROAD_Y + ROAD_HIGH)); T("and nobody loses sight of him", mul(g.y - view_y, g.z) < F(122));
    road_begin(); g.demo = 0; road.walker = road.wait = 1 << 20; road.wave = 99; road.who = ""; y = g.y; x = F(300); g.x = F(150); g.safe = 1 << 20;
    a = stands('p', g.x + F(40), y); a->act = ATTACK; g.aim = 2; g.gun = 0; s = g.score; for (i = 0; i < 60 && a->act != DIE; i++) { a->act = a->act == DIE ? DIE : ATTACK; a->rest = 99; frames(PAD_A, 1); }
    T("he shoots a bystander: nothing for it, and it's noted", a->act == DIE && g.score == s && g.witness == 1); g.health = 5; charge(); for (i = 0, k = 0; i < bills; i++) k |= bill[i].image == B_WITNESS && bill[i].cost == 500; T("it is on the bill", k);
    road_begin(); road.walker = road.wait = 1 << 20; road.wave = 99; a = stands('w', x, y); for (i = 0; i < 400 && a->act != DIE; i++) { g.safe = 9; frames(0, 1); a->x = max_(F(200), min_(F(330), a->x)); } T("whoever burns runs for some seconds, and it isn't his doing", a->act == DIE && i > 150 && i < 260 && !g.witness);
    a = stands('m', x, y); a->rest = 0; come('p', x + F(70), y + F(10)); for (i = 0, k = 0; i < 900 && !k; i++) { g.safe = 9; g.x = F(60); if (foe[1].act != DIE) { foe[1].act = ATTACK; foe[1].rest = 99; } frames(0, 1); k = foe[1].act == DIE; } T("the army shoots bystanders", k && !g.witness);
    a = stands('f', x, y); a->rest = 0; come('p', x + F(50), y); for (i = 0; i < 900 && !foe[1].fire; i++) { g.safe = 9; g.x = F(60); foe[1].act = ATTACK; foe[1].rest = 99; frames(0, 1); } T("a burner sets one on fire", foe[1].fire);
    g.x = F(200); g.y = y; a = stands('f', g.x + F(60), y); g.health = HEALTH; for (i = 0; i < 500 && g.health == HEALTH; i++) { a->rest = 0; g.safe = 0; frames(0, 1); } T("and him", g.health == HEALTH - 2);
    a = stands('f', x, y); g.x = F(60); come('s', x + F(20), y); g.busy_by = 0; hurt(a, 99, x - F(9), y); for (i = 0; i < 80; i++) { g.safe = 9; frames(0, 1); } T("shot, he explodes, and takes who is near with him", foe[1].act == DIE);
    s = g.score; a = stands('g', x, y); hurt(a, 99, x - F(9), y); T("one of the tainted is worth 100", g.score >= s + 100 && !BLEEDS(GHOUL));
    road_begin(); g.x = F(1015); road.wave = N(WAVE); road.who = ""; for (i = 0; i < FOES; i++) foe[i].on = 0; road.walker = 999; frames(0, 3); T("all of them gone: the laboratory comes, and the level isn't over", g.mode == PLAYS && lab.state == LAB_COMES); lab_rules(); g.mode = PLAYS; g.x = F(1015); g.y = U(ROAD_Y + 200); for (i = 0; i < FOES; i++) foe[i].on = 0; lab.state = LAB_WRECK; g.safe = 1 << 20; g.x = F(800); frames(0, 40); T("it is gone too: a Ker lies at the end of the road", g.ker_there && g.mode == PLAYS && !g.ker);
    for (k = 0; k < 24; k++) {                      /* Wherever the wreck lies, there is a way to it */
        lab.x = F(1030) - F(36) * (k / 2); lab.y = k & 1 ? LAB_LOW : LAB_UP; g.x = lab.x - F(130); g.y = U(ROAD_Y + 262); g.demo = 1; g.goal_t = g.lost = 0; g.t = 1; g.since = g.idle = 0;
        for (i = 0; i < 1800 && !g.ker; i++) { road.walker = 999; frames(0, 1); g.demo = 1; } n = !g.ker; g.ker = 0; g.demo = 0; g.ker_there = 0; if (n) break; g.idle = 0; frames(0, 40);
    } T("past the wreck, wherever it lies, there is a way to it", k == 24);
    g.score = 9000; g.arm = SCATTER; g.ammo = 7; g.health = 7; g.x = KER2_X; g.y = KER2_Y; frames(0, 3); T("he takes it", g.ker > 0); frames(0, KER_TAKES + 2); T("and is on the river again, as he was, for 5,000", g.mode == ROWS && g.way == 1 && g.score == 14000 && g.arm == SCATTER && g.ammo == 7 && g.health == 7);
    ferry_rules(1); frames(0, 4); frames(PAD_START, 1); frames(0, 30); frames(PAD_START, 1); frames(0, 2); T("paid, twice what it was: level 2 is clear", g.mode == CLEAR && g.way == 1 && g.score == 10000); frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("and from there to the makers' building", g.mode == PLAYS && ON_WORKS);
    road_begin(); g.demo = 0; g.health = HEALTH; to_tunnel(); frames(0, 2); river2_rules(); works_rules();
    for (i = 0, k = 0; i < (s32)N(WAVE); i++) { const char *w; for (w = WAVE[i].who; *w; w++) { stands(*w, x, y); k += foe[0].kind >= SOLDIER || (foe[0].kind == HAZMAT && foe[0].look != L_ATE); } k -= (s32)strlen(WAVE[i].who); } T("everybody in the waves belongs on the road", !k);
    begin(); wake(F(140), F(130)); frames(0, 2);
}
/* The boss, played by the demonstration, as it is for somebody who comes with so much health: for each of n seeds */
static int fights(int n)
{
    int i, won = 0; long all = 0;
    setup(); sound_begin(SOUND, 0); snd.moods = &mood;
    for (i = 1; i <= n; i++) {
        s32 t, hp, least = HEALTH; u32 hits[3]; road_begin(); g.demo = 1; seed = (u32)(i * 7919); g.x = g.cx = F(800); g.y = U(ROAD_Y + 200 + 12 * (i % 8)); road.wave = N(WAVE); road.who = ""; view(); lab_comes();
        for (t = 0; t < 6000 && lab.state != LAB_WRECK && g.mode == PLAYS; t++) { frames(0, 1); g.demo = 1; least = min_(least, g.health); }
        hp = lab.hp; for (int k = 0; k < 3; k++) hits[k] = (u32)g.hits[k]; won += lab.state == LAB_WRECK; all += t;
        printf("%d: %s after %d pictures; he has %d, it has %d; bullets %u, needles %u, all else %u\n", i, lab.state == LAB_WRECK ? "won" : g.mode == PLAYS ? "no end" : "lost", t, g.health, hp, hits[0], hits[1], hits[2]); (void)least;
    }
    printf("fights: %d of %d won, %ld pictures each\n", won, n, all / n); return !won;
}
static void nobody(void) { s32 i; for (i = 0; i < FOES; i++) foe[i].on = 0; for (i = 0; i < (s32)N(shot); i++) if (shot[i].side) shot[i].on = 0; }
static void works_rules(void)                       /* The makers' building */
{
    s32 i, k, n, was; foe_t *a;
#define QUIET() do { nobody(); works.who = ""; works.wave = N(SHIFT); works.next = 9999; works.quiet = 0; g.safe = 99; g.idle = 0; } while (0)
    begin(); g.demo = 0; g.score = 777; g.arm = SCATTER; g.ammo = 9; works_begin(); frames(0, 2);
    T("level 3: he comes with what he has", ON_WORKS && g.mode == PLAYS && g.score == 777 && g.arm == SCATTER && g.ammo == 9); T("the building has its colours", host_colors[16 * DYE_WORKS + 1] == WORKS_PALETTE[1]);
    T("all five run", works.left == 5); frames(0, 200); T("and somebody is there", alive() > 0); QUIET(); g.arm = RIFLE; g.ammo = 0;
    g.x = F(400); g.y = U(WORKS_Y + 184); was = g.x; frames(0, 40); T("the upper belt takes him to the right", g.x > was + F(20) && g.x < was + F(30)); g.y = U(WORKS_Y + 232); was = g.x; frames(0, 40); T("beside it he stands still", g.x == was);
    g.x = F(700); g.y = U(WORKS_Y + 290); was = g.x; for (i = WORKS_GOODS; i < GOODS_N; i++) crate[i].hp = 0; frames(0, 40); T("the lower one to the left", g.x < was - F(20)); QUIET(); g.x = was = F(600); g.y = U(WORKS_Y + 184); frames(PAD_LEFT, 40); T("he can walk against it", g.x < was - F(20));
    g.y = U(WORKS_Y + 232); QUIET(); come('a', F(500), U(WORKS_Y + 290)); a = &foe[0]; a->act = DIE; a->c = F(13); a->down = 1; was = a->x; frames(0, 30); T("the dead are carried too", a->x < was - F(15));
    for (i = 0, n = 0; i < 2200; i++) { QUIET(); frames(0, 1); for (k = WORKS_GOODS; k < GOODS_N; k++) n |= crate[k].x < LOWER_X + 10 || crate[k].x > LOWER_X + BELT_LONG - 9; } for (i = WORKS_GOODS, k = 0; i < GOODS_N; i++) k += crate[i].hp > 0; T("deliveries stay on the belt, and what was shot comes again", !n && k == GOODS_N - WORKS_GOODS);
    for (i = 0; i < MACHINES; i++) {
        QUIET(); g.x = U(MACHINE_MID(i)); g.y = U(WORKS_Y + 214); g.aim = 0; for (n = 0; n < 900 && works.hp[i]; n++) { QUIET(); frames(PAD_X, 1); }
        T("shot at from below, it stops", !works.hp[i] && works.left == MACHINES - 1 - i && n > 100 && n < 400); for (k = 0, n = 0; k < FOES; k++) n += foe[k].on && foe[k].kind == INMATE; T("somebody was in the first and the fourth", n == (i == 0 || i == 3)); if (i < 4) { works.next = 1; frames(0, 2); }
    }
    T("that is all", works.left == 0 && g.title == B_HALTED); nobody(); works.who = ""; for (i = 0; i < 120; i++) { nobody(); works.who = ""; frames(0, 1); } T("the belts stand still", works.run == 0 && !mul(BELT_V, works.run << 8)); T("the lift is there", works.open == 256);
    nobody(); g.x = U((DOORS_X0 + DOORS_X1) / 2); g.y = U(WORKS_Y + 190); frames(PAD_UP, 30); frames(0, LIFT_WAITS + 4); T("in the lift: the end of it, for now", g.mode == CLEAR && g.way == 2); frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("Start: the hospital again, from its basement on", g.mode == PLAYS && IN_THE_DARK && host_colors[16 * DYE_WORKS + 1] == PALETTE[16 * DYE_WORKS + 1]);
    works_begin(); QUIET(); g.x = U((DOORS_X0 + DOORS_X1) / 2); g.y = U(WORKS_Y + 190); works.quiet = 0; frames(PAD_UP, 60); T("before that it is shut", g.mode == PLAYS && !works.open);
    QUIET(); g.score = 50000; g.safe = 0; g.health = 1; hurt_him(1, 2); frames(0, 120); T("dead: the bill", g.mode == BILL); for (i = 0; i < 1500 && g.mode == BILL; i++) frames(i & 1 ? PAD_START : 0, 1); T("paid: he is here again", g.mode == PLAYS && ON_WORKS && g.health == HEALTH);
    begin(); g.way = 1; g.mode = CLEAR; g.since = g.t; g.score = 4321; frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("after the second river: this level", ON_WORKS && g.score == 4321); begin(); wake(F(140), F(130)); title(0); frames(0, 2);
#undef QUIET
}
/* The building, played by the demonstration, n times: how far it gets on one life, and how long it takes */
static int shifts(int n)
{
    int i, t, won = 0; long all = 0;
    for (i = 0; i < n; i++) {
        s32 left = 0, drugs = 0; host_option[1] = 1 << 18; setup(); works_begin(); g.demo = 1; seed = (u32)(i * 7919 + 3);
        for (t = 0; t < 18000 && g.mode == PLAYS; t++) { frames(0, 1); g.demo = 1; left = works.left; drugs = (s32)(g.lethes + g.effects); }
        won += g.mode == CLEAR; all += t; printf("seed %d: %s after %d pictures, %d of 5 run, health %d, score %u, drugs %d; bullets %u, needles %u, all else %u\n", i, g.mode == CLEAR ? "up in the lift" : g.mode == PLAYS ? "no end" : "dead", t, left, g.health, g.score, drugs, g.hits[0], g.hits[1], g.hits[2]);
    }
    printf("%d of %d got to the lift on one life, %ld pictures each\n", won, n, all / n); return !won;
}
/* A crossing, played by somebody who sees what comes near: how it goes, for each of n seeds */
static int crossings(int n, int asleep, int way)
{
    int i, k, bad = 0, most = 0;
    setup(); sound_begin(SOUND, 0); snd.moods = &mood;
    for (i = 1; i <= n; i++) {
        s32 lost = 0, died = 0, when = 0, shown = 0, by[3] = { 0, 0, 0 }; begin(); wake(F(140), F(130)); g.demo = 0; g.score = 20000; seed = (u32)(i * 7919); g.dropped = 0; if (way) { road_begin(); g.demo = 0; g.score = 20000; seed = (u32)(i * 7919); } to_tunnel();
        while (g.mode == CROSSES || g.mode == BILL || g.mode == OVER) {
            u32 pad = 0; s32 x = styx.x >> 8, best = 99999, h = g.health, j, dodge = 0, was[3] = { (s32)g.hits[0], (s32)g.hits[1], (s32)g.hits[2] };
            if (g.mode != CROSSES) { frames(g.t & 1 ? PAD_START : 0, 1); if (g.mode == OVER) break; continue; }
            if (!asleep) {
                for (j = 0; j < AFLOATS; j++) if (afloat[j].on && afloat[j].does != SINKS && afloat[j].does != WAITS && !afloat[j].pop) {
                    s32 dx = afloat[j].x - x, dz = before(afloat[j].z) - HE_STANDS;
                    if (afloat[j].does == FLOATS) { if (dz < 5000 && !dodge) dodge = dx > 100 ? 1 : dx < -100 ? -1 : 0; continue; }
                    if (afloat[j].does == BURNS) { if (dz < 5200 && dz > -900 && abs_(dx) < 750) dodge = abs_(x) > 1000 ? x > 0 ? -1 : 1 : dx > 0 ? -1 : 1; continue; }
                    if (afloat[j].does == DRIFTS && dz < 3500 && abs_(dx) < 600) dodge = dx > 0 ? -1 : 1;
                    if (dz + abs_(dx) < best) { best = dz + abs_(dx); pad = dz < 900 ? dx > 0 ? PAD_A : PAD_Y : dx * 256 / (dz + 1) > 52 ? PAD_X | PAD_A : dx * 256 / (dz + 1) < -52 ? PAD_X | PAD_Y : PAD_X; }
                }
                for (j = 0; j < DARTS; j++) if (dart[j].on && dart[j].side && before(dart[j].z) < 5200 && abs_(dart[j].x - x) < 500) dodge = dart[j].x > x ? -1 : 1;
                if (g.t % 60 > 44) pad = 0;             /* Nobody is that quick */
                pad |= dodge > 0 ? PAD_RIGHT : dodge < 0 ? PAD_LEFT : 0;
            }
            frames(pad, 1); if (g.health < h) { lost += h - g.health; for (k = 0; k < 3; k++) by[k] += (s32)g.hits[k] - was[k]; } if (river.sinks == 1) died++;
            for (j = 0, k = 0; k < (int)N(cmd) && k < cmds; k++) j += box[k].w != 0; if (j > shown) { shown = j; when = (s32)(g.t - g.since); }
            for (j = 0; j < BANDS; j++) if (band[j] > most) most = band[j];
        }
        bad += g.mode != FARE || g.dropped > 999; printf("seed %d: lost %d of %d health, fell %d times (bullets %d, needles %d, all else %d), score %u, at most %d sprites (picture %d), %u left out, ends in %s\n", i, lost, HEALTH, died, by[0], by[1], by[2], g.score - 20000, shown, when, g.dropped, g.mode == FARE ? "the fare" : "a declined bill");
    }
    printf("busiest line %d clocks of %d\n", most, LINE_MOST); return bad;
}
static int watched(u32 n)                           /* To watch: does it get from the basement to the end by itself, and how long does it take */
{
    u32 i, last = 99, floor_ = 99, still = 0, longest = 0, steps = 0; static const char *const mode[] = { "plays", "falls", "bill", "over", "clear", "title", "crosses", "fare", "walkway", "rows" };
    setup(); sound_begin(SOUND, 0); snd.moods = &mood; seed = n * 7919; frames(0, 3 + (int)n); pick = PICK_WATCH; frames(PAD_START, 3); seed = n * 7919;
    for (i = 0; i < 90000 && watch; i++) {
        u32 f = g.y / U(FLOOR), now = g.lit_rooms[0] * 31 + g.lit_rooms[1] + g.mode * 7 + f * 1000 + g.beaten * 77777; static u32 was;
        frames(0, 1); if (now != was) { was = now; still = 0; } else if (++still > longest) longest = still;
        if (g.mode != last || (g.mode == PLAYS && f != floor_)) { printf("%3u:%02u  %-8s floor %u, %d rooms, beaten %u\n", i / 3571, i % 3571 / 60, mode[g.mode], f, __builtin_popcount(g.lit_rooms[0]) + __builtin_popcount(g.lit_rooms[1]), g.beaten); last = g.mode; floor_ = f; steps++; }
    }
    printf("%s after %u pictures; %u at the longest with nothing new\n", watch ? "NOT at its end" : "at its end", i, longest); return watch || steps < 12;
}
static int rules(void)                              /* What a person can do, tried */
{
    u32 s, t;
    setup(); sound_begin(SOUND, 0); snd.moods = &mood;
    frames(0, 200); T("first the title, with its own music", g.mode == TITLE && !g.demo && metal); frames(0, 750); T("then the demonstration, with the hospital's", g.demo && g.mode == PLAYS && !metal && snd.at); frames(0, 6000); T("and the two take turns", g.demo || g.mode == TITLE);
    for (t = 0; t < 9000 && g.demo; t++) frames(0, 1);       /* What was going on ends first */
    for (s = 0; s < 2 * TURNS; s++) {
        static const u8 in[] = { PLAYS, PLAYS, SPANS, ROWS, PLAYS, ROWS, PLAYS }; u32 k = turn_; int ok;
        for (t = 0; t < 1200 && !g.demo; t++) frames(0, 1);
        ok = g.demo && g.mode == in[k] && turn_ == (k + 1) % TURNS && (ON_ROAD ? 1u : 0u) == (k == TURN_ROAD || k == TURN_RIVER2 ? 1u : 0u) && (ON_WORKS ? 1u : 0u) == (k == TURN_WORKS ? 1u : 0u) && (k != TURN_BASEMENT || IN_THE_DARK);
        for (t = 0; t < 9000 && g.demo; t++) frames(0, 1);
        printf("      turn %u: %u pictures\n", k, t); T("the demonstration begins elsewhere each time, and ends at the title", ok && g.mode == TITLE && t > 300 && t < 9000);
    }
    for (t = 0; t < 1200 && !g.demo; t++) frames(0, 1);
    frames(PAD_A, 1); frames(0, 2); T("a button in the demonstration: the title", !g.demo && g.mode == TITLE);
    frames(PAD_RIGHT, 30); T("held, right goes one on", pick == 1 && g.mode == TITLE); frames(0, 1); frames(PAD_DOWN, 1); frames(0, 1); T("down: the other row", pick == 4); frames(PAD_RIGHT, 1); frames(0, 1); frames(PAD_RIGHT, 1); frames(0, 1); T("and round", pick == 0); frames(PAD_LEFT, 1); frames(0, 1); T("left goes back", pick == PICK_N - 1); frames(PAD_LEFT, 1); frames(0, 1);
    frames(0, 600); frames(PAD_UP, 1); frames(0, 600); T("who chooses has time", g.mode == TITLE && pick == 1); frames(0, 320); T("nobody does: the demonstration", g.demo && pick == 0);
    for (s = 0; s < PICK_WATCH; s++) {
        to_title(); frames(0, 2); while (pick != s) { frames(PAD_RIGHT, 2); frames(0, 2); } frames(PAD_START, 20); frames(0, 2);
        T("Start, held for a while: what was chosen, and not on hold", !g.demo && !g.paused && g.mode == (s == 1 || s == 3 ? ROWS : PLAYS) && (ON_ROAD ? 1u : 0u) == (s == 2 || s == 3 ? 1u : 0u) && (ON_WORKS ? 1u : 0u) == (s == 4 ? 1u : 0u) && g.way == (s == 3 ? 1u : 0u) && g.health == HEALTH);
    }
    to_title(); frames(0, 2); pick = PICK_WATCH; frames(PAD_START, 20); frames(0, 2); T("to watch: it plays itself, from the basement on", g.demo && watch && g.mode == PLAYS && IN_THE_DARK);
    g.safe = 0; hurt_him(99, 2); T("and he can't die", g.mode == PLAYS && g.health == 1); frames(0, 400); T("he gets better", g.health > 8 && g.mode == PLAYS); frames(PAD_B, 1); frames(0, 2); T("a button: the title", g.mode == TITLE && !watch && !g.demo);
    to_title(); frames(0, 2); pick = PICK_WATCH; frames(PAD_START, 20); frames(0, 2); span_begin(0); frames(0, 5); s = host_colors[16 * DYE_ARA + 1] == WALKWAY_PALETTE[1]; frames(PAD_B, 1); frames(0, 2); T("a button on the walkway: the title, and Ara's people have their colours again", s && g.mode == TITLE && !memcmp(host_colors + 16 * DYE_ARA, PALETTE + 16 * DYE_ARA, 1024));
    to_title(); frames(0, 2); pick = PICK_WATCH; frames(PAD_START, 20); frames(0, 2); ferry_begin(); frames(0, 5); s = host_colors[16 * DYE_ARA + 1] == DAWN_PALETTE[1]; frames(PAD_B, 1); frames(0, 2); T("a button on the river: the title, and Ara's people have their colours again", s && g.mode == TITLE && !memcmp(host_colors + 16 * DYE_ARA, PALETTE + 16 * DYE_ARA, 1024));
    pick = 0; setup(); frames(0, 60);
    frames(PAD_START, 1); frames(0, 2); T("a button starts the game", !g.demo && g.mode == PLAYS && !g.paused && g.score == 0 && g.health == HEALTH);
    s = (u32)g.x; frames(PAD_RIGHT, 20); T("right goes right", g.x > (s32)s + F(20)); frames(PAD_Y, 20); T("Y shoots left", g.aim == 6 && shot[0].vx < 0);
    frames(PAD_START, 1); frames(0, 1); t = g.t; frames(PAD_RIGHT, 30); T("Start holds it", g.paused && g.t == t); frames(PAD_START, 1); frames(0, 5); T("and lets it go on", !g.paused && g.t > t);
    {
        static sprite_t smooth[MOST + 1], hard[MOST + 1]; u32 k, same = 1, some = 0, s0, s1, s2;
        frames(PAD_SELECT, 1); frames(0, 1); T("Z does nothing to the picture while he plays", !sharp);
        frames(PAD_START, 1); frames(0, 2); memcpy(smooth, list[0], sizeof smooth); t = g.t; s0 = sharp; frames(PAD_SELECT, 9); s1 = sharp; frames(0, 1); memcpy(hard, list[0], sizeof hard);
        for (k = 0; smooth[k].ctrl != SPR_END; k++) { some += (smooth[k].ctrl & SPR_LOOK(3)) != 0; smooth[k].ctrl &= ~SPR_LOOK(3); same &= !memcmp(&smooth[k], &hard[k], sizeof hard[k]); }
        T("Z while it is held: the same picture, sharp", !s0 && s1 && some > 20 && same && hard[k].ctrl == SPR_END && g.t == t && g.paused);
        frames(PAD_START, 1); frames(0, 5); T("and it stays sharp", sharp && !g.paused); frames(PAD_START, 1); frames(0, 1); frames(PAD_SELECT, 1); frames(0, 1); s2 = sharp; frames(PAD_START, 1); frames(0, 1); T("Z again: smooth", !s2 && !g.paused);
    }
    begin(); wake(F(140), F(130)); frames(0, 2);
    { s32 i, k;
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    frames(PAD_LEFT, 1); frames(0, ASKS_AFTER - 9); T("he stands", g.asks > 0 && g.asks < ASKS_AFTER); frames(0, 40); T("left standing: finger guns", g.asks > ASKS_AFTER && g.mode == PLAYS); frames(PAD_LEFT, 1); T("until he walks", g.asks == 0);
    frames(0, ASKS_AFTER + 40); T("and again", g.asks > ASKS_AFTER); frames(PAD_Y, 1); T("until he shoots", g.asks == 0);
    foe[0] = (foe_t){ .on = 1, .kind = NURSE, .act = RUN, .hp = 9, .x = g.x + F(150), .y = g.y }; k = 0; for (i = 0; i < 9; i++) { ask(1); k |= g.asks; } T("not with somebody near", !k); foe[0].on = 0; g.recoil = 99; }
    g.score = 7000; g.safe = 0; hurt_him(4, 2); T("a hit takes health", g.health == 8); frames(0, 46); hurt_him(4, 2); frames(0, 46); hurt_him(4, 2); T("the last one ends him", g.mode == FALLS);
    frames(0, 115); T("the bill comes", g.mode == BILL); T("for three wounds, and what everybody pays", g.total == 5000 + 3 * 150 + 450 + 750 + 300 && bills == 8);
    frames(0, 900); T("it is typed out, and waits for Start", g.mode == BILL && g.typed > g.done); frames(PAD_START, 1); frames(0, 2);
    T("paid: he lives, 6,950 less, the next costs 10,000", g.mode == PLAYS && g.score == 50 && g.cost == 10000 && g.health == HEALTH); T("beside a bed", (g.x >> 16) == BED[0].x || (g.x >> 16) == BED[1].x || (g.x >> 16) == BED[2].x);
    g.safe = 0; hurt_him(12, 0); frames(0, 115); T("the next bill has only what is new", g.total == 10000 + 200 + 450 + 750 + 300); frames(PAD_START, 1); T("Start types all of it", g.typed == g.done); T("no money: declined", g.mode == OVER);
    frames(0, 70); frames(PAD_START, 1); frames(0, 2); T("Start begins again", g.mode == PLAYS && g.score == 0 && g.cost == 5000 && !g.beaten && !g.deaths);
    {                                               /* A boss outlives it: without him the street never opens */
        s32 i, n = 0; begin(); wake(F(140), F(130)); g.score = 90000; come('S', g.x + F(40), g.y); come('n', g.x - F(40), g.y); g.safe = 0; hurt_him(12, 2); g.mode = BILL; charge(); frames(PAD_START, 1); frames(0, 1); frames(PAD_START, 1);
        for (i = 0; i < FOES; i++) n += foe[i].on && foe[i].kind == BRUTE;
        T("a boss is still there after the bill", g.mode == PLAYS && n == 1); begin(); wake(F(140), F(130));
    }
    g.x = F(878); g.y = F(84); g.safe = 1 << 20; frames(PAD_UP, 200); T("the street is shut", g.mode == PLAYS && g.y > F(68)); g.beaten = 3; g.x = F(878); g.y = F(110); frames(0, 40); T("both bosses beaten: the Ker lies in the doorway", g.ker_there && !g.ker && g.mode == PLAYS); frames(PAD_UP, 60); T("he takes it", g.ker > 0); frames(0, KER_TAKES); T("and it gets dark, and he is on the Styx", g.mode == ROWS && g.health > 0);
    styx_rules(); road_rules();
    {                                               /* The Second Opinion, on a row of three and a hound, in the ward */
        s32 i, y = F(130), k = 0, x = F(150); foe_t *a = foe;
        begin(); wake(F(110), y); frames(0, 90); for (i = 0; i < FOES; i++) foe[i].on = 0;
        g.safe = 1 << 20; g.arm = PUMP; g.ammo = 24; g.aim = 2; come('n', x, y); come('d', x + F(30), y); come('l', x + F(60), y); come('h', x + F(75), y); for (i = 0; i < 4; i++) a[i].rest = 999;
        for (i = 0; i < 60 && !a[0].pop; i++) frames(PAD_A, 1);
        T("the Second Opinion: a head swells", a[0].pop && a[0].act == DIE); T("and nobody else's yet", !a[1].pop && !a[2].pop); s = g.ammo; T("it takes shots", s < 24);
        frames(0, SWELLS + 1); T("it bursts, and the one beside swells", a[0].headless && !a[0].pop && a[1].pop); frames(0, SWELLS); k = a[2].pop || a[2].headless; T("and the next", k); frames(0, SWELLS + 170);
        T("all three lie there; a hound's head doesn't swell", a[0].down && a[1].down && a[2].down && a[2].headless && !a[3].headless && !a[3].pop);
        for (i = 0; i < (s32)N(drop); i++) drop[i].on = 0;
        light(R_PHARMACY); frames(0, 1000); for (i = 0, k = 0; i < (s32)N(drop); i++) k += drop[i].on && drop[i].what == PUMP && drop[i].stays; T("one lies in the pharmacy, for as long as it takes", k == 1);
    }
    {                                               /* Up the stairs with a crowd behind him, then down the room and along the corridor */
        s32 i, off = 0;
        begin(); wake(F(272), U(210)); frames(PAD_UP, 1); for (i = 0; i < 6; i++) come('n', g.x + (i - 3) * F(9), g.y + F(40));
        for (i = 0; i < 40; i++) { g.safe = 9; frames(0, 1); } for (i = 0; i < 480 && g.y < U(2 * FLOOR); i++) { g.safe = 9; frames(PAD_UP, 1); } T("the lift goes up to floor two", g.y >= U(2 * FLOOR));
        for (i = 0; i < 400; i++) { s32 y = mul(g.y - view_y, g.z), x = mul(g.x - view_x, g.z); g.safe = 9; frames(i < 200 ? PAD_DOWN : i < 300 ? PAD_RIGHT : PAD_LEFT, 1); off += abs_(x) > F(158) || y > F(118) || y < F(-100); }
        T("and he stays on the screen there", !off);
        for (i = 0; i < 4; i++) {                   /* Every lift and all stairs, from outside, with the button held: one floor, and no further */
            static const signed char up[4] = { 2, 0, 2, 3 }, down[4] = { 1, 1, 0, 3 }; s32 k;
            begin(); wake(F(272), U(i * FLOOR + 215)); for (k = 0; k < 900; k++) { g.safe = 9; frames(PAD_UP, 1); } T(i >= 2 ? "the lifts on floors two and three are out of order" : "a lift goes one floor up", (g.y >> 16) / FLOOR == up[i]);
            if (i < 2) { for (k = 0; k < 90; k++) { g.safe = 9; frames(PAD_DOWN, 1); } T("and he gets out of it there", (g.y >> 16) / FLOOR == up[i] && (g.y >> 16) % FLOOR > 205 && !g.came); }
            begin(); wake(F(486), U(i * FLOOR + 215)); for (k = 0; k < 400; k++) { g.safe = 9; frames(PAD_UP, 1); } T(i == 3 ? "the stairs to the reception want a signature" : i == 1 ? "the stairs in the basement are out of order" : "stairs go one floor down", (g.y >> 16) / FLOOR == down[i]);
        }
        {                                           /* Into the lift at the top from below, out, and it's shut for good */
            begin(); wake(F(272), U(215)); for (i = 0; i < 700 && g.y < U(2 * FLOOR); i++) { g.safe = 9; frames(PAD_UP, 1); } for (i = 0; i < 90; i++) { g.safe = 9; frames(PAD_DOWN, 1); }
            for (i = 0; i < 200; i++) { g.safe = 9; frames(PAD_UP, 1); } T("the lift at the top breaks once he is out of it", (g.y >> 16) / FLOOR == 2 && !door[LIFT_DOOR[2]] && (g.y >> 16) % FLOOR > 190);
        }
        for (i = 0; i < 2; i++) {                   /* A ride: nothing else happens meanwhile, a button makes it faster, and he walks out by himself */
            s32 k, x, h, d; static foe_t before[FOES];
            begin(); wake(F(272), U(215)); g.arm = PUMP; g.ammo = 7; for (k = 0; k < 400 && !g.ride; k++) { g.safe = 9; frames(PAD_UP, 1); }
            come('n', g.x + F(5), g.y + F(9)); x = g.x; h = g.health; memcpy(before, foe, sizeof foe); T("the ride begins with its doors shut", g.ride == 1 && g.lids == 256);
            for (k = 0; k < 500 && g.ride && g.ride < RIDE_LASTS - 1; k++) { d = g.ride; frames(i ? PAD_A : 0, 1); if (g.ride == d) break; } T(i ? "with a button it takes less than two seconds" : "it takes five", i ? k < 120 : k > 280);
            T("nobody has moved, and he is as he was", g.x == x && g.health == h && !memcmp(before, foe, sizeof foe) && g.ammo == 7);
            for (k = 0; k < 90; k++) { g.safe = 9; frames(0, 1); } T("and he is out on the next floor without a button", (g.y >> 16) / FLOOR == 2 && (g.y >> 16) % FLOOR > 194 && !g.ride && !g.lids && !g.out);
        }
        begin(); wake(F(140), F(130)); g.health = 5; g.lethe = 0; leave(LETHE, g.x, g.y); for (i = 0; i < (s32)N(drop); i++) if (drop[i].on) { drop[i].x1 = g.x; drop[i].y1 = g.y; } frames(0, 40); T("Lethe gives 4 of health", g.health == 9 && g.lethe > 0);
        i = g.x; frames(PAD_RIGHT, 20); i = g.x - i; g.lethe = 0; s = (u32)g.x; frames(PAD_LEFT, 20); T("and makes him slow while it lasts", i > F(12) && i < (s32)(s - (u32)g.x) * 4 / 5);
        for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
        g.arm = RIFLE; g.lyssa = 400; g.aim = 2; g.gun = 0; frames(PAD_A, 1); T("on Lyssa a shot counts twice", shot[0].on && shot[0].harm == 2);
    }
    {                                               /* He himself: he turns without a jump, and each picture is one of his own */
        s32 i, k, lost = 0, jump = 0, f, was; u32 a, b;
        begin(); wake(F(110), F(130)); nobody(); was = g.face;
        for (i = 0; i < 2400; i++) {
            static const u32 pad[] = { PAD_UP, PAD_RIGHT | PAD_Y, PAD_DOWN, PAD_LEFT | PAD_A, 0, PAD_X, PAD_B | PAD_DOWN, 0 };
            nobody(); g.safe = 9; g.dressed = 1; g.arm = i / 480; g.ammo = g.arm ? 9 : 0; g.health = HEALTH - 4 * (i / 160 % 3); frames(pad[i / 20 % 8], 1); a = his_legs(); b = his_top(); f = HIS_COAT; k = abs_((signed char)(g.face - was)); jump = max_(jump, k); was = g.face;
            lost += a < HERO_LEGS[f][0] || a >= (u32)HERO_LEGS[f][1] + HIS_WAYS * HIS_RUN || b < HERO_TOP[f][g.arm][0] || b >= (u32)HERO_TOP[f][g.arm][2] + HIS_WAYS * HIS_FIRE;
        }
        T("he turns at most a tenth of the way round in a picture", jump <= 24); T("his legs and the rest of him are of the outfit and the weapon he has", !lost); frames(0, 60); start_at(0); frames(0, 30); T("he wakes up in the gown, however well he is", IN_THE_DARK && g.health == HEALTH && HIS_COAT == 2); begin(); wake(F(486), U(3 * FLOOR + 150)); nobody(); frames(0, 2); g.health = 3; { drop_t *d = leave(SUIT_, g.x, g.y); d->x1 = d->x0; d->y1 = d->y0; } frames(0, 40);
        g.beaten = 1; frames(0, 2); T("the Head Surgeon's card is shown", g.keys == 1 && g.keys_t > 0); g.beaten = 3; frames(0, 2); T("and the Director's permit", g.keys == 3); g.beaten = 0;
        T("his suit: he puts it on, and is well", g.dressed && g.health == HEALTH && HIS_COAT == 0); g.safe = 0; hurt_him(5, 2); T("it tears when he is hit", HIS_COAT == 1); begin(); wake(F(110), F(130)); nobody(); frames(PAD_B, 20); frames(0, 60); T("and he looks to where he aims", HIS_WAY(g.face) == 2 * g.aim && HIS_WAY(g.tread) == 2 * g.aim);
    }
    {                                               /* Those drawn in 16 directions: he turns without a jump, strikes once, and lies down for good */
        static const char WHO_[] = "ndicalyekrthvb"; s32 i, k, n, jump = 0, lost = 0, seen = 0, struck = 0, shots_ = 0, up = 0, apart = 0, first[3] = { 0, 0, 0 }; foe_t *a;
        begin(); wake(F(110), F(130)); frames(0, 90);
        for (n = 0; n < 560; n++) {
            s32 was, way_ = 0, silly; g.idle = 0; g.x = F(110); g.y = F(130); a = stands(WHO_[n % 14], g.x + F(60), g.y); a->rest = 0; foe[1].on = 0; g.frozen = g.drowsy = g.afire = g.thaw = 0; was = a->face; seen |= 1 << a->look; g.hits[1] = 0; g.safe = 0; g.health = HEALTH;
            for (i = 0; i < 300 && (!(way_ & 2) || (!ARMED(a) && !(struck >> a->look & 1))); i++) {      /* The first blow falls short of who stands still: he has time to go */
                u32 image; g.health = HEALTH; frames(n / 14 % 2 ? 0 : i < 60 ? PAD_UP : i < 120 ? PAD_DOWN : 0, 1); k = (signed char)(a->face - was); jump = max_(jump, abs_(k)); was = a->face;
                image = foe_image(a); lost += image < FOE_ART[a->look][a->act] || image >= (u32)FOE_ART[a->look][a->act] + 16 * STEPS; way_ |= a->act == ATTACK ? 1 : way_ & 1 ? 2 : 0;
                for (k = 0; k < (s32)N(shot); k++) if (shot[k].on && shot[k].side) { shots_ |= 1 << a->look; shot[k].on = 0; if (ARMED(a)) way_ |= 2; }
                if (g.safe > 0) { struck |= 1 << a->look; g.safe = 0; }
            }
            silly = a->silly; first[0] += silly; hurt(a, 99, g.x, g.y); k = a->turn;
            for (i = 0; i < 400 && !a->down; i++) { u32 image = foe_image(a) - FOE_ART[a->look][DIE + silly]; lost += image >= 8 * DYING || (s32)image / DYING != k; g.safe = 9; frames(0, 1); } up += !a->down; apart = max_(apart, i);
        }
        T("all twenty of the staff, patients, men in black and makers' people come, the hound and the rat, and three business people", seen == (1 << L_SURGEON) - 1); T("none turns faster than 5 of 256 a picture", jump <= 5); T("each picture is one of his own, of that movement and direction", !lost);
        T("only two of them shoot", shots_ == (1 << L_AGENT | 1 << L_KER)); T("and all the others strike from close by", struck == (seen & ~(1 << L_AGENT | 1 << L_KER))); T("each death ends within three seconds", !up && apart < 180); T("about one in five isn't serious", first[0] > 70 && first[0] < 165); nobody();
    }
    {                                               /* The X-ray room, and an explosion */
        s32 i, on = 0, n = 0, most = 0, d; foe_t *a = foe;
        begin(); wake(F(344), U(3 * FLOOR + 250)); frames(0, 5); T("no X-ray in the corridor", !g.beam && !beamed(g.x, g.y));
        g.x = F(300); g.y = U(3 * FLOOR + 380); frames(0, 1); for (i = 0; i < FOES; i++) foe[i].on = 0;
        come('n', F(400), g.y); come('a', F(420), g.y); for (i = 0; i < 220; i++) { g.safe = 9; frames(0, 1); on += beamed(g.x, g.y); }
        T("in its room it is on for 66 pictures of 110", on == 2 * BEAM_ON); while (g.beam != 5) { g.safe = 9; frames(0, 1); }
        T("a nurse is bones, and a man in black a small one", a[0].act != DIE && foe_image(&a[0]) >= BONES[0] && foe_image(&a[0]) < (u32)(BONES[2] + 112) && small(&a[1]));
        begin(); wake(F(140), F(130)); frames(0, 30); burst(F(170), g.y, 1); for (i = 0; i < (s32)N(flung); i++) n += flung[i].on;
        for (i = 0; i < 180; i++) { d = (s32)g.dropped; g.safe = 9; frames(0, 1); most = max_(most, (s32)g.dropped - d); } for (i = 0, d = 0; i < (s32)N(flung); i++) d += flung[i].on;
        T("an explosion throws four things at the screen, and in the end they are gone", n == 4 && !d && most < 1000);
    }
    {                                               /* Its light, the shadows and its wave through the picture */
        s32 i, k, x[2], lights = 0, waved = 0, still = 0, big = 0, near_, far_; u32 tint; const u32 shade = IMAGES[4 * E_SHADE22];
#define SHADE_AT(n)     for (k = 0; list[0][k].ctrl != SPR_END; k++) if (list[0][k].tex_adr == shade) x[n] = (s32)(list[0][k].xy & 0xFFFF) + (s32)(list[0][k].box & 0xFFFF) / 2
        begin(); wake(F(140), F(130)); frames(0, 30); nobody(); for (i = 0; i < 40; i++) { g.safe = 0; frames(0, 1); } x[0] = x[1] = 0; SHADE_AT(0);
        for (k = 0; list[0][k].ctrl != SPR_END; k++) still += list[0][k].box >> 31; tint = shine(0x808080, g.x, g.y); T("without an explosion there is no light of one, and nothing follows the line table", !glows && !still && shock.t < 0);
        burst(g.x - F(40), g.y, 0); g.safe = 0; frames(0, 2); SHADE_AT(1);
        for (k = 0; list[0][k].ctrl != SPR_END; k++) { lights += list[0][k].tex_adr == IMAGES[4 * E_GLOW] && list[0][k].ctrl & SPR_ADD && (list[0][k].ctrl >> 8 & 7) == 3; waved += list[0][k].box >> 31; }
        T("an explosion lights the floor", lights == 1); near_ = (s32)(shine(0x808080, g.x, g.y) >> 16); far_ = (s32)(shine(0x808080, g.x + F(200), g.y) >> 16); T("and who is near, but not who is far away", near_ > (s32)(tint >> 16) + 20 && far_ <= 0x80);
        T("his shadow falls away from it", x[0] && x[1] > x[0] + 8); T("the wave takes the place along, but not what is written on the screen", waved && waved < k);
        waves(); for (i = 0; i < 480; i++) { const s32 v = host_wave[i]; big = max_(big, abs_(v)); } T("by at most as many dots as are drawn beyond the edges", big > 2 && big <= SHOCK);
        for (i = 0; i < BLAST_LASTS; i++) { g.safe = 9; frames(0, 1); } for (k = 0, still = 0; list[0][k].ctrl != SPR_END; k++) still += list[0][k].box >> 31; T("and then it is over", !still && shock.t < 0);
    }
    {                                               /* The dark basement, where he wakes up, and the bed in front of the door */
        s32 i, k, n, at, lit = 0, out = 0; static const u32 way[3] = { PAD_DOWN, PAD_RIGHT, PAD_LEFT }; static const s16 from[3][2] = { { 358, 575 }, { 325, 610 }, { 405, 610 } };
        start_at(0); frames(0, 90); T("a new game begins in the basement, in the old room", g.y >> 16 > FLOOR && room_at(g.x, g.y) == R_TRIALS && g.mode == PLAYS); T("nobody is there", alive() == 0);
        for (i = 0; i < DOOR_N; i++) if (DOOR[i].room == R_TRIALS) break;
        g.x = F(362); g.y = F(585); frames(0, 60); T("its door stays shut behind the bed", i < DOOR_N && door[i] == 0 && rolls == F(BED_AT));
        for (k = 0; k < 3; k++) {
            start_at(0); frames(0, 30); g.x = F(from[k][0]); g.y = F(from[k][1]); at = rolls; for (n = 0; n < 200 && BED_IN_THE_WAY; n++) frames(way[k], 1);
            T(k == 0 ? "pushed from behind, the bed rolls aside" : k == 1 ? "from the left, to the right" : "from the right, to the left", !BED_IN_THE_WAY && (k == 0 || (rolls > at) == (k == 1))); printf("    %d pictures, the bed from %d to %d\n", n, at >> 16, rolls >> 16);
            for (n = 0; n < 400 && g.y < F(660); n++) { s32 d = g.x - F(362); frames(abs_(d) > F(3) && g.y < F(600) && abs_(g.x - rolls) > F(40) ? (d > 0 ? PAD_LEFT : PAD_RIGHT) : abs_(d) > F(3) ? (g.y > F(585) ? PAD_UP : d > 0 ? PAD_LEFT : PAD_RIGHT) : PAD_DOWN, 1); }
            T("and out he goes", g.y >= F(660)); if (g.y < F(660)) printf("    stuck at %d %d, bed %d\n", g.x >> 16, g.y >> 16, rolls >> 16);
        }
        for (i = 0; i < 400; i++) { s32 c; frames(i % 90 < 45 ? PAD_RIGHT : PAD_DOWN, 1); for (c = 0; c < dims; c++) if (box[c].w) { lit++; out += box[c].x < dim_x - POOL || box[c].x + box[c].w > dim_x + POOL || box[c].y < dim_y - POOL || box[c].y + box[c].h > dim_y + POOL; } }
        T("nothing is drawn outside the pool of light", lit > 1000 && !out); start_at(0); g.y = F(140); g.x = F(140); frames(0, 2); T("upstairs there is light", dims == 0);
    }
    {                                               /* From the second floor over the walkway into the other building, and down to the reception */
        s32 i, n, most = 0, line = 0, j, edge = 0; const sprite_t *q;
        begin(); wake(F(BRIDGE_DOOR_X), U(2 * FLOOR + 216)); frames(PAD_UP, 70); T("the walkway is shut while the surgeon has the key", g.mode == PLAYS && g.title == B_KEY);
        g.beaten = 1; for (i = 0; i < 60 && g.mode == PLAYS; i++) { g.safe = 9; frames(PAD_UP, 1); } T("then it is open", g.mode == SPANS); frames(0, 40); T("the city is behind it", behind.tables == 3 && !behind.off && THREE_HOW == TE_CTRL_ON); T("the muzak is silent, and the wind blows", wind_on && !g.news_t && alive() == 0);
        for (n = 0; n < 2000 && g.mode == SPANS; n++) {
            static s32 cl[481]; s32 k = 0; frames(span_demo() | (n % 200 > 100 && g.x < F(690) ? PAD_DOWN : 0), 1); edge |= g.mode == SPANS && g.y > max_(span_low(g.x), F(186)) + F(8); memset(cl, 0, sizeof cl);
            for (q = list[0]; q->ctrl != SPR_END; q++, k++) { cl[q->xy >> 16] += (s32)(q->box & 0xFFFF) + 13; cl[(q->xy >> 16) + (q->box >> 16 & 1023) + 1] -= (s32)(q->box & 0xFFFF) + 13; }
            for (j = 1; j < 480; j++) { cl[j] += cl[j - 1]; line = max_(line, cl[j]); } most = max_(most, k);
        }
        printf("    %d pictures over it, at most %d sprites, busiest line %d clocks\n", n, most, line); T("he keeps off the broken edge", !edge); T("every line in time", line <= 3200 && most <= MOST);
        T("and he is in the other building", g.mode == PLAYS && g.y >= U(3 * FLOOR) && abs_(g.x - F(CAME_X)) < F(9) && !wall(WALK, g.x, g.y)); frames(0, 3); T("with its muzak", !wind_on); T("and nothing in space behind", !THREE);
        begin(); wake(F(CAME_X), U(3 * FLOOR + 216)); g.beaten = 1; frames(PAD_UP, 70); T("no way back before the Director has signed", g.mode == PLAYS);
        begin(); wake(F(486), U(3 * FLOOR + 215)); g.beaten = 3; title(0); for (i = 0; i < 200; i++) { g.safe = 9; frames(PAD_UP, 1); } T("signed for: but these stairs don't lead out", g.y > U(3 * FLOOR) && g.title == B_BACKTO);
        begin(); wake(F(CAME_X), U(3 * FLOOR + 216)); g.beaten = 3; for (i = 0; i < 60 && g.mode == PLAYS; i++) { g.safe = 9; frames(PAD_UP, 1); } T("back over the walkway", g.mode == SPANS && span.back && g.x > F(700)); most = line = edge = 0;
        for (n = 0; n < 2000 && g.mode == SPANS; n++) {
            static s32 cl[481]; s32 k = 0; frames(span_demo() | (n % 200 > 100 && g.x > F(110) ? PAD_DOWN : 0), 1); edge |= g.mode == SPANS && g.y > max_(span_low(g.x), F(186)) + F(8); memset(cl, 0, sizeof cl);
            for (q = list[0]; q->ctrl != SPR_END; q++, k++) { cl[q->xy >> 16] += (s32)(q->box & 0xFFFF) + 13; cl[(q->xy >> 16) + (q->box >> 16 & 1023) + 1] -= (s32)(q->box & 0xFFFF) + 13; }
            for (j = 1; j < 480; j++) { cl[j] += cl[j - 1]; line = max_(line, cl[j]); } most = max_(most, k);
        }
        printf("    %d pictures back, at most %d sprites, busiest line %d clocks\n", n, most, line); T("he keeps off the broken edge on the way back", !edge); T("every line in time on the way back", line <= 3200 && most <= MOST);
        T("and he is on the second floor again", g.mode == PLAYS && g.y / U(FLOOR) == 2 && abs_(g.x - F(BRIDGE_DOOR_X)) < F(9) && !wall(WALK, g.x, g.y)); frames(PAD_UP, 60); T("once is enough", g.mode == PLAYS);
        begin(); wake(F(486), U(2 * FLOOR + 215)); g.beaten = 3; for (i = 0; i < 400 && g.y > U(FLOOR); i++) { g.safe = 9; frames(PAD_UP, 1); } T("down to the reception", g.y < U(FLOOR) && room_at(g.x, g.y) == R_RECEPTION && !wall(WALK, g.x, g.y));
        for (i = 0; i < 400; i++) { g.safe = 9; frames(PAD_LEFT | (i / 60 & 1 ? PAD_UP : PAD_DOWN), 1); } T("the wall to the corridor is shut", g.x > F(700) && g.mode == PLAYS);
        for (i = 0; i < 6; i++) {                       /* Along all of the corridor, from both sides */
            begin(); wake(F(i & 1 ? 720 : 684), F(222 + 20 * (i / 2))); g.safe = 999; frames(i & 1 ? PAD_LEFT : PAD_RIGHT, 60); T("nobody walks through it", g.mode == PLAYS && (i & 1 ? g.x > F(706) : g.x < F(698)));
        }
    }
    {                                               /* Who stands nearer than the barrel is long; and the right stick */
        static const signed char to[8][2] = { { 0, -99 }, { 70, -70 }, { 99, 0 }, { 70, 70 }, { 0, 99 }, { -70, 70 }, { -99, 0 }, { -70, -70 } };
        static const u16 by[8] = { PAD_X, PAD_X | PAD_A, PAD_A, PAD_B | PAD_A, PAD_B, PAD_B | PAD_Y, PAD_Y, PAD_X | PAD_Y };
        s32 i, k, dead = 0, aims = 0; foe_t *a;
        for (k = 0; k < 8; k++) {
            begin(); wake(F(350), F(240)); g.safe = 1 << 20; for (i = 0; i < FOES; i++) foe[i].on = 0; frames(0, 2);
            a = stands('n', g.x + 7 * si(k * 32), g.y - 7 * co(k * 32)); for (i = 0; i < 150 && a->on && a->act != DIE; i++) { a->x = g.x + 7 * si(k * 32); a->y = g.y - 7 * co(k * 32); frames(by[k], 1); } dead += a->act == DIE || !a->on;
            begin(); wake(F(350), F(240)); g.safe = 1 << 20; for (i = 0; i < FOES; i++) foe[i].on = 0; host_sticks = (u32)(to[k][1] & 255) << 24 | (u32)(to[k][0] & 255) << 16; { s32 t, shots = 0; for (t = 0; t < 30; t++) { frames(PAD_STICKS | PAD_LEFT, 1); for (i = 0; i < (s32)N(shot); i++) shots += shot[i].on; } aims += (g.aim == k && g.x < F(349)) + (shots ? 100 : 0); }
        }
        T("who is pressed against him can be shot, all around", dead == 8); T("the right stick shoots eight ways, and he walks another", aims == 808);
        begin(); wake(F(350), F(240)); host_sticks = 0x00200000; for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0; frames(PAD_STICKS, 30); for (i = k = 0; i < (s32)N(shot); i++) k += shot[i].on; T("a stick near its middle does nothing", !k);
        host_sticks = 0x00630000; begin(); wake(F(350), F(240)); for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0; frames(0, 30); for (i = k = 0; i < (s32)N(shot); i++) k += shot[i].on; T("nor one that isn't there", !k);
        to_title(); frames(0, 9); frames(PAD_STICKS, 9); T("nor on the title", g.mode == TITLE); host_sticks = 0;
    }
    {                                               /* The loudspeakers */
        s32 i, k, seen_ = 0, ok = 1, most_ = 0, said = 0, jokes = 0, again = 0, want = 0; begin(); wake(F(140), F(130)); title(0); speaks = 0;
        for (k = 0; k < (s32)NEWS_N; k++) want += NEWS[k].joke;
        for (i = 0; i < 80000 && seen_ < 2 * (s32)NEWS_N - want; i++) {
            u32 was = g.news_t, n = g.news; g.safe = 9; frames(0, 1); most_ = max_(most_, (s32)g.news_t); said += was == NEWS_FROM - 1 && g.news_t == NEWS_FROM && snd.taken;
            for (k = 0; k < FOES; k++) foe[k].on = 0;
            if (!was && g.news_t) { ok &= g.news < NEWS_N ? (s32)g.news == seen_ : g.news > n || !NEWS[g.news % NEWS_N].joke; seen_++; jokes += NEWS[g.news % NEWS_N].joke && g.news < NEWS_N; again += NEWS[g.news % NEWS_N].joke && g.news >= NEWS_N; }
            if (g.idle > 1000) g.idle = 0;
        }
        T("announcements, one after the other, and all over again", ok && seen_ == 2 * (s32)NEWS_N - want); T("a joke is told once", jokes == want && want && !again); T("each has its voice, and the longest takes less than half a minute", said == seen_ - 1 && most_ < 1700);
    }
    {                                               /* The makers' people, and what turns */
        s32 i, k, n = 0, m = 0, d, d2; const sprite_t *s; foe_t *a;
        begin(); wake((ROOM[R_LAB].x0 + ROOM[R_LAB].x1) << 15, U(ROOM[R_LAB].y1 - 30)); frames(0, 20);
        for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].kind == HAZMAT) m |= 1 << foe[i].look;
        for (; m; m &= m - 1) n++;
        for (s = list[0]; s->ctrl != SPR_END; s++) m |= 1 << (s->tex_row >> 20);
        T("three makers have people in the laboratory", n == 3); T("and those in sight have their own colours", m & 1 && m & 4);
        /* Lyssa's: the leash, and what happens when nobody holds it */
        begin(); wake(F(110), F(130)); frames(0, 90); a = stands('y', g.x + F(70), g.y); T("Lyssa's man walks a patient", foe[1].on && foe[1].look == L_PET && foe[1].led == 1);
        for (i = 0, k = 0, d = 0; i < 200; i++) { g.safe = 9; a->rest = 99; a->act = RUN; frames(0, 1); d = max_(d, far(foe[1].x - a->x, foe[1].y - a->y)); k |= foe[1].act == ATTACK; } T("who never goes farther than the leash, and doesn't bite yet", d < LEASH_LONG + F(8) && !k && foe[1].led == 1); printf("    at most %d apart\n", d >> 16);
        nobody(); a = stands('y', g.x + F(70), g.y); a->rest = 0; for (i = 0; i < 400 && foe[1].led; i++) { g.safe = 9; frames(0, 1); } T("he lets go", a->act != DIE && !foe[1].led); g.safe = 0; for (i = 0; i < 400 && g.safe <= 0; i++) { a->rest = 99; g.health = HEALTH; frames(0, 1); } T("and the patient comes and bites", g.safe > 0 && i < 400);
        nobody(); g.arm = RIFLE; a = stands('y', g.x + F(60), g.y); come('n', g.x + F(90), g.y + F(12)); k = foe[2].hp; hurt(a, 99, g.x, g.y); for (i = 0; i < 500 && foe[2].hp == k; i++) { g.safe = 9; foe[2].rest = 99; frames(0, 1); } T("without him it is the others who are bitten", foe[1].led == WILD && foe[2].hp < k);
        /* Lethe's: he sees less, and his feet drift */
        nobody(); a = stands('l', g.x + F(26), g.y); a->rest = 0; g.safe = 0; g.health = HEALTH; for (i = 0; i < 300 && !g.drowsy; i++) { g.safe = 0; frames(0, 1); } T("Lethe's man has him breathe in", g.drowsy > 100 && g.health < HEALTH); nobody(); g.safe = 999;
        for (k = 0, n = 0; g.drowsy; ) { frames(n & 64 ? PAD_LEFT : PAD_RIGHT, 1); n++; k += g.vy != 0; } T("for three seconds his feet go where they like", n > 100 && n < 180 && k > 30 && k < n); d = g.y; frames(PAD_RIGHT, 10); T("and then they don't", g.y == d);
        /* Ate's: who is held burns */
        nobody(); g.x = F(110); a = stands('e', g.x + F(26), g.y); a->rest = 0; for (i = 0; i < 300 && !g.afire; i++) { g.safe = 0; g.health = HEALTH; frames(0, 1); } nobody(); k = g.health; T("Ate's man holds him, and he is on fire", g.afire > 100 && k == HEALTH - 2); frames(0, 130); T("which costs him two more, and goes out", g.health == k - 2 && !g.afire);
        /* Ker's: ice */
        nobody(); a = stands('k', g.x + F(70), g.y); a->rest = 0; for (i = 0; i < 300 && !g.frozen; i++) { g.safe = 0; g.health = HEALTH; frames(0, 1); } T("Ker's man freezes him", g.frozen > 40); nobody(); for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0; d = g.x; n = g.recoil; frames(PAD_RIGHT | PAD_A, 30); T("then he can't walk or shoot", g.x == d && g.recoil > n); frames(PAD_RIGHT, 50); T("but soon he can", g.x > d);
        g.x = F(110); stands('k', g.x + F(60), g.y); come('a', g.x + F(110), g.y); foe[1].hp = 9; for (i = 0; i < 900 && !foe[1].fire; i++) { g.safe = 9; foe[0].hp = 6; foe[0].rest = min_(foe[0].rest, 5); foe[1].rest = 99; foe[1].act = RUN; frames(0, 1); } T("and the men in black as well", ICED(&foe[1]) && foe[1].hp < 9);
        foe[0].on = 0; frames(0, 30); d = foe[1].x; d2 = foe[1].c; frames(0, 20); T("they stand still in it", abs_(foe[1].x - d) < F(.1) && foe[1].c == d2 && foe[1].act != DIE); hurt(&foe[1], 1, g.x, g.y); T("and break at the first hit", !foe[1].on && g.safe);
        /* Ara's: only when nobody looks */
        nobody(); g.safe = 0; a = stands('r', g.x + F(90), g.y); g.aim = 2; frames(0, 20); d = a->x; d2 = a->c; for (i = 0; i < 150; i++) { g.safe = 9; g.aim = 2; frames(0, 1); } T("Ara's man doesn't move while he looks", a->x == d && a->c == d2 && a->on); g.aim = 6; for (i = 0; i < 200 && far(a->x - g.x, a->y - g.y) > F(32); i++) { g.safe = 9; frames(0, 1); } T("and is there when he looks away", i < 90); printf("    %d pictures for 60 units\n", i);
        for (i = 0; i < 200 && a->act != ATTACK; i++) { g.safe = 9; frames(0, 1); } for (i = 0; i < 60 && g.safe; i++) { g.safe = 0; frames(0, 1); } T("with something behind his back", i < 200); nobody();
        begin(); wake(F(140), F(130)); frames(0, 30); g.safe = 0; g.dressed = 1; g.health = 9; hurt_him(1, 2); frames(0, 6); for (n = 0, s = list[0]; s->ctrl != SPR_END; s++) n += s->ctrl & SPR_BLOCK && s->b && s->c == -s->b && s->a == s->d;
        T("a hit tears his coat, and the rags turn", n > 4);
    }
    frames(0, 1801); T("nobody there for half a minute: the title", g.mode == TITLE);
    frames(0, 3); T("the title has the triangle engine's rides' textures", behind.tables == 1 && !behind.off && THREE); frames(PAD_R, 1); T("R: the road, and the engine is off for one picture", ON_ROAD && behind.off && !THREE && behind.tables == 1);
    frames(0, 1); T("then it has the road's", !behind.off && THREE_HOW == TE_CTRL_ON && behind.tables == 2); g.safe = 0; g.health = 1; hurt_him(1, 2); frames(0, 200); T("the bill is black behind", g.mode == BILL && !THREE); return wrong;
}
int main(int c, char **a)
{
    FILE *f; long size, i, n; u32 *art;
    if (c < 3 || (c < 4 && strcmp(a[2], "rules") && strcmp(a[2], "behind") && strcmp(a[2], "city") && strcmp(a[2], "dawn")) || !(f = fopen(a[1], "rb"))) return 1;
    fseek(f, 0, SEEK_END); size = ftell(f); rewind(f);
    art = mmap((void *)0x04040000ul, (size_t)size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (art != (void *)0x04040000ul || fread(art, 1, (size_t)size, f) != (size_t)size) { perror("art"); return 1; }
    fclose(f); (void)list;
    (void)sound_jump;
    if (!strcmp(a[2], "rules")) return rules();
    if (!strcmp(a[2], "watch")) return watched((u32)atoi(a[3]));
    if (!strcmp(a[2], "behind")) return seen_from_everywhere(art);
    if (!strcmp(a[2], "city")) return city_from_everywhere(art);
    if (!strcmp(a[2], "dawn")) return dawn_from_everywhere(art, 0) | dawn_from_everywhere(art, 1);
    if (!strcmp(a[2], "boss")) return fights(atoi(a[3]));
    if (!strcmp(a[2], "works")) { sound_begin(SOUND, 0); snd.moods = &mood; }
    if (!strcmp(a[2], "works")) return shifts(atoi(a[3]));
    if (!strcmp(a[2], "styx")) return crossings(atoi(a[3]), c > 4, 0);
    if (!strcmp(a[2], "styx2")) return crossings(atoi(a[3]), c > 4, 1);
    if (!strcmp(a[2], "rgb") && c >= 7) {
        if (c > 7) host_pads = (u32)strtoul(a[7], 0, 16);
        host_option[0] = (u32)atoi(a[4]); host_option[1] = (u32)atoi(a[5]); setup(); sound_begin(SOUND, 0); snd.moods = &mood; return drawn(art, size, a[3], atoi(a[6]));
    }
    if (!strcmp(a[2], "list")) {
        if (c > 9) { host_pads = (u32)strtoul(a[8], 0, 16); host_log = fopen(a[9], "w"); }
        host_option[0] = (u32)atoi(a[4]); host_option[1] = (u32)atoi(a[5]); setup(); sound_begin(SOUND, 0); snd.moods = &mood; f = fopen(a[3], "wb"); n = atoi(a[6]) + atoi(a[7]);
        for (i = 0; i < n; i++) { u32 k = 0; game_picture(list[0]); game_sound(); if (i < atoi(a[6])) continue; while (list[0][k].ctrl != SPR_END) k++; fwrite(&k, 4, 1, f); fwrite(list[0], 64, k, f); }
        fclose(f); printf("him %d,%d health %d score %u mode %u, %u left out\n", g.x >> 16, g.y >> 16, g.health, g.score, g.mode, g.dropped); return 0;
    }
    {
        u32 wild = c > 4 ? (u32)atoi(a[4]) : 0, most = 0, over = 0, stuck = 0, stay = 0, modes[10] = { 0 }, last = 10, longest = 0, runs = 0, road_only, works_only; s32 lx = 0, ly = 0, line = 0, late = 0; long line_at = 0;
        host_option[1] = wild ? 0 : 1 << 18; works_only = c > 5 && !strcmp(a[5], "works"); road_only = c > 5 && !works_only; if (road_only) host_option[1] |= 1u << 24; setup(); sound_begin(SOUND, 0); snd.moods = &mood; n = atoi(a[3]);       /* 1 << 18: no title, the demonstration goes on for ever */
        for (i = 0; i < n; i++) {
            u32 k = 0, d = g.dropped; s32 j;
            if (wild) { if (i % 23 == 0) { wild = wild * 1664525u + 1013904223u; host_pads = 0x8000 | (wild >> 12 & 0xFF) | (wild >> 24 & 63 ? 0 : PAD_START); } }
            if (road_only && !ON_ROAD && g.mode == PLAYS) { road_begin(); if (wild) g.demo = 0; }
            if (works_only && !ON_WORKS && g.mode == PLAYS) { works_begin(); g.demo = !wild; }
            game_picture(list[0]); game_sound();
            while (list[0][k].ctrl != SPR_END) k++;
            if (k > most) most = k;
            if (g.dropped >= d + 1000) over++;
            {                                       /* A clock a dot, or the time to read its texels, and 12 a sprite: as charon_scene_image.py. What is turned waits for texels more often */
                static s32 clocks[481]; u32 q; memset(clocks, 0, sizeof clocks);
                for (q = 0; q < k; q++) { s32 w = ((s32)(list[0][q].box & 0xFFFF) + 1) * (list[0][q].ctrl & SPR_BLOCK ? 11 : 8) / 8, y = (s32)(list[0][q].xy >> 16), h = (s32)(list[0][q].box >> 16 & 1023) + 1; clocks[y] += w + 12; clocks[y + h] -= w + 12; }
                for (j = 1; j < 480; j++) clocks[j] += clocks[j - 1];
                for (j = 0; j < 480; j++) { if (clocks[j] > line) { line = clocks[j]; line_at = i; } late += clocks[j] > 3200; }
            }
            if (g.mode != last) { if (n < 100000 && !wild) printf("%6ld mode %u at %d,%d score %u health %d lit %08x%08x beaten %u\n", i, g.mode, g.x >> 16, g.y >> 16, g.score, g.health, g.lit_rooms[1], g.lit_rooms[0], g.beaten); if (g.mode < 10) modes[g.mode]++; last = g.mode; }
            if (g.mode == PLAYS && wall(SIGHT, g.x, g.y)) { stuck++; if (stuck == 1) printf("in a wall at %d,%d, picture %ld\n", g.x >> 16, g.y >> 16, i); }
            if (far(g.x - lx, g.y - ly) > F(20)) { lx = g.x; ly = g.y; stay = 0; } else if (++stay > longest) { longest = stay; }
            runs += alive() > 0;
        }
        printf("%ld pictures: at most %u sprites, %u pictures with too many, busiest line %d clocks (picture %ld), %d lines over 3200, %u extras left out; in a wall %u times; stood %u pictures at the longest; %u%% of the time with somebody; times it was play %u, fall %u, bill %u, over %u, clear %u; score %u\n", n, most, over, line, line_at, late, g.dropped, stuck, longest, (u32)(100ul * runs / (u32)n), modes[0], modes[1], modes[2], modes[3], modes[4], g.score);
        return stuck || over;
    }
}
