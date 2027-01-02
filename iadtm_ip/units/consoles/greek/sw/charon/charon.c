/* Author: Kyle D. Gilsdorf */
/* Charon, Greek's first game: level 1, to be played. Runs from DDR; the boot ROM (greek_scene.c) starts it. The rules are
   those of the recording, sw/charon/art/charon_scene.py and charon_hospital.py; doc/CHARON.md says which are here already.
   The art, the map and the numbers of the images come from sw/charon/art/charon_game_image.py.

   Pad 1: the cross walks; Y, B, A and X shoot to the left, down, right and up, two together at a slant; Start holds the game.
   When nobody touches the pad it plays by itself, as a demonstration, always in the same way.

   Positions are in units of the map, 16 bits after the point; two texels are a unit. Angles are 0 to 255, clockwise
   from the right. A direction is 0 to 7, clockwise from up. The same code runs on a PC in sw/charon/charon_host.c. */
#include "greek.h"
#ifdef HOST
#undef PADS
#define PADS            host_pads
#undef STICKS
#define STICKS          host_sticks
#endif
typedef short s16;
typedef unsigned short u16;
typedef unsigned char u8;
typedef int s32;
typedef long long s64;
typedef struct { s16 x0, y0, x1, y1; const char *waits; } room_t;
typedef struct { s16 x0, x1, y0; u16 panel; s16 room; u8 shut; } door_t;
typedef struct { s16 x, y; u16 image; s16 room; } tile_t;
typedef struct { s32 sort; s16 x, y; u16 image; s16 room; u8 wall; u32 tint; } thing_t;
typedef struct { s16 x, y; } bed_t;
typedef struct { u8 kind; s16 x, y; } goods_t;
#include "charon_art.h"
#ifndef HOST
#define IMAGES          ((const u32 *)0x04040000u)
#define OPTION(n)       (((const u32 *)0x04000000u)[2 + (n)])  /* For the benches: pictures to play unseen first, the room to begin in, and 256 times a gun for it; and 65536 for a ride from there, which has to be in a lift; and 2^29 for Lethe */
#endif
#include "greek_sound.h"

#define F(v)            ((s32)((v) * 65536.0))      /* Only of constants: there is no arithmetic of fractions at run time */
#define U(v)            ((s32)(v) * 65536)          /* Of whole numbers, at any time */
#define N(a)            (sizeof(a) / sizeof(*(a)))
#define SI              F(0.788)                    /* How the ground is foreshortened, and what stands on it */
#define UP              F(0.6157)
#define FLOOR           448
#define MOST            200                         /* Sprites in a list */
#define LINE_MOST       3000                        /* Clocks of the 3,200 that a line has, by a rough count */
#define LIGHT_MOST      (LINE_MOST + 150)           /* And with the light on the floor, which comes last and gets smaller where that isn't enough */
#define BANDS           60                          /* The screen in bands of 8 lines, for that count */
#define HEALTH          12

static sprite_t     list[2][MOST + 1];
#ifndef HOST
static volatile u32 loaded;
void __attribute__((interrupt_handler)) game_irq(void) { SE_IRQ_STATUS = SE_IRQ_LIST; (void)SE_IRQ_STATUS; loaded++; }
#endif
#ifdef MEASURE
#include "charon_measure.h"                         /* What the engines count, written down: make measure */
#else
#define NO_3D           0
#endif

#define BEAM_EVERY      110                         /* The X-ray comes on in jerks */
#define BEAM_ON         66

/* ---- Numbers ---- */
static u32 seed;
static u32 rnd(void) { seed = seed * 1664525u + 1013904223u; return seed >> 8; }
static s32 below(s32 n) { return (s32)((rnd() & 0xFFFF) * (u32)n >> 16); }
static s32 between(s32 a, s32 b) { return a + (s32)(((s64)(b - a) * (s32)(rnd() & 0xFFFF)) >> 16); }
static s32 mul(s32 a, s32 b) { return (s32)(((s64)a * b) >> 16); }
static s32 abs_(s32 a) { return a < 0 ? -a : a; }
static s32 min_(s32 a, s32 b) { return a < b ? a : b; }
static s32 max_(s32 a, s32 b) { return a > b ? a : b; }
static s32 si(s32 a) { return SINE[a & 255]; }
static s32 co(s32 a) { return SINE[(a + 64) & 255]; }
static s32 far(s32 dx, s32 dy)                      /* The distance, to 3% or so */
{
    s32 a = abs_(dx), b = abs_(dy), m = max_(a, b), n = min_(a, b);
    return m - (m >> 5) + (n >> 2) + (n >> 3);
}
static s32 angle(s32 dx, s32 dy)
{
    u32 a = (u32)abs_(dx), b = (u32)abs_(dy); s32 r;
    while ((a | b) >> 24) { a >>= 1; b >>= 1; }
    if (!(a | b)) return 0;
    r = a >= b ? ARC[(b << 6) / a] : 64 - ARC[(a << 6) / b];
    if (dx < 0) r = 128 - r;
    return (dy < 0 ? -r : r) & 255;
}
static s32 way(s32 dx, s32 dy) { return ((angle(dx, dy + (dy >> 2) + (dy >> 6)) + 64 + 16) >> 5) & 7; }        /* 1 / SI is 1.27 */
static s32 turn_to(s32 from, s32 to) { return (from + (((to - from) & 7) <= 4 ? 1 : 7)) & 7; }

#include "charon_ride.h"
#include "charon_styx.h"
#include "greek_pill.h"

/* ---- The game ---- */
#ifdef HOST
static void colors_to(u32 at, const u32 *from, u32 n);      /* charon_host.c */
#else
static void colors_to(u32 at, const u32 *from, u32 n) { u32 i; SE_PAL_ADR = at; for (i = 0; i < n; i++) SE_PAL_DAT = from[i]; }
#endif
enum { RUN, ATTACK, DIE };
enum { NURSE, DOCTOR, INMATE, COOK, AGENT, SUIT, HAZMAT, HOUND, BRUTE, SOLDIER, SCRAPPER, BURNER, GHOUL, BYSTANDER, RAT };     /* From SOLDIER to BYSTANDER: those of the road */
#define BEAST(k)        ((k) == HOUND || (k) == RAT)
typedef struct { s32 v; s16 hp, reach, stride, points; u8 side, harm; } kind_t;
/* Those drawn in STEPS pictures come first. Of the men in black only the first has a pistol, the others have to come close */
#define SMOOTH_(a)      ((a)->look < SMOOTH)
#define ARMED(a)        ((a)->kind == HAZMAT ? (a)->look == L_KER : SHOOTS((a)->kind) && (a)->look != L_AGENT2 && (a)->look != L_AGENT3)
#define WILD            255                         /* Of led: nobody holds him any more, and he bites everybody */
#define TIED(a)         ((a)->led && (a)->led != WILD)
#define LEASH_LONG      F(44)
#define ICED(a)         ((a)->kind != BYSTANDER && (a)->fire)
#define ICE_TINT        0x5C98D0
static const kind_t KIND[] = {                      /* Speed, hits, reach, length of a stride; points; whose side; what a blow of his takes */
    { F(.95), 5, 30, 30, 150, 0, 2 }, { F(.8), 7, 30, 30, 200, 0, 2 }, { F(.8), 5, 31, 34, 100, 0, 2 }, { F(.8), 7, 30, 30, 200, 0, 2 }, { F(.75), 9, 140, 34, 500, 1, 1 },
    { F(.95), 6, 31, 34, 250, 2, 2 }, { F(.7), 6, 128, 36, 250, 2, 1 }, { F(1.65), 4, 48, 46, 150, 0, 2 }, { F(.62), 52, 50, 44, 2000, 0, 5 },
    { F(.85), 7, 150, 34, 250, 1, 1 }, { F(1.1), 7, 33, 36, 200, 3, 2 }, { F(.62), 12, 78, 34, 500, 3, 2 }, { F(.8), 5, 31, 34, 100, 4, 2 }, { F(1.25), 2, 0, 34, 0, 5, 0 }, { F(1.5), 1, 34, 20, 25, 0, 1 } };
#define BLEEDS(k)       (KIND[k].side && (k) != GHOUL)
#define SHOOTS(k)       ((k) == AGENT || (k) == HAZMAT || (k) == SOLDIER)
typedef struct {
    s32 x, y, vx, vy, px, py, c, lx, ly, seen;
    s16 hp, gone, rest, turned, lit;
    u8 on, kind, look, act, turn, down, sees, pop, headless, dye, fire, face, silly, led;  /* pop: how long his head has been swelling; dye: the bank of the palette that he is drawn with; fire: how long a bystander has burned; face: where he looks, 256 to a turn, clockwise from up, for the pictures only; silly: how he will die; led: who has him on a leash, from 1. Of all but bystanders, fire is for how long they are frozen */
} foe_t;
typedef struct { s32 x, y, vx, vy; s16 left; u8 on, gun, turn, side, harm; } shot_t;      /* side: 0 his, 1 a bullet, 2 a needle */
typedef struct { s32 x, y, vx, vy; u16 image; s16 t; u8 on, frames, ticks, light, back, at; signed char spin; } fx_t;      /* at: its angle at first; spin: what is added in each picture, 0 for what doesn't turn */
typedef struct { s32 x, y; u16 image; } mark_t;
typedef struct { s32 x, y, x0, y0, x1, y1; s16 t; u8 on, what, stays; } drop_t;
typedef struct { s32 x, y; u16 image; s16 t; } label_t;
typedef struct { s16 x, y, hp; u8 kind; } crate_t;
typedef struct { s32 x0, y0, x1, y1; s16 t; u8 on, kind, size, at, back; } flung_t;       /* On the screen, in units; size 3 flies past the glass */
enum { RIFLE, SCATTER, REPEATER, ROCKET, PUMP, ARMOUR, LETHE, LYSSA, KER, SUIT_, CARD_, PERMIT_ };
static const struct { u8 every, shots; s16 far; u8 harm; s32 v; } GUN[] = { { 8, 0, 190, 1, F(5.2) }, { 22, 20, 130, 1, F(5.2) }, { 4, 110, 190, 1, F(5.2) }, { 42, 8, 190, 10, F(2.6) }, { 14, 24, 150, 2, F(3.4) } };
#define AIR_LASTS       44                          /* Pictures that a puff of the Second Opinion flies */
#define LETHE_LASTS     360                         /* Health, and nobody minds him; but he is slow */
#define LETHE_HEALS     4
#define LYSSA_LASTS     480                         /* Twice as fast and twice as hard; but his hands shake */
enum { PLAYS, FALLS, BILL, OVER, CLEAR, TITLE, CROSSES, FARE, SPANS, ROWS };       /* CROSSES: he is on the Styx; FARE: and pays for it; SPANS: he is on the walkway; ROWS: he rows across the Styx, the first time */
#define KER_TAKES       170                         /* Pictures from the Ker to the river */
#define KER_X           F(878)
#define KER_Y           F(68)
#define KER2_X          F(1012)                     /* At the end of the road, above where the wreck can lie */
#define KER2_Y          U(ROAD_Y + 208)
#define STYX_LASTS      5400                        /* Pictures: a minute and a half */
#define TITLE_LASTS     900                         /* Then the demonstration, and after that the title again */
#define DEMO_LASTS      3600

#define SELLS           12                          /* With every so many he says his line */
#define ASKS_AFTER      300                         /* Pictures that he stands with nobody near, until he shoots finger guns at us */
#define LIFT_WAITS      32                          /* Pictures from when he is in a lift until it is there */
#define FOES            26
#define FXS             96
#define MARKS           40
static struct {
    u32 t, mode, since, score, shown, cost, pad, held, idle, demo, paused, busy_by, popped, thrown, chat, beam, beamed;     /* beam: pictures since the X-ray came on, 0 while he is elsewhere; beamed: how often it did */
    s32 z, cx, cy, shake, near, chain, kills;
    s32 x, y, vx, vy, phase;                        /* Him */
    s32 go, back, aim, face, tread, dressed, keys, keys_t, turned, gun, recoil, stand, health, safe, lit, arm, ammo, armour, lethe, lyssa, stairs, lift, came, ride, lids, out;     /* lift: for how long he has been in one; ride: which picture of the ride it is, 0 for none; lids: how far the lift's doors are shut over the screen, of 256; out: pictures for which he walks out by himself; came: he hasn't left yet what brought him to this floor */
    s32 drowsy, afire, frozen, thaw;                /* What the makers' people do to him: for how long he breathes Lethe's gas, burns, and is ice; and until he can be again */
    s32 asks; u32 sold;                             /* asks: for how long he has had nothing to do, and then where his finger guns are; sold: whom he has killed */
    u32 afloat, debt, ker, ker_there, way;          /* way: 0 the river after the hospital, 1 the one after the road; afloat: he has left for the river; debt: fares he could not pay; ker: pictures since he took it */
    u32 lit_rooms[2], met[2], beaten, dropped, title, title_t, later, told;
    u32 witness, hits[3], heads, lethes, effects, deaths, total, typed, pays, closes, done, news, news_t, news_at;      /* Since the last bill: what hit him, 0 bullets, 1 needles, 2 all else, heads popped, drugs taken. Of the bill: how far it is typed, and when he pays, its last line comes and it is done. news: how many announcements there were; news_t: how long this one has been on, 0 for none; news_at: until the next */
    s32 field_new, head, tail, field_x, field_y, field_floor, goal_x, goal_y, goal_t, demo_x, demo_y, lost, lost_way, stuck, stuck_x, stuck_y;
} g;
static foe_t   foe[FOES];
static shot_t  shot[48];
static fx_t    fx[FXS];
static mark_t  mark[MARKS];
static drop_t  drop[12];
static label_t label[10];
static crate_t crate[GOODS_N];
static flung_t flung[6];
static struct { u16 image; s16 n, each; u32 cost, at, ends; } bill[14];     /* The lines of the hospital bill; when each is begun and typed */
static s32     bills;
static s16     door[DOOR_N];                        /* 0 shut to 256 open */
static s16     fade[ROOM_N];                        /* 0 light to 256 dark */
static u32     marks, fxs;                 /* How many there were */
static s32     sort_at[7];              /* Where each floor's things begin in THING */

static s32     view_x, view_y;                      /* The middle of the screen, where it stays inside the building */

#define ON_ROAD         (g.y >= U(ROAD_Y) && g.y < U(WORKS_Y))         /* Level 2: charon_road.h */
#define ON_WORKS        (g.y >= U(WORKS_Y))         /* Level 3: charon_works.h */
#define LINE_FROM       (UPPER_X - 20)
#define LIT(r)          (g.lit_rooms[(r) >> 5] >> ((r) & 31) & 1)

/* ---- Sounds and short things ---- */
static u32 fx_on, mood, now_, busy_to[2];
static u8  busy_with[2];                            /* Of voices 14 and 15: until which picture they play, and how much that matters */
static void heard(u32 what, s32 x, s32 y)
{
    s32 dx = (x - g.cx) >> 16, dy = (y - g.cy) >> 16, far_ = max_(abs_(dx), abs_(dy)), v = LOUD[what - S_FIRST], left, right, step_;
    u32 voice = 13, much = MATTERS[what - S_FIRST], k;
    if (far_ > 260 || g.later) return;
    if (what > S_REPEATER && what != S_ROCKET && what != S_PFFT) {
        k = busy_to[0] <= now_ ? 0 : busy_to[1] <= now_ ? 1 : busy_with[0] != busy_with[1] ? busy_with[1] < busy_with[0] : busy_to[1] < busy_to[0];
        if (busy_to[k] > now_ && (!much || busy_with[k] > much)) return;
        busy_to[k] = now_ + snd.instruments[4 * what + 1] / SOUND_PICTURE * 3 / 4; busy_with[k] = (u8)much; voice = 14 + k;
    }
    if (far_ > 160) v = v * (260 - far_) / 100;
    dx = max_(-128, min_(128, dx));
    left = dx > 0 ? v * (160 - dx) / 160 : v; right = dx < 0 ? v * (160 + dx) / 160 : v;
    step_ = what == S_CHIME ? SOUND_STEP : what >= S_MOAN ? SOUND_STEP - 3600 + (s32)(rnd() & 8191) : SOUND_STEP - 1500 + (s32)(rnd() & 2047);     /* No two have the same voice */
    fx_on |= play(voice, what, (u32)step_, (u32)left << 16 | (u32)right);
}
static s32  lab_shot(s32 x, s32 y, s32 harm);              /* charon_lab.h: the boss of the road */
static void lab_bar(void);
static s32  works_shot(s32 x, s32 y, s32 harm);            /* charon_works.h: the machines of level 3 */
static void works_bar(void);
static void works_begin(void);
static void works_ends(void);
static void works_back(void);
static void shift(void);
static u32  works_demo(u32 up, u32 down, u32 left, u32 right, u32 at_up);
static void lab_draw(void);
static s32  lab_alive(void);
static void lab_takes(s32 n, s32 x, s32 y);
static s32  lab_in(s32 x, s32 y, s32 r);
static s32  lab_help(s32 x, s32 y, s32 t, s32 *best);
static s32  lab_look(s32 x);
static s32  lab_y(void);
static u32  lab_past(u32 up, u32 down, u32 left, u32 right);
static u32  lab_demo(u32 up, u32 down, u32 left, u32 right, u32 at_left, u32 at_right, u32 at_up, u32 at_down);
#define BLAST_LASTS     24                          /* Pictures that an explosion's light and its wave through the picture last */
static fx_t *puff(u32 image, u32 frames, u32 ticks, s32 x, s32 y, s32 vx, s32 vy, u32 light, u32 back)
{
    fx_t *f = &fx[fxs++ % FXS];
    f->on = 1; f->image = (u16)image; f->frames = (u8)frames; f->ticks = (u8)ticks; f->x = x; f->y = y; f->vx = vx; f->vy = vy; f->light = (u8)light; f->back = (u8)back; f->t = 0; f->at = 0; f->spin = 0;
    return f;
}
static void spins(fx_t *f, s32 i) { f->at = (u8)(i * 75); f->spin = (signed char)(i & 1 ? 5 + i : -5 - i); }        /* The i-th of some: each in its own way */
static void dust(s32 x, s32 y, s32 n, u32 image, s32 v)
{
    s32 i;
    for (i = 0; i < n; i++) { s32 a = (i * 256 + below(150)) / n; puff(image, 5, 5, x, y, mul(v, co(a)), mul(v, si(a)) * 7 / 10, 0, n == 1); }
}
static void stain(u32 image, s32 x, s32 y) { mark_t *m = &mark[marks++ % MARKS]; m->image = (u16)image; m->x = x; m->y = y; }
static void spark(s32 x, s32 y, u32 bits)
{
    s32 i;
    puff(E_HIT, 3, 3, x, y, 0, 0, 1, 0);
    for (i = 0; i < 4; i++) { s32 a = below(256), v = between(F(.4), F(1.3)); puff(bits, 3, 5, x, y, mul(v, co(a)), mul(v, si(a)) + F(.3), 0, 0); }
}
static void says(u32 image, s32 x, s32 y)
{
    s32 i, old = 0;
    for (i = 0; i < (s32)N(label); i++) if (label[i].t > label[old].t) old = i;
    label[old].image = (u16)image; label[old].x = x; label[old].y = y; label[old].t = 0;
}
static void title(u32 image) { g.title = image; g.title_t = 0; }

/* ---- The building ---- */
#define BITS(n)         0x80000000u >> (n), 0x40000000u >> (n), 0x20000000u >> (n), 0x10000000u >> (n)
static const u32 BIT[32] = { BITS(0), BITS(4), BITS(8), BITS(12), BITS(16), BITS(20), BITS(24), BITS(28) };     /* The SH-2 shifts by a variable slowly */
static s32 bit(const u32 *m, s32 words, s32 x, s32 y) { return (m[y * words + (x >> 5)] & BIT[x & 31]) != 0; }
static s32 wall(const u32 *m, s32 x, s32 y)
{
    x >>= 17; y >>= 17;
    return x < 0 || y < 0 || x >= GRID_W * 3 || y >= MAP_H || bit(m, MAP_W, x, y);
}
static s32 blocked(s32 i, s32 j) { return i < 0 || j < 0 || i >= GRID_W || j >= GRID_H || bit(GRID, GRID_WORDS, i, j); }
static s32 sees(s32 x0, s32 y0, s32 x1, s32 y1)     /* Whether there is no wall between */
{
    s32 n = (max_(abs_(x1 - x0), abs_(y1 - y0)) >> 18) + 1, dx = (x1 - x0) / n, dy = (y1 - y0) / n;
    for (; n >= 0; n--, x0 += dx, y0 += dy) if (wall(SIGHT, x0, y0)) return 0;
    return 1;
}
static s32 cell(s32 v) { return (s32)((u32)(v >> 17) * 21846u >> 16); }        /* v / 6 */
static s32 clear_way(s32 x0, s32 y0, s32 x1, s32 y1)        /* Nor furniture */
{
    s32 n = (max_(abs_(x1 - x0), abs_(y1 - y0)) >> 18) + 1, dx = (x1 - x0) / n, dy = (y1 - y0) / n;
    for (; n >= 0; n--, x0 += dx, y0 += dy) if (blocked(cell(x0), cell(y0))) return 0;
    return 1;
}
static void carve(const door_t *d, s32 shut)
{
    s32 x, y;
    for (y = d->y0 / 2; y < (d->y0 + 12) / 2; y++) for (x = d->x0 / 2; x < d->x1 / 2; x++) {
        u32 b = 1u << (31 - (x & 31)), at = (u32)(y * MAP_W + (x >> 5));
        if (shut) { SIGHT[at] |= b; WALK[at] |= b; } else { SIGHT[at] &= ~b; WALK[at] &= ~b; }
    }
}
static s32 room_at(s32 x, s32 y)
{
    s32 i;
    x >>= 16; y >>= 16;
    for (i = 0; i < ROOM_N; i++) if (x >= ROOM[i].x0 && x < ROOM[i].x1 && y >= ROOM[i].y0 && y < ROOM[i].y1) return i;
    return -1;
}
static s32 beamed(s32 x, s32 y)                     /* Whether the X-ray shows the bones of who is there */
{
    const room_t *r = &ROOM[R_XRAY];
    return g.beam && g.beam <= BEAM_ON && x > r->x0 << 16 && x < r->x1 << 16 && y > r->y0 << 16 && y < r->y1 << 16;
}
/* Out of the walls, and round crates; between a crate and a wall he stops */
static void keep(s32 *x, s32 *y, s32 r)
{
    static const signed char side[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
    s32 i, k;
    for (i = 0; i < GOODS_N; i++) {
        s32 dx = *x - (crate[i].x << 16), dy = *y - (crate[i].y << 16), d;
        if (crate[i].hp <= 0 || abs_(dx) > F(20) || abs_(dy) > F(20)) continue;
        d = far(dx, dy + (dy >> 2)) + 256;
        if (d < F(12) + (r << 16)) { s32 a = angle(dx, dy), by = (F(12) + (r << 16) - d) >> 1; *x += mul(co(a), by) - (si(a) >> 1); *y += mul(si(a), by) + (co(a) >> 1); }
    }
    for (i = 0; i < 4; i++) for (k = 0; k < 4; k++) {
        if (!wall(WALK, *x + side[i][0] * (r << 16), *y + side[i][1] * r * F(.6))) break;
        *x -= side[i][0] * F(.6); *y -= side[i][1] * F(.6);
    }
}

/* The way to him, for all: from his place outwards, cell by cell, each with the direction back. A few cells a picture
   into one field, while the other is in use. */
#define FIELD_H         75
static u32 field[2][(FIELD_H * GRID_W + 3) / 4];
static u16 queue[1024];
static const s16 STEP_BY[5] = { 0, 1, -1, GRID_W, -GRID_W };
static void field_begin(void)
{
    s32 i, x = cell(g.x), y;
    g.field_floor = (g.y >> 16) / FLOOR; g.field_y = g.field_floor * FLOOR / 6;
    y = cell(g.y) - g.field_y;
    for (i = 0; i < (s32)N(field[0]); i++) field[g.field_new][i] = 0;
    g.head = 0; g.tail = 1; queue[0] = (u16)(y * GRID_W + x); ((u8 *)field[g.field_new])[queue[0]] = 5;
}
static void field_more(s32 cells)
{
    u8 *f = (u8 *)field[g.field_new];
    for (; cells && g.head != g.tail; cells--) {
        s32 at = queue[g.head++ & 1023], y = at / GRID_W, x = at - y * GRID_W, k;
        for (k = 1; k < 5; k++) {
            s32 to = at + STEP_BY[k];
            if (to < 0 || to >= FIELD_H * GRID_W || f[to] || (k == 1 && x == GRID_W - 1) || (k == 2 && !x)) continue;
            if (blocked(k < 3 ? x + STEP_BY[k] : x, g.field_y + (k == 3 ? y + 1 : k == 4 ? y - 1 : y))) continue;
            f[to] = (u8)(k == 1 ? 2 : k == 2 ? 1 : k == 3 ? 4 : 3);
            queue[g.tail++ & 1023] = (u16)to;
        }
    }
    if (g.head == g.tail) { g.field_new ^= 1; field_begin(); }
}
static s32 field_at(s32 x, s32 y)                   /* The nearest cell from where he can be reached, or -1 */
{
    const u8 *f = (const u8 *)field[g.field_new ^ 1];
    s32 i = cell(x), j = cell(y) - g.field_y, r, u, v;
    for (r = 0; r < 4; r++) for (v = -r; v <= r; v++) for (u = -r; u <= r; u++) {
        s32 a = i + u, b = j + v;
        if ((abs_(u) == r || abs_(v) == r) && a >= 0 && b >= 0 && a < GRID_W && b < FIELD_H && f[b * GRID_W + a]) return b * GRID_W + a;
    }
    return -1;
}
static s32 cell_x(s32 at) { return ((at % GRID_W) * 6 + 3) << 16; }
static s32 cell_y(s32 at) { return ((at / GRID_W + g.field_y) * 6 + 3) << 16; }
static void path(s32 x, s32 y, s32 *to_x, s32 *to_y)
{
    const u8 *f = (const u8 *)field[g.field_new ^ 1];
    s32 at = field_at(x, y), k;
    *to_x = g.x; *to_y = g.y;
    if (at < 0) return;
    *to_x = cell_x(at); *to_y = cell_y(at);
    for (k = 0; k < 12 && f[at] < 5; k++) {
        at += STEP_BY[f[at]];
        if (k > 1 && (k & 1) && !clear_way(x, y, cell_x(at), cell_y(at))) break;
        *to_x = cell_x(at); *to_y = cell_y(at);
    }
}

/* ---- Points, hits and what goes off ---- */
static s32 times(void) { return min_(5, 1 + g.kills / 3); }
static void earn(s32 points, s32 x, s32 y, s32 kill)
{
    s32 n, i;
    if (g.busy_by) return;                          /* Not his doing */
    if (kill) { g.kills++; g.chain = 150; if (++g.sold % SELLS == 5) says(W_DOCTOR, g.x, g.y - F(46)); }
    n = points * times(); g.score += (u32)n;
    for (i = 0; i < POINTS_N; i++) if (POINTS[i] == n) says((u32)(W_POINTS + i), x, y);
}
static u32 watch;                                   /* The game plays itself from its beginning to its end, for who wants to see it */
static void hurt_him(s32 by, s32 what)              /* what: 0 a bullet, 1 a needle, 2 all else */
{
    s32 i, coat = (g.health + 3) / 4;
    if (g.safe > 0 || g.mode != PLAYS) return;
    g.safe = 45; g.lit = 4;
    if (g.armour) { g.armour = 0; says(W_ARMOUR, g.x, g.y - F(44)); return; }
    g.hits[what]++; heard(S_OUCH, g.x, g.y); g.kills = g.chain = 0; g.health -= by; g.shake = max_(g.shake, F(2));
    spark(g.x, g.y - F(18), E_BLOOD);
    if (g.health <= 0 && watch) g.health = 1;
    if (g.health <= 0) { g.health = 0; g.mode = FALLS; g.since = g.t; g.phase = 0; g.shake = F(5); return; }
    if (g.dressed && (g.health + 3) / 4 != coat) for (i = 0; i < 9; i++) spins(puff(E_RAG, 1, 24, g.x, g.y - F(20), co(i * 28) * 3 / 2, si(i * 28), 0, 0), i);
}
static drop_t *leave(s32 what, s32 x, s32 y)
{
    drop_t *d = 0; s32 i, a;
    for (i = 0; i < (s32)N(drop); i++) { if (!drop[i].on) { d = &drop[i]; break; } if (!drop[i].stays && (!d || drop[i].t > d->t)) d = &drop[i]; }
    d->on = 1; d->stays = 0; d->what = (u8)what; d->t = 0; d->x = d->x0 = d->x1 = x; d->y = d->y0 = d->y1 = y;
    for (i = 0; i < 12; i++) {
        s32 r = between(F(18), F(34)), u, v;
        a = below(256); u = x + mul(r, co(a)); v = y + mul(r, si(a)) * 7 / 10;
        if (!blocked(cell(u), cell(v)) && sees(x, y, u, v)) { d->x1 = u; d->y1 = v; break; }
    }
    return d;
}
static void burst(s32 x, s32 y, s32 big);
static void hurt(foe_t *a, s32 n, s32 x, s32 y)
{
    const kind_t *k = &KIND[a->kind];
    s32 d = angle(a->x - x, a->y - y), v = a->kind == BRUTE ? F(.25) : F(1.5);
    const s32 iced = ICED(a) && a->kind != BRUTE;
    if (a->act == DIE) return;
    if (iced) n = a->hp;
    a->hp -= (s16)n; a->lit = 2; a->px = mul(v, co(d)); a->py = mul(v, si(d));
    if (a->pop) ;                                   /* His head swells: that is heard */
    else if (a->hp <= 0) heard((u32)(a->kind == NURSE ? S_CRY : a->kind == RAT ? S_SQUEAK : a->kind == HOUND ? S_YELP : a->kind == BRUTE ? S_ROAR : S_CRY2), a->x, a->y);
    else if (below(a->kind == BRUTE ? 9 : 3) == 0) heard((u32)(a->kind == HOUND ? S_YELP : a->kind == BRUTE ? S_ROAR : S_HURT), a->x, a->y);
    if (a->hp > 0) return;
    if (a->kind != BYSTANDER) earn(k->points, a->x, a->y - (a->kind == BRUTE ? F(56) : F(40)), 1);
    else if (!g.busy_by) { g.witness++; g.kills = g.chain = 0; says(W_OOPS, a->x, a->y - F(40)); }       /* His doing: it goes on the bill */
    a->act = DIE; a->c = 0; a->vx = a->vy = 0; a->turn = (u8)way(x - a->x, y - a->y); a->fire = 0;
    if (iced) {                                     /* In pieces */
        for (d = 0; d < 14; d++) { s32 t = d * 18 + below(18), u = between(F(.5), F(2.2)); puff(E_ICE, 3, 9, a->x, a->y - F(6 + d % 5 * 5), mul(u, co(t)), mul(u, si(t)), 0, 0); }
        heard(S_CLANK, a->x, a->y); a->on = 0;
    }
    if (a->kind == BRUTE) { leave(ROCKET, a->x, a->y); if (a->look == L_DIRECTOR && !g.dressed) leave(SUIT_, a->x, a->y)->stays = 1; g.beaten |= a->look == L_DIRECTOR ? 2 : 1; if (g.beaten == 3) title(B_OUT); }
    else if (a->kind == AGENT && rnd() & 1) leave(SCATTER, a->x, a->y);
    else if (a->kind == SOLDIER) { d = below(9); if (d < 2) leave(REPEATER, a->x, a->y); else if (d == 2) leave(ROCKET, a->x, a->y); else if (d == 3) leave(ARMOUR, a->x, a->y); }
    else if (a->kind == SCRAPPER && below(3) == 0) leave(SCATTER, a->x, a->y);
    else if (a->kind == HAZMAT && below(3) == 0) leave(REPEATER, a->x, a->y);
    else if (a->kind == DOCTOR) { d = below(10); if (d < 3) leave(PUMP, a->x, a->y); else if (d == 3) leave(ARMOUR, a->x, a->y); }
}
/* The Second Opinion: he is done for, but first his head swells; when it bursts, so do those beside him */
static void inflate(foe_t *a, s32 x, s32 y)
{
    if (a->act == DIE) return;
    a->pop = 1; hurt(a, a->hp, x, y); a->turn = 4; a->px = a->py = 0; heard(S_SWELL, a->x, a->y);
}
static void pop(foe_t *a)
{
    s32 i, y = a->y - F(34), many = g.t - g.popped > 20;       /* Of a whole row at once, each makes less of it */
    g.popped = g.t; g.shake = max_(g.shake, F(3)); says(W_POP, a->x, a->y - F(52)); heard(S_POP, a->x, a->y);
    dust(a->x, y, many ? 9 : 3, E_DUST16, F(1.5));
    for (i = 0; i < (many ? 7 : 2); i++) spark(a->x + 15 * co(i * (many ? 37 : 128)), y + 13 * si(i * (many ? 37 : 128)), KIND[a->kind].side ? E_BLOOD : E_GOO);
    for (i = 0; i < (many ? 4 : 2); i++) { s32 u = between(F(-26), F(26)), v = between(F(-12), F(14)); stain((u32)((KIND[a->kind].side ? E_OIL : E_SPLAT) + i), a->x + u, a->y + v); }      /* One by one: in a call their order is the compiler's */
    a->pop = 0; a->headless = 1; g.heads++;
    for (i = 0; i < FOES; i++) { foe_t *b = &foe[i]; if (b->on && b->act != DIE && b->kind <= HAZMAT && far(b->x - a->x, (b->y - a->y) * 5 / 4) < F(46) && sees(a->x, a->y, b->x, b->y)) inflate(b, a->x, a->y); }
}
static void smash(crate_t *c, s32 n)
{
    s32 i, x = c->x << 16, y = c->y << 16;
    c->hp -= (s16)n;
    if (c->hp > 0) return;
    earn(c->kind == 2 ? 50 : 25, x, y - F(30), 0);
    if (c->kind == 2) { burst(x, y, 1); return; }
    for (i = 0; i < 9; i++) { s32 a = below(256), v = between(F(.6), F(1.9)); spins(puff(E_WOOD, 1, 26, x, y - F(12), mul(v, co(a)), mul(v, si(a)), 0, 0), i); }
    dust(x, y, 7, E_DUST16, F(1.2)); leave(c->kind ? LYSSA : LETHE, x, y);
}
/* An explosion throws things at whoever watches: they come nearer and turn, and hit the glass, stick and slide down, or fly past */
static void fling(s32 x, s32 y, s32 n)
{
    s32 i, k = 0;
    x = mul(x - view_x, g.z); y = mul(y - view_y, g.z);
    if (abs_(x) > F(170) || abs_(y) > F(130)) return;
    g.thrown = (s32)g.t;
    for (i = 0; i < (s32)N(flung) && k < n; i++) {
        flung_t *f = &flung[i];
        if (f->on) continue;
        f->on = 1; f->t = (s16)(-7 * k++); f->x0 = x + F(160); f->y0 = y + F(106); f->kind = (u8)below(FLUNG_KINDS); f->at = (u8)below(8); f->back = rnd() & 1; f->size = (u8)(below(5) < 3 ? below(3) : 3);
        if (f->size < 3) { f->x1 = between(F(50), F(270)); f->y1 = between(F(45), F(150)); }
        else { s32 far_ = between(F(230), F(300)); f->x1 = F(160) + (rnd() & 1 ? far_ : -far_); f->y1 = between(F(-60), F(260)); }
    }
}
static void flies(flung_t *f)
{
    if (++f->t == FLUNG_COMES && f->size < 3) { g.shake = max_(g.shake, F(5)); heard(S_CLANK, g.cx + f->x1 - F(160), g.cy); }
    if (f->t >= (f->size < 3 ? FLUNG_COMES + 110 : FLUNG_COMES)) f->on = 0;
}
static void burst(s32 x, s32 y, s32 big)
{
    s32 i;
    if ((s32)g.t - g.thrown > (big ? 24 : 60)) fling(x, y, big ? 4 : 2);
    heard(S_BLAST, x, y);
    for (i = 0; i < (big ? 5 : 1); i++) { fx_t *f = puff(i ? E_BOOM2 : E_BOOM, 6, 5, x + (i ? co(i * 98) * 20 : 0), y - F(12) + (i ? si(i * 98) * 14 : 0), 0, F(-.15), 0, 0); f->t = (s16)(-4 * i); }
    puff(E_GLOW, 1, BLAST_LASTS, x, y, 0, 0, 1, 1);
    for (i = 0; i < (big ? 12 : 7); i++) { s32 a = below(256), v = between(F(1), F(2.8)); puff(E_SPARK, 4, 7, x, y - F(10), mul(v, co(a)), mul(v, si(a)) - F(.4), 1, 0); }
    dust(x, y, 8, E_DUST26, F(2)); stain(E_SCORCH, x, y); g.shake = big ? F(7) : F(4);
    for (i = 0; i < FOES; i++) {
        foe_t *a = &foe[i]; s32 d;
        if (!a->on || a->act == DIE || (d = far(a->x - x, (a->y - y) * 5 / 4)) > F(72) || !sees(x, y, a->x, a->y)) continue;
        hurt(a, big || d < F(34) ? (a->kind == BRUTE ? 18 : 60) : 1, x, y);
    }
    if (big && far(g.x - x, (g.y - y) * 5 / 4) < F(44) && sees(x, y, g.x, g.y)) hurt_him(4, 2);
    if (big && lab_in(x, y, F(34))) lab_takes(18, x, y);
    for (i = 0; i < GOODS_N; i++) if (crate[i].hp > 0 && far((crate[i].x << 16) - x, (crate[i].y << 16) - y) < F(40)) { crate[i].hp = 1; if (big) smash(&crate[i], 1); }
}

/* ---- Who comes ---- */
static s32 newest;                                  /* Where in foe the last one is */
static void come(s32 who, s32 x, s32 y)
{
    static const struct { char c; u8 kind, look, looks, dye; } WHO[] = { { 'n', NURSE, L_NURSE, 4, 0 }, { 'd', DOCTOR, L_DOCTOR, 2, 0 }, { 'i', INMATE, L_INMATE, 3, 0 }, { 'c', COOK, L_COOK, 2, 0 }, { 'a', AGENT, L_AGENT, 3, 0 }, { 'b', SUIT, L_SUIT, 3, 0 },
        { 'l', HAZMAT, L_LETHE, 1, 0 }, { 'y', HAZMAT, L_LYSSA, 1, 0 }, { 'e', HAZMAT, L_ATE, 1, 0 }, { 'k', HAZMAT, L_KER, 1, 0 }, { 'r', HAZMAT, L_ARA, 1, 0 }, { 't', HOUND, L_PET, 1, 0 }, { 'h', HOUND, L_HOUND, 1, 0 }, { 'v', RAT, L_RAT, 1, 0 }, { 'S', BRUTE, L_SURGEON, 1, 0 }, { 'D', BRUTE, L_DIRECTOR, 1, 0 },
        { 'm', SOLDIER, L_SOLDIER, 2, 0 }, { 's', SCRAPPER, L_SCRAPPER, 1, 0 }, { 'f', BURNER, L_BURNER, 1, 0 }, { 'g', GHOUL, L_GHOUL, 1, 0 }, { 'p', BYSTANDER, L_BYSTANDER, 2, 0 }, { 'w', BYSTANDER, L_BYSTANDER, 2, 0 } };      /* w: is on fire */
    s32 i, k, old = -1;
    for (i = 0; i < FOES; i++) { if (!foe[i].on) { old = i; break; } if (foe[i].down && (old < 0 || foe[i].gone > foe[old].gone)) old = i; }
    if (old < 0) return;
    k = 0;
    while (WHO[k].c != who) k++;
    {
        foe_t *a = &foe[old];
        a->x = x; a->y = y; a->vx = a->vy = a->px = a->py = a->seen = 0; a->c = below(12) << 16; a->kind = WHO[k].kind; a->look = (u8)(WHO[k].look + below(WHO[k].looks));
        a->hp = KIND[a->kind].hp; a->gone = a->turned = a->lit = 0; a->rest = (s16)(20 + below(40)); a->act = RUN; a->turn = 4; a->down = a->sees = a->pop = a->headless = 0; a->dye = WHO[k].dye; a->fire = who == 'w'; a->face = 128; a->silly = below(5) == 0; a->led = 0; a->lx = a->ly = 0; a->on = 1; newest = old;
        if (who == 'y') { come('t', blocked(cell(x + F(22)), cell(y)) ? x : x + F(22), y); if (newest != old) foe[newest].led = (u8)(old + 1); newest = old; }      /* Whom he walks */
    }
}
static s32 alive(void) { s32 i, n = 0; for (i = 0; i < FOES; i++) n += foe[i].on && foe[i].act != DIE && foe[i].kind != BYSTANDER; return n; }
static void fill(s32 r)                             /* Those who wait in room r */
{
    const char *w = ROOM[r].waits; s32 k;
    for (; *w; w++) for (k = 0; k < 30; k++) {
        s32 x = (ROOM[r].x0 + 12 + below(ROOM[r].x1 - ROOM[r].x0 - 24)) << 16, y = (ROOM[r].y0 + 16 + below(ROOM[r].y1 - ROOM[r].y0 - 24)) << 16;
        if (blocked(cell(x), cell(y)) || far(x - g.x, y - g.y) < F(70)) continue;
        come(*w, x, y);
        if (*w == 'S') title(B_SURGEON);
        if (*w == 'D') title(B_DIRECTOR);
        break;
    }
}
static void light(s32 r)
{
    if (r < 0 || LIT(r)) return;
    g.lit_rooms[r >> 5] |= 1u << (r & 31);
    fill(r);
    if (r == R_ONE || r == R_TWO_ || r == R_SOUP || r == R_THRONE || r == R_SHOWERS) heard(S_FLUSH, (ROOM[r].x0 + ROOM[r].x1) << 15, ROOM[r].y0 << 16);
    if (r == R_PHARMACY) leave(PUMP, F(606), F(124))->stays = 1;
}
static void more(void)                              /* In the corridors it doesn't stay quiet for long */
{
    static const u8 hall[4] = { R_CORRIDOR, R_HALL, R_HALL2, R_HALL3 }; static const char who[4][5] = { "nnid", "iiii", "nndc", "nabd" };
    s32 f = (g.y >> 16) / FLOOR, k, r = hall[f];
    if (f == 0 && g.x > F(700)) return;             /* He is in the reception: nobody gets there from here */
    if (g.t % 420 || !LIT(r) || alive() > (f == 1 ? 1 : 4)) return;       /* In the dark one is enough */
    for (k = 0; k < 40; k++) {
        s32 x = (ROOM[r].x0 + 12 + below(ROOM[r].x1 - ROOM[r].x0 - 24)) << 16, y = (ROOM[r].y0 + 20 + below(50)) << 16;
        if (!blocked(cell(x), cell(y)) && abs_(x - g.cx) > F(180)) { come(who[f][below(4)], x, y); if (k & 1) return; }
    }
}

/* ---- Him ---- */
static const s16 HAND[8][2] = { { 4, -14 }, { 15, -7 }, { 18, 3 }, { 10, 12 }, { -4, 14 }, { -15, 7 }, { -18, -3 }, { -10, -12 } };       /* Where his gun ends, by direction */
static const s16 HIS_HAND[8][2] = { { -5, -23 }, { 14, -20 }, { 25, -7 }, { 21, 8 }, { 4, 16 }, { -15, 14 }, { -25, 1 }, { -21, -15 } };   /* And his own, measured in his pictures */
static void fire(void)
{
    s32 x = g.x + U(HIS_HAND[g.aim][0]), y = g.y + U(HIS_HAND[g.aim][1]) - 26 * UP, i, k, t, best = F(260), w = GUN[g.arm].far;
    static const signed char fan[5] = { 0, -9, 9, -5, 5 };
    t = angle(si(g.aim * 32), -mul(co(g.aim * 32), SI));
    for (i = 0, k = t; i < FOES; i++) {             /* A little help: to the nearest one who is about there */
        foe_t *a = &foe[i]; s32 dx, dy, d, b;
        if (!a->on || a->act == DIE || !a->sees) continue;
        dx = a->x + 6 * a->vx - x; dy = a->y + 6 * a->vy - U(a->kind == BRUTE ? 24 : a->kind == HOUND ? 8 : a->kind == RAT ? 5 : 15) - y; d = far(dx, dy); b = angle(dx, dy);
        if (d < best && abs_((s32)(signed char)(b - t)) < 20) { best = d; k = b; }
    }
    i = lab_help(x, y, t, &best); if (i >= 0) k = i;
    for (i = 0, best = F(25); i < FOES; i++) {      /* Nearer than the barrel is long: from his body, or it would begin behind them */
        const foe_t *a = &foe[i]; s32 dx = a->x - g.x, dy = a->y - g.y, d = far(dx, dy), b = angle(dx, dy);
        if (a->on && a->act != DIE && a->sees && d < best && abs_((s32)(signed char)(b - t)) < 40) { best = d; k = b; x = g.x; y = g.y - F(15); }
    }
    for (i = 0; i < (g.arm == SCATTER ? 5 : 1); i++) {
        shot_t *s = 0; s32 j, a = k + fan[i] + (g.arm == REPEATER ? below(7) - 3 : below(3) - 1);
        if (g.lyssa > 0) a += below(19) - 9;
        for (j = 0; j < (s32)N(shot); j++) if (!shot[j].on) { s = &shot[j]; break; }
        if (!s) break;
        s->on = 1; s->side = 0; s->gun = (u8)g.arm; s->harm = (u8)(GUN[g.arm].harm << (g.lyssa > 0)); s->x = x; s->y = y; s->vx = mul(GUN[g.arm].v, co(a)); s->vy = mul(GUN[g.arm].v, si(a)); s->left = (s16)(g.arm == ROCKET ? 90 : g.arm == PUMP ? AIR_LASTS : w * 5 / 26); s->turn = (u8)a;
    }
    heard((u32)(g.arm == RIFLE ? S_RIFLE : g.arm == SCATTER ? S_SCATTER : g.arm == REPEATER ? S_REPEATER : g.arm == PUMP ? S_PFFT : S_ROCKET), g.x, g.y);
    if (g.arm != PUMP) puff((u32)(E_FLASH + 2 * ((((k + 8) >> 4) + 4) & 15)), 2, 2, x + 6 * co(k), y + 6 * si(k), 0, 0, 1, 0);
    if (g.arm != PUMP) puff(E_GLOW, 1, 4, x, g.y, 0, 0, 1, 1);
    g.gun = GUN[g.arm].every >> (g.lyssa > 0); g.recoil = 0;
    if (g.ammo && !--g.ammo) g.arm = RIFLE;
}
static s32 of_pad(u32 up, u32 down, u32 left, u32 right)       /* -1 or a direction */
{
    static const signed char d[9] = { 7, 0, 1, 6, -1, 2, 5, 4, 3 };
    s32 x = (g.pad & right ? 1 : 0) - (g.pad & left ? 1 : 0), y = (g.pad & down ? 1 : 0) - (g.pad & up ? 1 : 0);
    return d[3 * (y + 1) + x + 1];
}
static void ask(s32 idle)                           /* "Ask your doctor", to whoever is watching */
{
    s32 i;
    for (i = 0; idle && i < FOES; i++) if (foe[i].on && foe[i].act != DIE && far(foe[i].x - g.x, foe[i].y - g.y) < F(200)) idle = 0;
    if (!idle || ++g.asks >= ASKS_AFTER + ASK_LASTS) g.asks = 0;
    if (g.asks == ASKS_AFTER + ASK_SAYS) says(W_DOCTOR, g.x, g.y - F(46));
}
/* ---- The dark basement, where the game begins. In front of the old room's door is an empty bed, and it has wheels ---- */
enum { BED_Y = 624, BED_AT = 362, BED_WIDE = 14, BED_LONG = 30, BED_LEFT = 323, BED_RIGHT = 425 };      /* Half as wide as it is; how much floor it takes, up from BED_Y; and from where to where it rolls */
static s32 rolls, rolling;                          /* Where its middle is; and how fast it goes on by itself, until it is out of the way */
#define IN_THE_DARK     ((g.y >> 16) / FLOOR == 1)
#define BED_IN_THE_WAY  (abs_(rolls - F(BED_AT)) < F(26))
static void push_bed(s32 x0, s32 y0)                /* Whoever walks against it rolls it: to where he walks, and from behind to the side he isn't on */
{
    s32 dx, by = 0, was;
    if (!IN_THE_DARK) return;
    if (!BED_IN_THE_WAY) rolling -= rolling >> 4;
    rolls = max_(F(BED_LEFT), min_(F(BED_RIGHT), rolls + rolling)); dx = g.x - rolls; was = rolls;
    if (abs_(dx) >= F(BED_WIDE + 7) || g.y <= F(BED_Y - BED_LONG - 7) || g.y >= F(BED_Y + 5)) return;
    if (abs_(x0 - rolls) >= F(BED_WIDE + 6)) { if (g.vx && (g.vx > 0) == (dx < 0)) by = g.vx > 0 ? F(.7) : -F(.7); }
    else if (g.vy > 0) by = dx < 0 ? F(.7) : -F(.7);
    if (by) { rolling = by; rolls = max_(F(BED_LEFT), min_(F(BED_RIGHT), rolls + by)); }
    if (rolls != was && g.t % 24 == 0) heard(S_CLANK, rolls, g.y);
    if (abs_(x0 - was) >= F(BED_WIDE + 6)) g.x = dx < 0 ? min_(g.x, rolls - F(BED_WIDE + 7)) : max_(g.x, rolls + F(BED_WIDE + 7)); else g.y = y0 < F(BED_Y - 12) ? F(BED_Y - BED_LONG - 7) : y0;
    if (wall(WALK, g.x, g.y)) { g.x = x0; g.y = y0; }
}
static void walk_him(void)
{
    s32 want, i, v = g.lethe > 0 ? F(.95) : F(1.4), stride = g.lethe > 0 ? F(.3) : F(.442), x0 = g.x, y0 = g.y;
    g.go = of_pad(PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT); want = of_pad(PAD_X, PAD_B, PAD_Y, PAD_A);
    if (g.thaw > 0) g.thaw--;
    if (g.frozen > 0) { g.go = want = -1; if (!--g.frozen) { heard(S_CLANK, g.x, g.y); for (i = 0; i < 8; i++) puff(E_ICE, 3, 8, g.x, g.y - F(4 + i * 4), mul(F(1.4), co(i * 32)), mul(F(1.4), si(i * 32)), 0, 0); } }
    if (g.drowsy > 0) { g.drowsy--; i = si((s32)g.t * 3); if (g.go >= 0 && abs_(i) > F(.4)) g.go = (g.go + (i > 0 ? 1 : -1)) & 7; }      /* His feet go where they like */
    if (g.afire > 0) { g.afire--; if (g.t % 4 == 0) puff(E_FLAME, FLAMES, 4, g.x + between(F(-7), F(7)), g.y - F(4) - U(below(36)), 0, F(-.5), 1, 0); if (g.afire == 66 || g.afire == 12) hurt_him(1, 2); }
    g.vx = g.vy = 0;
    if (g.go >= 0) { g.vx = mul(v, si(g.go * 32)); g.vy = -mul(mul(v, SI), co(g.go * 32)); }
    g.x += g.vx; g.y += g.vy; keep(&g.x, &g.y, 7);
    if (wall(WALK, g.x, g.y) && !wall(WALK, x0, y0)) { g.x = x0; g.y = y0; }
    push_bed(x0, y0);
    g.safe--; g.lit--; g.gun--; g.recoil++; g.turned--; g.lethe--; g.lyssa--; g.stairs--;
    i = want;
    if (want < 0) want = g.go >= 0 && g.recoil > 20 ? g.go : g.aim;
    if (want != g.aim && g.turned <= 0) { g.aim = turn_to(g.aim, want); g.turned = i >= 0 ? 1 : 3; }
    if (i >= 0 && g.gun <= 0 && i == g.aim) fire();
    g.back = g.go >= 0 && ((g.go - g.aim) & 7) >= 3 && ((g.go - g.aim) & 7) <= 5;
    if (g.go >= 0) {
        s32 old = g.phase;
        g.phase += g.back ? -stride : stride; if (g.phase < 0) g.phase += F(12); if (g.phase >= F(12)) g.phase -= F(12);
        g.stand = 0; if ((old >= F(6)) != (g.phase >= F(6))) dust(g.x, g.y, 1, E_DUST12, F(.2));
    } else g.stand++;
    ask(g.go < 0 && of_pad(PAD_X, PAD_B, PAD_Y, PAD_A) < 0 && g.recoil > 20 && !g.ride && !g.lift);
    for (i = 0; i < (s32)N(drop); i++) {
        drop_t *d = &drop[i]; s32 f;
        if (!d->on) continue;
        d->t++; f = min_(d->t, 26);
        d->x = d->x0 + (d->x1 - d->x0) / 26 * f; d->y = d->y0 + (d->y1 - d->y0) / 26 * f;
        if (d->stays) { if (d->t > 600) d->t -= 64; } else if (d->t > 900) d->on = 0;
        if (d->t <= 26 || far(d->x - g.x, d->y - g.y) > F(15)) continue;
        d->on = 0; heard(S_TAKE, g.x, g.y); puff(E_RING, 3, 4, g.x, g.y, 0, 0, 1, 1);
        if (d->what <= PUMP) { g.arm = d->what; g.ammo = GUN[d->what].shots; says((u32)(W_SCATTER + d->what - SCATTER), g.x, g.y - F(46)); }
        else if (d->what == KER) { g.ker = 1; g.safe = 999; g.title = 0; says(W_KER, g.x, g.y - F(46)); }
        else if (d->what == SUIT_) { g.dressed = 1; g.health = HEALTH; says(W_SUIT, g.x, g.y - F(46)); }
        else if (d->what == ARMOUR) { g.armour = 1; says(W_ARMOUR, g.x, g.y - F(46)); }
        else if (d->what == LETHE) { g.lethes++; g.lethe = LETHE_LASTS; g.health = min_(HEALTH, g.health + LETHE_HEALS); title(B_SLOW); says(W_LETHE, g.x, g.y - F(46)); }
        else { g.effects++; g.lyssa = LYSSA_LASTS; title(B_SHAKY); says(W_LYSSA, g.x, g.y - F(46)); }
    }
}
/* Lifts only go up, and stairs only go down. The lift at the top and the stairs at the bottom are out of order */
static const signed char ABOVE[4] = { 2, 0, -1, -1 }, BELOW[4] = { 1, -1, 0, -1 };    /* Of the first floor, the basement, the second and the third, which is in the other building: its stairs end in the reception */
static void span_begin(s32 back);                   /* charon_walkway.h */
static void not_yet(u32 why) { if (g.t - g.told > 150) { g.told = g.t; heard(S_BUZZ, g.x, g.y); title(why); } }
static void change_floor(s32 to)
{
    static const u16 name[4] = { B_ONE, B_DOWN, B_TWO, B_THREE };
    s32 f = (g.y >> 16) / FLOOR, i;
    g.y += (to - f) * F(FLOOR); g.cy += (to - f) * F(FLOOR); g.came = 1; g.lift = 0; g.stairs = 60; g.kills = g.chain = 0; title(name[to]);
    for (i = 0; i < FOES; i++) { if (foe[i].act == DIE) foe[i].on = 0; foe[i].sees = 0; foe[i].seen = 0; }       /* Nobody sees him from another floor: the camera would look for them */
    for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
    field_begin();
}
static void stairs(void)
{
    s32 f = (g.y >> 16) / FLOOR, y = (g.y >> 16) - f * FLOOR, x = g.x >> 16;
    if (g.came) {                                   /* First away from what brought him, so that it doesn't take him on at once */
        if (x > 440 ? y < 140 : y < 200) return;
        g.came = 0; if (f == 2 && x < 440) { heard(S_CLANK, g.x, g.y); says(W_NOPE, g.x, g.y - F(46)); }
    }
    if (g.stairs > 0) return;
    if (x >= 452 && x <= 520 && y < (BELOW[f] < 0 ? 104 : 97)) {
        if (f == 3 && !(g.beaten & 2)) not_yet(B_SIGN);
        else if (f == 3) not_yet(B_BACKTO);
        else if (f == 2 && g.beaten == 3) { change_floor(0); g.came = 0; g.x = g.cx = F(LOBBY_X); g.y = g.cy = F(96); g.aim = 4; title(B_LOBBY); field_begin(); }
        else if (BELOW[f] >= 0) { change_floor(BELOW[f]); g.y += F(26); }
        else if (g.t - g.told > 150) { g.told = g.t; says(W_NOPE, g.x, g.y - F(46)); }
    } else if (f == 2 && abs_(x - BRIDGE_DOOR_X) < 15 && y < 206 && g.go >= 0 && (g.go < 2 || g.go > 6)) {
        if (g.beaten == 1) { span_begin(0); return; }
        if (!(g.beaten & 1)) not_yet(B_KEY); else if (g.t - g.told > 150) { g.told = g.t; says(W_NOPE, g.x, g.y - F(46)); }
    } else if (f == 3 && g.beaten == 3 && abs_(x - CAME_X) < 15 && y < 206 && g.go >= 0 && (g.go < 2 || g.go > 6)) { span_begin(1); return;
    } else if (f >= 2 && x > 252 && x < 292 && y >= 194 && y < 208 && g.go >= 0 && (g.go < 2 || g.go > 6) && g.t - g.told > 150) { g.told = g.t; heard(S_CLANK, g.x, g.y); says(W_ASIF, g.x, g.y - F(46)); }
    if (x >= 248 && x <= 296 && y >= 146 && y <= 172 && ABOVE[f] >= 0) {
        if (++g.lift < LIFT_WAITS) return;          /* The door shuts behind him first */
        door[LIFT_DOOR[f]] = 0; carve(&DOOR[LIFT_DOOR[f]], 1); g.lift = 0; g.ride = 1; g.lids = 256; title(B_RIDE);
    } else g.lift = 0;
}
#define RIDE_OF(f)      ((f) == 1 ? 0 : (f) == 0 ? 1 : 2)   /* From the basement, floor one, floor two */
#define RIDE_WALKS      (RIDE_THERE + 32)           /* The door is open: he goes in */
static void ride(void)                              /* Nobody else moves meanwhile. A button makes it faster */
{
    s32 was = g.ride;
    g.ride += g.ride > 30 && g.pad & (PAD_A | PAD_B | PAD_X | PAD_Y) ? 4 : 1;
    if (was < RIDE_THERE && g.ride >= RIDE_THERE) heard(S_DING, g.x, g.y);
    if (g.ride < RIDE_LASTS) return;
    g.ride = 0; g.out = 60; g.lids = 256; change_floor(ABOVE[(g.y >> 16) / FLOOR]); g.aim = 4;
}

/* ---- The others ---- */
static foe_t *leads(const foe_t *a)                 /* Whom he has on a leash */
{
    s32 i;
    for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].led == a - foe + 1 && foe[i].act != DIE) return &foe[i];
    return 0;
}
static s32 reach_of(const foe_t *a)
{
    if (a->kind == AGENT && !ARMED(a)) return 32;
    if (a->kind == HAZMAT) return a->look == L_KER ? 110 : a->look == L_LYSSA && leads(a) ? 128 : 30;
    return KIND[a->kind].reach;
}
static s32 pace_of(const foe_t *a)
{
    if (a->kind == HAZMAT) return a->look == L_ARA ? F(1.75) : a->look == L_ATE ? F(.58) : F(.7);
    return KIND[a->kind].v;
}
static s32 stared_at(const foe_t *a)                /* Whether he looks to where this one is */
{
    return a->sees && g.mode == PLAYS && abs_((signed char)(angle(a->x - g.x, a->y - g.y) - (g.aim * 32 - 64))) < 40;
}
static void strike(foe_t *a, foe_t *prey, s32 harm)
{
    s32 open_ = g.safe <= 0 && g.mode == PLAYS;
    if (a->look == L_LYSSA && leads(a)) { foe_t *b = leads(a); b->led = 0; b->rest = 0; heard(S_GROWL, a->x, a->y); return; }      /* He lets go */
    if (prey) { g.busy_by = 1; hurt(prey, a->led == WILD ? 3 : a->kind == HAZMAT ? 2 : 1, a->x, a->y); g.busy_by = 0; return; }
    hurt_him(a->look == L_ATE || a->look == L_ARA ? 2 : harm, 2);
    if (!open_ || g.mode != PLAYS) return;
    if (a->look == L_LETHE) { g.drowsy = 170; heard(S_PFFT, g.x, g.y); says(W_BREATHE, g.x, g.y - F(46)); }
    if (a->look == L_ATE) { g.afire = 120; heard(S_FLAMER, g.x, g.y); }
}
static void tied(foe_t *a)                          /* As far as the leash goes; and he who holds it has to come after */
{
    foe_t *o = &foe[a->led - 1]; s32 d = far(a->x - o->x, a->y - o->y), t;
    if (!o->on || o->act == DIE || o->look != L_LYSSA) { a->led = WILD; a->seen = 0; return; }
    if (d <= LEASH_LONG) return;
    t = angle(o->x - a->x, o->y - a->y); d = min_(d - LEASH_LONG, F(6)); a->x += mul(d, co(t)); a->y += mul(d, si(t)); keep(&a->x, &a->y, 6); o->x -= mul(F(.2), co(t)); o->y -= mul(F(.2), si(t)); keep(&o->x, &o->y, 6);
}
static foe_t *rival(foe_t *a)                       /* The men in black and the makers' people fight each other */
{
    s32 i, wild = a->led == WILD, best = wild ? F(240) : min_(F(240), far(g.x - a->x, g.y - a->y) * 3 / 2), side = KIND[a->kind].side; foe_t *q = 0;
    if (side || wild) for (i = 0; i < FOES; i++) {
        foe_t *b = &foe[i]; s32 d;
        if (!b->on || b->act == DIE || b == a || (!wild && (!KIND[b->kind].side || KIND[b->kind].side == side)) || (d = far(b->x - a->x, b->y - a->y) * (b->kind == BYSTANDER ? 5 : 4) / 4) >= best || !sees(a->x, a->y, b->x, b->y)) continue;
        best = d; q = b;
    }
    return q;
}
static void flames(foe_t *a, foe_t *prey, s32 old);         /* charon_road.h */
static void flees(foe_t *a);
static void street(void);
static void street_back(void);
static void street_front(void);
static void road_begin(void);
static void road_ends(void);
static s32  road_flash(void);
static void faces(foe_t *a, s32 dx, s32 dy)         /* He turns there, and not for a trifle */
{
    s32 d;
    if (!SMOOTH_(a)) return;
    d = (signed char)(angle(dx, dy) + 64 - a->face); if (abs_(d) > 6) a->face = (u8)(a->face + (d > 0 ? 5 : -5));
}
static void act(foe_t *a, s32 me)
{
    const kind_t *k = &KIND[a->kind];
    foe_t *prey = a->seen > 0 && foe[a->seen - 1].on && foe[a->seen - 1].act != DIE ? &foe[a->seen - 1] : 0;
    s32 dx, dy, d, w, i, old, tx = prey ? prey->x : g.x, ty = prey ? prey->y : g.y, calm = g.lethe > 0 && !prey, sx = 0, sy = 0, v, blind;
    if (a->lit > 0) a->lit--;
    a->x += a->px; a->y += a->py; a->px = a->px * 13 / 16; a->py = a->py * 13 / 16;
    if (a->pop) { if (++a->pop > SWELLS) pop(a); return; }
    if (a->act == DIE) {
        const s32 lies = SMOOTH_(a) ? GROUND[a->look][a->headless ? 2 : a->silly] << 16 : F(9), ends = SMOOTH_(a) ? F(DYING - 1) : F(13);
        old = a->c; a->c += a->kind == BRUTE ? F(.18) : F(.25);
        if (old < lies && a->c >= lies) {
            dust(a->x, a->y, a->kind == BRUTE ? 14 : a->kind == RAT ? 2 : 6, a->kind == BRUTE ? E_DUST26 : E_DUST16, a->kind == BRUTE ? F(1.6) : F(.8)); if (a->kind == BRUTE) g.shake = F(5);
            if (a->kind == BURNER) { g.busy_by = 3; burst(a->x, a->y, 0); g.busy_by = 0; }     /* What he had on his back */
            if (a->kind != RAT) stain((u32)((BLEEDS(a->kind) || a->kind == HOUND ? E_OIL : E_SPLAT) + (marks & 3)), a->x - 9 * si(a->turn * 32), a->y + 7 * co(a->turn * 32));
        }
        if (a->c >= ends) { a->c = ends; a->down = 1; if (++a->gone > 200) a->on = 0; }
        return;
    }
    if (a->kind == BYSTANDER) { flees(a); return; }
    if (a->fire) { a->fire--; a->vx = a->vy = 0; return; }      /* Ice */
    if (TIED(a)) tied(a);
    if (((s32)g.t + me) % 8 == 0) {                 /* To look round takes long: each in turn */
        a->sees = (u8)(far(g.x - a->x, g.y - a->y) < F(230) && sees(a->x, a->y, g.x, g.y));
        if (((s32)g.t + me) % 16 == 0) { prey = rival(a); a->seen = prey ? prey - foe + 1 : 0; tx = prey ? prey->x : g.x; ty = prey ? prey->y : g.y; }
    }
    dx = tx - a->x; dy = ty - a->y; d = far(dx, dy + (dy >> 2)); blind = !prey && !a->sees;
    if (a->act == ATTACK) {
        s32 at = a->turn * 32;
        const s32 lands = SMOOTH_(a) ? LANDS[a->look] << 12 : ARMED(a) ? F(5) : F(7.5), again = SMOOTH_(a) ? lands + F(2.4) : F(8);
        old = a->c; a->c += a->kind == BRUTE ? F(.222) : F(.3125); a->vx = a->vy = 0; faces(a, dx, dy);
        if (BEAST(a->kind) && a->c > F(2.4) && a->c < F(9)) { a->x += a->lx; a->y += a->ly; keep(&a->x, &a->y, 6); }
        if (ARMED(a) && ((old < lands && a->c >= lands) || (old < again && a->c >= again))) {
            s32 x = a->x + U(HAND[a->turn][0]), y = a->y + U(HAND[a->turn][1]) - 26 * UP, t = angle(tx - x, ty - F(16) - y) + below(11) - 5; shot_t *s = 0;
            for (i = 0; i < (s32)N(shot); i++) if (!shot[i].on) s = &shot[i];
            v = a->kind != HAZMAT ? F(3.4) : F(2.3);
            if (s) { s->on = 1; s->side = k->side; s->gun = a->look == L_KER; s->x = x; s->y = y; s->vx = mul(v, co(t)); s->vy = mul(v, si(t)); s->left = 150; s->turn = (u8)t; }
            dust(x, y, 1, E_DUST12, F(.3)); heard(a->kind != HAZMAT ? S_PISTOL : S_PFFT, x, y);
        } else if (a->kind == BURNER) flames(a, prey, old);
        else if (a->kind == BRUTE) {
            if (old < F(7.4) && a->c >= F(7.4)) {
                s32 x = a->x + 26 * si(at), y = a->y - mul(26 * SI, co(at));
                dust(x, y, 12, E_DUST26, F(2.2)); heard(S_STOMP, x, y); g.shake = F(6); stain(E_CRATER, x, y);
                if (far(tx - x, (ty - y) * 5 / 4) < F(30)) strike(a, prey, k->harm);
            }
        } else if (!ARMED(a) && old < lands && a->c >= lands && (d < reach_of(a) * F(.8) || a->look == L_LYSSA)) strike(a, prey, k->harm);
        if (a->c >= F(12)) { a->act = RUN; a->c = 0; a->rest = 40; }
        return;
    }
    if (blind || (d > F(44) && !clear_way(a->x, a->y, tx, ty))) { path(a->x, a->y, &sx, &sy); dx = sx - a->x; dy = sy - a->y; sx = sy = 0; d = max_((reach_of(a) + 1) << 16, far(dx, dy)); }
    if (a->look == L_ARA && !prey && d > F(28) && stared_at(a)) { a->vx = a->vy = 0; return; }        /* Nothing of him moves */
    faces(a, dx, dy);
    w = way(dx, dy); if (a->rest > 0) a->rest--;
    if (a->turned > 0) a->turned--;
    if (w != a->turn && a->turned <= 0) { a->turn = (u8)turn_to(a->turn, w); a->turned = 5; }
    if (d < reach_of(a) << 16 && a->rest <= 0 && !calm && !blind && !TIED(a) && w == a->turn && (prey || g.mode == PLAYS)) {
        v = angle(dx, dy);
        if (a->kind <= COOK || BEAST(a->kind) || a->kind == BRUTE || a->kind == GHOUL) heard(a->kind == RAT ? S_SQUEAK : a->kind == HOUND && a->look != L_PET ? S_BARK : S_GROAN, a->x, a->y);
        if (a->kind == BURNER || a->kind == GHOUL || a->kind == RAT || a->look == L_HOUND) ;
        else if (below(12) == 0 && !prey) says(a->kind == SOLDIER ? W_CURFEW : a->kind == SCRAPPER ? W_MINE : a->kind == COOK ? W_SALT : a->kind == AGENT ? W_NEVER : a->kind == SUIT ? W_SYNERGY : a->look == L_DIRECTOR ? W_BUDGET : (u32)(W_STILL + below(3)), a->x, a->y - U(a->kind == BRUTE ? 70 : 48));
        a->act = ATTACK; a->c = 0; w = a->kind == RAT ? F(1.3) : F(2.1); a->lx = mul(w, co(v)); a->ly = mul(w, si(v)); return;
    }
    if (d < F(17) && !blind) { a->vx = a->vy = 0; return; }
    for (i = 0; i < FOES; i++) {
        foe_t *b = &foe[i]; s32 u, q, r = a->kind == BRUTE || b->kind == BRUTE ? F(34) : a->kind == RAT && b->kind == RAT ? F(13) : F(22);
        if (b == a || !b->on || b->act == DIE || abs_(u = a->x - b->x) > r || abs_(q = a->y - b->y) > r) continue;
        w = far(u, q + (q >> 2)) + 256;
        if (w < r) { s32 t = angle(u, q), by = (r - w) >> (r > F(30) ? 5 : 4); sx += mul(co(t), by) ; sy += mul(si(t), by); }
    }
    v = angle(dx, dy); sx += co(v); sy += mul(si(v), SI); v = angle(sx, sy); w = calm ? pace_of(a) * 2 / 5 : pace_of(a);
    a->vx = mul(w, co(v)); a->vy = mul(mul(w, si(v)), SI); a->x += a->vx; a->y += a->vy; keep(&a->x, &a->y, 6);
    old = a->c; a->c += w * 12 / (SMOOTH_(a) ? STRIDE[a->look] : k->stride); if (a->c >= F(12)) a->c -= F(12);
    if (a->look == L_ATE && ((s32)g.t + me * 5) % 12 == 0) puff(E_FLAME, FLAMES, 4, a->x + between(F(-6), F(6)), a->y - F(2), 0, F(-.3), 1, 0);
    if (a->kind == BRUTE && (old >= F(6)) != (a->c >= F(6))) { dust(a->x, a->y, 4, E_DUST16, F(.6)); g.shake = max_(g.shake, F(1.6)); }
}
static void fly(shot_t *s)
{
    s32 i, hit = 0, harm = s->side ? 1 : s->harm, rocket = !s->side && s->gun == ROCKET;
    s->x += s->vx; s->y += s->vy; s->left--;
    if (rocket) { s->vx += s->vx >> 5; s->vy += s->vy >> 5; if (s->left % 3 == 0) puff(E_DUST12, 5, 4, s->x - 2 * s->vx, s->y - 2 * s->vy, 0, F(-.1), 0, 0); }
    if (s->side && abs_(s->x - g.x) < F(8) && abs_(s->y - g.y + F(16)) < F(10) && g.mode == PLAYS) {
        if (s->gun && g.safe <= 0 && g.thaw <= 0) { g.frozen = 55; g.thaw = 240; }
        hurt_him(1, s->side == 2); hit = 1;
    }
    for (i = 0; i < FOES && !hit; i++) {
        foe_t *a = &foe[i]; s32 r = a->kind == BRUTE ? F(16) : F(9), h = a->kind == BRUTE ? F(26) : a->kind == HOUND ? F(9) : a->kind == RAT ? F(5) : F(15);
        if (!a->on || a->act == DIE || abs_(s->x - a->x) > r || abs_(s->y - a->y + h) > r + F(3) || (s->side && (!KIND[a->kind].side || KIND[a->kind].side == s->side))) continue;
        g.busy_by = s->side;
        if (!s->side && s->gun == PUMP && a->kind <= HAZMAT) inflate(a, s->x - 9 * s->vx, s->y - 9 * s->vy); else if (s->side && s->gun) { if (!ICED(a) && a->kind != BYSTANDER) { hurt(a, 1, s->x - 9 * s->vx, s->y - 9 * s->vy); if (a->act != DIE && a->kind != BRUTE) a->fire = 110; } } else hurt(a, s->side ? 2 : harm, s->x - 9 * s->vx, s->y - 9 * s->vy); g.busy_by = 0;
        spark(s->x, s->y, BLEEDS(a->kind) || BEAST(a->kind) ? E_BLOOD : E_GOO); hit = 1;
    }
    for (i = 0; i < GOODS_N && !hit; i++) if (crate[i].hp > 0 && abs_(s->x - (crate[i].x << 16)) < F(10) && abs_(s->y - ((crate[i].y - 12) << 16)) < F(11)) {
        g.busy_by = s->side; smash(&crate[i], harm); g.busy_by = 0; spark(s->x, s->y, E_STEEL); hit = 1;
    }
    if (!hit && !s->side && (lab_shot(s->x, s->y, harm) || works_shot(s->x, s->y, harm))) { spark(s->x, s->y, E_STEEL); hit = 1; }
    if (!hit && wall(SIGHT, s->x, s->y + F(16))) { hit = 1; s->x -= 2 * s->vx; s->y -= 2 * s->vy; if (!rocket && !s->side) spark(s->x, s->y, E_STEEL); }
    if (hit && rocket) burst(s->x, s->y + F(12), 0);
    if (hit || s->left < 0) s->on = 0;
}

static void chat(void)                              /* One of those near by makes the noise of his kind */
{
    static const u16 noise[] = { S_MOAN, S_MOAN3, S_MOAN3, S_MOAN3, S_RADIO, S_MUMBLE, S_MASK, S_GROWL, S_ROAR, S_RADIO, S_MUMBLE, S_MASK, S_MOAN3, S_CRY, S_SQUEAK };
    s32 i, k = below(FOES);
    if (--g.chat > 0) return;
    g.chat = 30 + below(60);
    for (i = 0; i < FOES; i++, k = k == FOES - 1 ? 0 : k + 1) {
        const foe_t *a = &foe[k];
        if (!a->on || a->act == DIE || far(a->x - g.x, a->y - g.y) > F(200)) continue;
        heard(a->kind == NURSE && rnd() & 1 ? S_MOAN2 : noise[a->kind], a->x, a->y); return;
    }
}

/* ---- The demonstration: where he goes and what he presses when nobody does ---- */
static u32 demo_pad(void)
{
    static const u16 go[8] = { PAD_UP, PAD_UP | PAD_RIGHT, PAD_RIGHT, PAD_DOWN | PAD_RIGHT, PAD_DOWN, PAD_DOWN | PAD_LEFT, PAD_LEFT, PAD_UP | PAD_LEFT }, at[8] = { PAD_X, PAD_X | PAD_A, PAD_A, PAD_B | PAD_A, PAD_B, PAD_B | PAD_Y, PAD_Y, PAD_X | PAD_Y };
    s32 i, best = F(200), x = 0, y = 0, d; u32 out = 0; const foe_t *q = 0;
    for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].act != DIE && foe[i].sees && (d = far(foe[i].x - g.x, foe[i].y - g.y)) < best) { best = d; q = &foe[i]; }
    if (q) out |= at[way(q->x - g.x, q->y - g.y)];
    if (g.t % 64 == 32) {                           /* On the same spot for long, and it doesn't help: on, shooting */
        if (g.stuck < 0) g.stuck++; else if (far(g.x - g.stuck_x, g.y - g.stuck_y) >= F(6)) g.stuck = 0; else if (++g.stuck > 6) g.stuck = -3;
        g.stuck_x = g.x; g.stuck_y = g.y;
    }
    if (g.stuck < 0 && g.mode == PLAYS && !ON_ROAD) q = 0;
    if (q && best < (q->kind == BRUTE ? F(112) : F(64))) {                        /* Back, to where there is room */
        static const signed char k[7] = { 4, 3, 5, 2, 6, 1, 7 };
        for (i = 0; i < 7; i++) { d = (way(q->x - g.x, q->y - g.y) + k[i]) & 7; if (!blocked(cell(g.x + 22 * si(d * 32)), cell(g.y - 20 * co(d * 32)))) return out | go[d]; }
        return out;
    }
    if (q && best < F(130) && q->kind != BRUTE) return out;
    if (IN_THE_DARK && BED_IN_THE_WAY && room_at(g.x, g.y) == R_TRIALS) { x = g.x - rolls; return out | (abs_(x) > F(9) && g.y < F(BED_Y - BED_LONG - 9) ? (x > 0 ? PAD_LEFT : PAD_RIGHT) : PAD_DOWN); }
    if (ON_WORKS && (d = (s32)works_demo(PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT, PAD_X)) != 0) return out | (u32)d;
    if (ON_ROAD && lab_alive()) return lab_demo(PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT, PAD_Y, PAD_A, PAD_X, PAD_B);
    for (i = 0, best = F(160); i < (s32)N(drop); i++) if (drop[i].on && drop[i].t > 26 && (d = far(drop[i].x - g.x, drop[i].y - g.y)) < best && field_at(drop[i].x, drop[i].y) >= 0) { best = d; g.goal_x = drop[i].x; g.goal_y = drop[i].y; g.goal_t = 60; }
    if (g.t % 64 == 0) {                            /* Behind something that the way there doesn't know: to somewhere else for a while */
        if (far(g.x - g.demo_x, g.y - g.demo_y) < F(6)) g.lost = 40;
        g.demo_x = g.x; g.demo_y = g.y; g.lost_way = below(8);
    }
    if (g.lost > 0) { g.lost--; return out | go[g.lost_way]; }
    if (ON_ROAD && (d = (s32)lab_past(PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT)) != 0) return out | (u32)d;
    if (g.goal_t-- <= 0 || far(g.goal_x - g.x, g.goal_y - g.y) < F(14)) {
        s32 f = (g.y >> 16) / FLOOR, r = -1; best = 1 << 30; g.goal_t = 240;
        for (i = 0; i < ROOM_N; i++) if (ROOM[i].y0 / FLOOR == f && !LIT(i) && *ROOM[i].waits) {
            x = (ROOM[i].x0 + ROOM[i].x1) << 15; y = (ROOM[i].y1 - 34) << 16; d = far(x - g.x, y - g.y);
            if (d < best && field_at(x, y) >= 0) { best = d; r = i; g.goal_x = x; g.goal_y = y; }
        }
        if (f >= 4) for (i = 0; i < 9; i++) {       /* Along the road */
            g.goal_x = min_(F(1015), g.x + F(90)); g.goal_y = U(f * FLOOR + 200); g.goal_y += U(below(110)); if (!blocked(cell(g.goal_x), cell(g.goal_y))) break;
        } else if (r < 0) {                         /* All seen here: up to what he hasn't, or down; and out when both bosses are gone */
            s32 up = f == 1 || (f == 0 && LIT(R_HALL)), boss = -1;
            if ((f == 0 && !(g.beaten & 1)) || (f == 3 && !(g.beaten & 2))) for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].kind == BRUTE && foe[i].y / U(FLOOR) == f && field_at(foe[i].x, foe[i].y) >= 0) boss = i;
            if (boss >= 0) { g.goal_x = foe[boss].x; g.goal_y = foe[boss].y; g.goal_t = 60; }
            else if (f == 0 && g.x > F(700)) { g.goal_x = F(878); g.goal_y = F(60); } else if (f == 2 && g.beaten == 1) { g.goal_x = F(BRIDGE_DOOR_X); g.goal_y = U(2 * FLOOR + 202); } else if (f == 3 && g.beaten == 3) { g.goal_x = F(CAME_X); g.goal_y = U(3 * FLOOR + 202); } else { g.goal_x = up ? F(272) : F(486); g.goal_y = U(f * FLOOR + (up ? 162 : 80)); }
        }
    }
    {                                               /* From there back along the field to him: its last cells are where he has to go first */
        const u8 *f = (const u8 *)field[g.field_new ^ 1]; s32 cells[8], n = 0, a = field_at(g.goal_x, g.goal_y);
        x = g.goal_x; y = g.goal_y;
        if (a >= 0 && !clear_way(g.x, g.y, x, y)) {
            for (i = 0; i < 400 && f[a] < 5; i++) { cells[n++ & 7] = a; a += STEP_BY[f[a]]; }
            if (n) { a = cells[(n - min_(n, 5)) & 7]; x = cell_x(a); y = cell_y(a); }
        }
        if (far(x - g.x, y - g.y) > F(3)) out |= go[way(x - g.x, y - g.y)];
    }
    return out;
}

/* ---- A picture's worth of it all ---- */
static void paid_up(void) { g.witness = g.hits[0] = g.hits[1] = g.hits[2] = g.heads = g.lethes = g.effects = 0; }
static void begin(void)
{
    s32 i; u32 score_kept = 0;
    road_ends(); works_ends();
    if (g.mode == SPANS || g.mode == ROWS) colors_to(16 * DYE_ARA, PALETTE + 16 * DYE_ARA, 256);     /* Left before its end */
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
    for (i = 0; i < FXS; i++) fx[i].on = 0;
    for (i = 0; i < (s32)N(flung); i++) flung[i].on = 0;
    for (i = 0; i < MARKS; i++) mark[i].image = 0;
    for (i = 0; i < (s32)N(drop); i++) drop[i].on = 0;
    for (i = 0; i < (s32)N(label); i++) label[i].t = 99;
    for (i = 0; i < GOODS_N; i++) { crate[i].x = GOODS[i].x; crate[i].y = GOODS[i].y; crate[i].kind = GOODS[i].kind; crate[i].hp = 3; }
    for (i = 0; i < DOOR_N; i++) { door[i] = 0; carve(&DOOR[i], 1); }
    for (i = 0; i < ROOM_N; i++) fade[i] = 256;
    g.score = g.shown = score_kept; g.cost = 5000; g.lit_rooms[0] = g.lit_rooms[1] = g.beaten = 0; g.dressed = 0; rolls = F(BED_AT); rolling = 0; g.told = 0u - 999u;
    g.arm = RIFLE; g.ammo = g.armour = 0; seed = 7; g.t = 0; marks = fxs = 0; g.chat = 60; g.thrown = -99; g.popped = g.beam = g.beamed = 0; g.afloat = g.debt = g.ker = g.ker_there = g.way = 0; g.sold = 0; g.asks = 0; g.deaths = g.news = g.news_t = 0; g.news_at = 600; paid_up(); g.goal_t = g.lost = g.demo_x = g.demo_y = 0; g.stuck = g.stuck_x = g.stuck_y = 0;
}
static void wake(s32 x, s32 y)
{
    s32 i;
    g.x = x; g.y = y; g.health = HEALTH; g.safe = 120; g.mode = PLAYS; g.since = g.t; g.aim = 4; g.face = g.tread = 128; g.go = -1; g.recoil = 99; g.gun = g.lit = g.turned = g.stand = 0; g.phase = 0;
    g.lethe = g.lyssa = g.kills = g.chain = g.lift = g.came = g.ride = g.lids = g.out = 0; g.cx = x; g.cy = y; g.z = F(1.5); g.stairs = 60; g.shake = g.near = 0;
    for (i = 0; i < (s32)N(flung); i++) flung[i].on = 0;
    field_begin(); while (g.head != g.tail) { s32 old = g.field_new; field_more(1); if (g.field_new != old) break; }
}
static void wake_below(void) { wake(F(351), F(575)); title(B_TITLE); g.aim = 4; }        /* Where a new game begins */
static void view(void)
{
    s32 floor_ = (g.y >> 16) / FLOOR, half_w = 10485760 / (g.z >> 8) << 8, half_h = 7864320 / (g.z >> 8) << 8, high = floor_ >= 4 ? ROAD_HIGH : FLOOR;        /* Half of what is seen, in units */
    view_x = max_(half_w, min_(F(1040) - half_w, g.cx)); view_y = max_(U(floor_ * FLOOR) + half_h, min_(U(floor_ * FLOOR + high) - half_h, g.cy));
}
static void camera(void)
{
    s32 i, goal = F(1), gx = g.x + 30 * si(g.aim * 32), gy = g.y - F(12) - 22 * co(g.aim * 32), n = 0, x0 = g.x - F(20), x1 = g.x + F(20), y0 = g.y - F(46), y1 = g.y + F(14), dz;
    for (i = 0; i < FOES; i++) {
        foe_t *a = &foe[i]; s32 w = a->kind == BRUTE ? F(34) : F(20);
        if (!a->on || a->act == DIE || !a->sees) continue;
        n++; x0 = min_(x0, a->x - w); x1 = max_(x1, a->x + w); y0 = min_(y0, a->y - (a->kind == BRUTE ? F(66) : F(46))); y1 = max_(y1, a->y + F(14));
    }
    if (n) {
        s32 w = max_((x1 - x0) >> 16, ((y1 - y0) >> 16) * 320 / 228);      /* What has to be on the screen, as a width */
        g.near = w < 225 ? min_(g.near + 1, 60) : w > 266 ? 0 : g.near;
        gx = ((x0 >> 2) + (x1 >> 2)) + (g.x >> 1); gy = (y0 >> 2) + (y1 >> 2) + (g.y >> 1) - F(6);
        if (g.near > 12) goal = w < 228 || (g.z > F(1.4) && w < 246) ? F(1.5) : F(1.25);
    } else g.near = 0;
    if (ON_ROAD || ON_WORKS) { gy -= ON_WORKS ? F(52) : F(34); goal = min_(goal, F(1.25)); }       /* The houses and the trains are above him */
    if (ON_ROAD && lab_alive()) { goal = min_(goal, F(1)); gx = lab_look(gx); }
    if (g.mode == FALLS) goal = F(1.5);
    dz = (goal - g.z) / 14; g.z += max_(-F(.012), min_(F(.016), dz)); if (abs_(goal - g.z) < F(.003)) g.z = goal;
    g.cx += (gx - g.cx) / 20; g.cy += (gy - g.cy) / 20; view();
}
/* ---- The hospital bill ---- */
static s32 wide(u32 image) { return (s32)(IMAGES[4 * image + 1] & 0xFFFF) + 1; }          /* In dots: a letter is 16 */
static void item(u32 image, s32 n, s32 each, u32 cost)
{
    if (!cost) return;
    bill[bills].image = (u16)image; bill[bills].n = (s16)n; bill[bills].each = (s16)each; bill[bills].cost = cost; g.total += cost; bills++;
}
static void typing(void)                            /* The total and what he has; and when each line comes */
{
    s32 i; u32 at = 40;
    bill[bills].image = B_TOTAL_GOLD; bill[bills].n = 0; bill[bills].cost = g.total; bills++;
    bill[bills].image = B_OWE; bill[bills].n = 0; bill[bills].cost = g.score; bills++;
    for (i = 0; i < bills; i++) { if (i == bills - 2) at += 20; bill[i].at = at; at += (u32)wide(bill[i].image) >> 4; bill[i].ends = at; at += 12; }
    g.pays = at + 50; g.closes = g.pays + (g.score >= g.total ? 90 : 0); g.done = g.closes + 45;
}
static void charge(void)                            /* What it costs is what he did in this life. It is typed line by line */
{
    g.mode = BILL; g.since = g.t; g.typed = g.total = 0; g.deaths++; bills = 1; bill[0].image = B_TITLE; bill[0].n = 0; bill[0].cost = 0; g.shown = g.score; g.shake = 0;
    item(B_BILL, 0, 0, g.cost);
    item(B_BULLETS, (s32)g.hits[0], 200, 200 * g.hits[0]); item(B_NEEDLES, (s32)g.hits[1], 100, 100 * g.hits[1]); item(B_WOUNDS, (s32)g.hits[2], 150, 150 * g.hits[2]);
    item(B_COAT, 0, 0, 450); item(B_BED, 0, 0, 750); item(B_MUSIC, 0, 0, 300);
    item(B_HEADS, (s32)g.heads, 50, 50 * g.heads); item(B_WITNESS, (s32)g.witness, 500, 500 * g.witness); item(B_EFFECTS, (s32)g.effects, 300, 300 * g.effects); item(B_LETHE, 0, 0, 400 * g.lethes);
    item(B_UNPAID, 0, 0, g.debt); typing();
}
static void bed(void)                               /* He wakes up beside the nearest bed on this floor, in a room he has been in, and away from those who run the place */
{
    s32 i, k, x = g.x, y = g.y, best = F(9999), f = (g.y >> 16) / FLOOR;
    for (i = 0; i < BED_N; i++) {
        s32 u = BED[i].x << 16, v = BED[i].y << 16, d = far(u - g.x, v - g.y), r = room_at(u, v);
        if (BED[i].y / FLOOR != f || (f == 0 && (BED[i].x > 700) != (g.x > F(700))) || r < 0 || !LIT(r) || d >= best) continue;
        for (k = 0; k < FOES && !(foe[k].on && foe[k].kind == BRUTE && far(foe[k].x - u, foe[k].y - v) < F(150)); k++) ;
        if (k == FOES) { best = d; x = u; y = v; }
    }
    wake(x, y); says(W_AGAIN, x, y - F(46));
    for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].kind != BRUTE && far(foe[i].x - g.x, foe[i].y - g.y) < F(150)) foe[i].on = 0;     /* A boss stays: without him the street never opens */
}
#define NEWS_FROM       90                          /* Pictures of chime before somebody speaks */
static u32 speaks;                                  /* Which announcement begins with this picture, and one more */
static void news(void)                              /* The loudspeakers: only when there is time to read it. A joke is told once */
{
    if (!g.news_t) { if (g.news_at) g.news_at--; else if (alive() < 6 && g.title_t > 150) { while (g.news >= NEWS_N && NEWS[g.news % NEWS_N].joke) g.news++; g.news_t = 1; heard(S_CHIME, g.cx, g.cy); } return; }
    if (++g.news_t == NEWS_FROM && !g.later) speaks = 1 + g.news % NEWS_N;
    if (g.news_t > NEWS_FROM + NEWS[g.news % NEWS_N].lasts) { g.news_t = 0; g.news++; g.news_at = 1300; }
}
static void styx_again(void);
static void billing(void)
{
    u32 on = g.pad & ~g.held & PAD_START, t = g.typed; s32 i;
    if (t < g.done) {
        if (on) { g.typed = g.done; heard(S_DING, g.x, g.y); }                            /* Start: all of it at once */
        else {
            g.typed = ++t;
            for (i = 0; i < bills; i++) if (t == bill[i].ends) heard(i == bills - 2 ? S_DING : S_CLANK, g.x, g.y);
            if (g.score >= g.total && t > g.pays && t <= g.pays + 60 && (t - g.pays) % 6 == 0) heard(t == g.pays + 60 ? S_DING : S_CLANK, g.x, g.y);
            if (g.score < g.total && t == g.closes) heard(S_BUZZ, g.x, g.y);
        }
        if (g.typed >= g.closes && g.score < g.total && g.mode == BILL) g.mode = OVER;
        return;
    }
    g.typed++;
    if (!on && !(g.demo && g.typed > g.done + 180)) return;
    if (g.mode == OVER) { begin(); wake_below(); return; }
    if (g.mode == FARE) { if (g.score >= g.total) g.score -= g.total; else g.debt += g.total; g.shown = g.score; g.mode = CLEAR; g.since = g.t; return; }     /* He crosses all the same */
    g.score -= g.total; g.shown = g.score; g.cost *= 2; g.debt = 0; paid_up(); g.title = 0; if (g.afloat) styx_again(); else bed();
}
static void river_begin(void);                      /* charon_waders.h, below, for it draws too */
static void river_step(void);
static s32 fallen(void);
static void river_bill(void);
static s32 styx_lasts(void);
static void ferry_begin(void);                      /* charon_ferry.h */
static void ferry_step(void);
static void to_tunnel(void) { g.dressed = 1; styx.way = (s32)(g.way = ON_ROAD); styx_begin(); g.mode = CROSSES; g.since = g.t; g.ride = g.lift = g.out = 0; g.lids = 0; g.shake = 0; g.aim = g.face = g.tread = 0; g.gun = g.turned = g.lit = 0; g.safe = 90; g.afloat = 1; g.ker = 0; g.phase = 0; g.recoil = 99; title(g.way ? B_STYX2 : B_STYX); river_begin(); }
static void to_styx(void) { ferry_begin(); }         /* A river in the morning, both times; to_tunnel(), the one it was after the road, only an option of the bench reaches */
static void fare(void)                              /* The ferry's receipt, typed as the bill is */
{
    g.mode = FARE; g.since = g.t; g.typed = g.total = 0; g.lids = 0; g.shake = 0; g.shown = g.score; bills = 1; bill[0].image = B_FERRY; bill[0].n = 0; bill[0].cost = 0;
    item(B_CROSSING, 0, 0, 1500); if (g.way) { item(B_SURCHARGE, 0, 0, 1500); item(B_LANTERN2, 0, 0, 600); item(B_JACKET2, 0, 0, 400); } else { item(B_LANTERN, 0, 0, 300); item(B_JACKET, 0, 0, 200); } typing();
}
static void crossing(void)
{
    s32 fell = fallen();
    styx_look();
    if (fell) { river_step(); if (fell > 90) river_bill(); return; }
    styx_step(g.pad & PAD_LEFT, g.pad & PAD_RIGHT); styx_look(); river_step(); g.stand++;
    g.lids = max_(0, min_(256, g.lids + ((s32)(g.t - g.since) > styx_lasts() - 18 ? 16 : -16)));       /* It opens and closes as a lift does */
    if ((s32)(g.t - g.since) >= styx_lasts()) fare();
}
static void to_title(void);
static void span_step(void);
static void step(void)
{
    s32 i, floor_ = (g.y >> 16) / FLOOR;
    now_++; g.t++; g.shake = g.shake * 14 / 16; g.title_t++;
    if (g.shown < g.score) g.shown += min_((s32)(g.score - g.shown), 10 * (((s32)(g.score - g.shown) + 119) / 120));
    if (g.shown > g.score) g.shown = g.score;
    if (g.mode == TITLE) return;
    if (watch && g.health < HEALTH && (g.mode == PLAYS || g.mode == CROSSES) && g.t % 30 == 0) g.health++;
    if (g.mode == CROSSES) { crossing(); return; }
    if (g.mode == SPANS) { span_step(); return; }
    if (g.mode == ROWS) { ferry_step(); return; }
    if (g.ker) { if (++g.ker > KER_TAKES) { g.score += 5000; to_styx(); } return; }
    if (g.mode == BILL || g.mode == OVER || g.mode == FARE) { billing(); return; }
    if (g.mode == CLEAR) {
        u32 on = g.pad & ~g.held & PAD_START || (g.demo && g.t - g.since > 240);
        if (g.t - g.since > 60 && on) { if (g.way == 2) { if (watch) { to_title(); return; } begin(); wake_below(); } else if (g.way == 1) works_begin(); else road_begin(); }     /* After the river the road, and after the next the makers' building; what is upstairs there isn't there yet */
        return;
    }
    i = g.ride ? g.ride > RIDE_LASTS - 18 : g.mode == PLAYS && g.lift > LIFT_WAITS - 18; g.lids = max_(0, min_(256, g.lids + (i ? 16 : -16)));
    if (g.ride) { ride(); return; }
    if (g.out > 0 && ((g.y >> 16) % FLOOR > 195 || g.mode != PLAYS)) g.out = 0;
    if (g.out > 0) g.out--;
    for (i = 0; i < DOOR_N && floor_ < 4; i++) {
        const door_t *d = &DOOR[i]; s32 was = door[i], k, x0 = (d->x0 - 14) << 16, x1 = (d->x1 + 14) << 16, y = (d->y0 + 6) << 16, want;
        if (d->y0 / FLOOR != floor_ && !was) continue;
        want = g.x > x0 && g.x < x1 && abs_(g.y - y) < F(34);
        if (d->shut && !(i == DOOR_EXIT && g.beaten == 3) && !(i == LIFT_DOOR[2] && g.came)) want = 0;
        else if (i == LIFT_DOOR[floor_] && g.lift > 0) want = 0;
        else if (d->room == R_TRIALS && BED_IN_THE_WAY) want = 0;
        else for (k = 0; k < FOES && !want; k++) want = foe[k].on && foe[k].act != DIE && foe[k].x > x0 && foe[k].x < x1 && abs_(foe[k].y - y) < F(34);
        door[i] = (s16)max_(0, min_(256, was + (want ? 15 : -10)));
        if ((was > 128) != (door[i] > 128)) carve(d, door[i] <= 128);
        if (door[i] > 128 && d->room >= 0 && g.x > x0 && g.x < x1 && abs_(g.y - y) < F(34)) light(d->room);
    }
    if (g.t % 8 == 0) light(room_at(g.x, g.y));
    for (i = 0; i < ROOM_N; i++) if (LIT(i) && fade[i] > 0) fade[i] = (s16)max_(0, fade[i] - 12);
    if (g.mode == PLAYS) { walk_him(); if (floor_ < 4) stairs(); }
    else { g.lit--; g.phase = min_(F(13), g.phase + F(.13)); if (g.t - g.since > 110) { charge(); g.since = g.t; } }
    if (room_at(g.x, g.y) != R_XRAY) g.beam = 0;
    else {
        if (++g.beam > BEAM_EVERY) g.beam = 1;
        if (g.beam == 1) { heard(S_BUZZ, F(344), U(3 * FLOOR + 364)); g.shake = max_(g.shake, F(2)); if (!g.beamed++) title(B_BREATH); }
        if (g.beam == 50 && g.beamed == 2) says(W_WENT, g.x, g.y - F(50));
    }
    field_more(220);
    for (i = 0; i < FOES; i++) if (foe[i].on && ((foe[i].y >> 16) / FLOOR == floor_)) act(&foe[i], i);
    if (ON_WORKS) shift(); else if (ON_ROAD) street(); else { more(); news(); }
    chat();
    for (i = 0; i < (s32)N(shot); i++) if (shot[i].on) fly(&shot[i]);
    if (--g.chain <= 0) g.kills = 0;
    for (i = 0; i < (s32)N(label); i++) if (label[i].t < 99) label[i].t++;        /* No short count goes on for ever: it would come round */
    for (i = 0; i < FXS; i++) if (fx[i].on) {
        if (++fx[i].t < 0) continue;
        fx[i].x += fx[i].vx; fx[i].y += fx[i].vy; fx[i].vx -= fx[i].vx >> 4; fx[i].vy -= fx[i].vy >> 4;
        if (fx[i].t >= fx[i].ticks * fx[i].frames) fx[i].on = 0;
    }
    for (i = 0; i < (s32)N(flung); i++) if (flung[i].on) flies(&flung[i]);
    if (g.beaten == 3 && !g.ker_there) { drop_t *d = leave(KER, KER_X, KER_Y); d->x1 = d->x0; d->y1 = d->y0; d->stays = 1; g.ker_there = 1; }       /* In the doorway: nobody gets to the river without */
    camera();
}

/* ---- What is seen: first all of it from the back to the front, then a list from the front to the back ---- */
enum { STILL = 1, LIGHT = 2, SOLID = 4, MUST = 8, SIZED = 16, TOP = 32, TURN = 64, HIT = 128 };       /* TOP: in front of the triangle engine's picture, all of it. HIT: all but white */
typedef struct { s16 x, y; u16 image, w, h; u8 how, alpha, dye, angle; u32 tint; s16 ax, ay, foot; } cmd_t;      /* A corner in texels; w and h for SOLID; and for SIZED how large, 256 is as it is. What has a TURN goes by angle round its anchor, ax and ay, and only w says how large it is; foot: the dot below which nothing of it is seen, 0 for none */
static cmd_t cmd[330];
static s32   cmds, dims, dim_x, dim_y;              /* Of these the first dims are only seen in the pool of light round him, and where its middle is on the screen */
enum { POOL = 240 };
static u32   colors, dye;                           /* What all is drawn with from now on: TINT, and the bank of the palette */
static u32 both(u32 a, u32 b)                       /* One tint on the other */
{
    if (a == 0x808080) return b;
    if (b == 0x808080) return a;
    return min_(255, (s32)((a >> 16) * (b >> 16) >> 7)) << 16 | min_(255, (s32)((a >> 8 & 255) * (b >> 8 & 255) >> 7)) << 8 | min_(255, (s32)((a & 255) * (b & 255) >> 7));
}
/* Light that comes and goes: of shots, explosions and fires. It lies on the floor, E_GLOW, and tints who and what is near */
typedef struct { s32 x, y, r, f; u32 c; } glow_t;   /* How far it reaches, and how strong it is, of 256 */
static glow_t glow[6];
static s32 glows;
static void glow_is(s32 x, s32 y, s32 r, s32 f, u32 c)
{
    glow_t *q = &glow[glows];
    if (glows == (s32)N(glow) || abs_(x - view_x) > U(170 + r) || abs_(y - view_y) > U(130 + r)) return;
    q->x = x; q->y = y; q->r = r; q->f = f; q->c = c; glows++;
}
static s32 flicker(s32 n) { return 200 + (si((s32)now_ * 9 + n * 90) >> 11) + (si((s32)now_ * 23 + n * 50) >> 12); }
#define FIRE_LIGHT      0xFF8030u
static void road_glows(void);
static void glows_are(void)
{
    s32 i; glows = 0;
    for (i = 0; i < FXS; i++) {
        const fx_t *f = &fx[i];
        if (!f->on || f->image != E_GLOW) continue;
        if (f->ticks == BLAST_LASTS) glow_is(f->x, f->y, 110, 256 - f->t * 10, 0xFF9440); else glow_is(f->x, f->y, 90, 190 - 40 * f->t, 0xFFC070);
    }
    if (g.afire > 0) glow_is(g.x, g.y, 80, flicker(0), FIRE_LIGHT);
    if (ON_ROAD) road_glows();
    for (i = 0; i < FOES; i++) if (foe[i].on && !foe[i].down && foe[i].look == L_ATE) glow_is(foe[i].x, foe[i].y, 70, flicker(i), FIRE_LIGHT);
}
static s32 lit_by(const glow_t *q, s32 x, s32 y)    /* Of 256. Up and down it reaches two thirds as far, as the floor is seen from the side */
{
    s32 a = abs_(x - q->x) >> 16, b = (abs_(y - q->y) >> 16) * 3 / 2, d = a > b ? a + b * 3 / 8 : b + a * 3 / 8;
    return d >= q->r ? 0 : (256 - (d << 8) / q->r) * q->f >> 8;
}
static u32 glowing(u32 c, s32 x, s32 y)             /* A tint, and the light there */
{
    s32 i, a = (s32)(c >> 16), b = (s32)(c >> 8 & 255), d = (s32)(c & 255);
    for (i = 0; i < glows; i++) { const u32 k = (u32)lit_by(&glow[i], x, y), e = glow[i].c; a += (s32)((e >> 16) * k >> 9); b += (s32)((e >> 8 & 255) * k >> 9); d += (s32)((e & 255) * k >> 9); }
    return (u32)min_(255, a) << 16 | (u32)min_(255, b) << 8 | (u32)min_(255, d);
}
static u32 shine(u32 all, s32 x, s32 y)             /* The light where somebody stands, and the tint of all that he sees */
{
    u32 c; const s32 x0 = x, y0 = y;
    x >>= 16; y >>= 16; if (x < 0 || x >= LIGHT_CELL * LIGHT_W || y < 0 || y >= 4 * FLOOR) return glows ? glowing(all, x0, y0) : all;
    c = both(all, SHINES[y / LIGHT_CELL * LIGHT_W + x / LIGHT_CELL]); return glows ? glowing(c, x0, y0) : c;
}
static void draw_at(u32 image, s32 x, s32 y, u32 how)
{
    cmd_t *c = &cmd[cmds];
    if (cmds == (s32)N(cmd)) return;
    cmds++; c->image = (u16)image; c->x = (s16)x; c->y = (s16)y; c->how = (u8)how; c->alpha = 16; c->tint = colors; c->dye = (u8)dye; c->foot = 0;
}
static void draw(u32 image, s32 x, s32 y, u32 how)
{
    u32 o = IMAGES[4 * image + 3];
    draw_at(image, ((x + 16384) >> 15) + (s16)o, ((y + 16384) >> 15) + ((s32)o >> 16), how);
}
static void draw_sized(u32 image, s32 x, s32 y, u32 how, s32 w, s32 h)      /* Its anchor stays where it is */
{
    u32 o = IMAGES[4 * image + 3]; s32 n = cmds;
    draw_at(image, ((x + 16384) >> 15) + ((s16)o * w >> 8), ((y + 16384) >> 15) + (((s32)o >> 16) * h >> 8), how | SIZED);
    if (n < cmds) { cmd[n].w = (u16)w; cmd[n].h = (u16)h; cmd[n].ax = (s16)((x + 16384) >> 15); cmd[n].ay = (s16)((y + 16384) >> 15); }
}
static void resize(cmd_t *c) { u32 o = IMAGES[4 * c->image + 3]; c->x = (s16)(c->ax + ((s16)o * c->w >> 8)); c->y = (s16)(c->ay + (((s32)o >> 16) * c->h >> 8)); }
static void draw_turned(u32 image, s32 x, s32 y, u32 how, s32 size, s32 angle_)      /* Clockwise. Its image has to be one of those in blocks: TURNS in charon_game_image.py */
{
    s32 n = cmds;
    draw_sized(image, x, y, how | TURN, size, size); if (n < cmds) cmd[n].angle = (u8)angle_;
}
static void draw_fx(const fx_t *f)
{
    if (f->image == E_GLOW) return;                 /* Is among the lights */
    u32 image = (u32)(f->image + f->t / f->ticks), how = f->light ? LIGHT : 0;
    if (f->spin) draw_turned(image, f->x, f->y, how, 256, f->at + f->spin * f->t); else draw(image, f->x, f->y, how);
}
static void at_the_glass(const flung_t *f)
{
    s32 n = f->t - FLUNG_COMES, down = max_(0, n - FLUNG_STICKS), x, y, size; const s16 *w;
    if (f->t < 0) return;
    w = FLIGHT[f->size][min_(f->t, FLUNG_COMES)]; size = w[0]; x = f->x0 + ((f->x1 - f->x0) >> 8) * w[1]; y = f->y0 + ((f->y1 - f->y0) >> 8) * w[1] - w[2] * 256;
    if (n >= 0) draw_sized((u32)(E_CRACK + (n > 85)), x, y, STILL, 512, 512);
    if (n >= 0 && n < 3) size = size * 9 / 8;
    y += down * F(.5) + down * down * F(.05);
    if (y < F(330)) draw_turned((u32)(E_FLUNG + 8 * f->kind + ((f->at + (f->back ? -1 : 1) * (min_(f->t, FLUNG_COMES) >> 2)) & 7)), x, y, STILL | MUST, size, 32 * f->at + (f->back ? -1 : 1) * (3 * min_(f->t, FLUNG_COMES) + (down >> 2)));
}
/* A picture of look: of act, at c of 12 pictures, or of the DYING or 14 of a death; he looks to face, 256 to a turn. */
static u32 look_image(u32 look, u32 act, u32 face, s32 c, u32 silly)
{
    u32 eighth = (face + 16) >> 5 & 7;
    if (look >= SMOOTH) return FOE_ART[look][act] + eighth * (act == DIE ? 14 : 12) + (u32)(c >> 16);
    if (act == DIE) return FOE_ART[look][DIE + silly] + eighth * DYING + (u32)(c >> 16);
    return FOE_ART[look][act] + ((face + 8) >> 4 & 15) * STEPS + (u32)(c >> 15);
}
static u32 foe_image(const foe_t *a)
{
    if (a->pop) { static const u8 k[4] = { 0, 1, 2, 1 }; return (u32)(FOE_POP[a->look][1] + k[a->pop / 5 & 3]); }
    if (!a->headless && a->kind < HAZMAT + 1 && a->kind != AGENT && beamed(a->x, a->y)) return (u32)(BONES[a->act] + a->turn * (a->act == DIE ? 14 : 12) + (a->act == DIE && SMOOTH_(a) ? a->c * 14 / DYING : a->c) / 65536);
    if (a->headless) return (u32)(FOE_POP[a->look][2] + (a->c >> 16));
    return look_image(a->look, a->act, a->act == DIE || !SMOOTH_(a) ? a->turn * 32u : a->face, a->c, a->silly);
}
static s32 small(const foe_t *a) { return a->kind == AGENT && !a->headless && beamed(a->x, a->y); }        /* In a man in black is a smaller one */
static void block_(s32 x, s32 y, s32 w, s32 h, u32 tint, u32 alpha, u32 how)
{
    s32 n = cmds;
    if (w <= 0) return;
    draw_at(0, x, y, how | SOLID | MUST); if (n < cmds) { cmd[n].w = (u16)w; cmd[n].h = (u16)h; cmd[n].tint = tint; cmd[n].alpha = (u8)alpha; }
}
static void bar(s32 x, s32 y, s32 w, s32 h, s32 n, s32 of, u32 tint)        /* On the screen, in units */
{
    block_(2 * x, 2 * y, 2 * w, 2 * h, 0x0A080B, 16, STILL); block_(2 * x + 2, 2 * y + 2, 2 * w - 4, 2 * h - 4, 0x1C181A, 16, STILL); block_(2 * x + 2, 2 * y + 2, (2 * w - 4) * max_(0, n) / of, 2 * h - 4, tint, 16, STILL);
}
static void lids(void)                             /* The lift's doors, over all of the screen */
{
    s32 w = 320 * g.lids >> 8;
    block_(0, 0, w, 480, 0x12302F, 16, STILL | TOP); block_(640 - w, 0, w, 480, 0x12302F, 16, STILL | TOP);
    if (w > 60) { block_(w - 60, 120, 28, 200, 0x090D12, 16, STILL | TOP); block_(640 - w + 32, 120, 28, 200, 0x090D12, 16, STILL | TOP); }      /* A narrow window in each */
    if (w > 6) { block_(w - 6, 0, 6, 480, 0x285450, 16, STILL | TOP); block_(640 - w, 0, 6, 480, 0x0A1C1C, 16, STILL | TOP); }
}
static s32 near_to(s32 from, s32 to, s32 by) { s32 d = (signed char)(to - from); return (from + max_(-by, min_(by, d))) & 255; }
#define HIS_WAY(a)      ((((a) + 8) >> 4) & 15)     /* One of his 16 directions, of an angle */
#define HIS_COAT        (!g.dressed ? 2 : max_(0, min_(2, 2 - (g.health - 1) / 4)))      /* He wakes up in the gown. The Director has his suit; once he wears that, it goes by his health */
static void turns(void)                             /* What is seen of him goes round after g.aim and g.go, so that it doesn't jump */
{
    s32 to = g.go < 0 ? g.face : ((g.go + 4 * g.back) & 7) * 32;
    g.face = near_to(g.face, g.aim * 32, g.recoil < 12 ? 24 : 12); g.tread = near_to(g.tread, to, 14);
}
static u32 his_legs(void) { return (u32)(g.go < 0 ? HERO_LEGS[HIS_COAT][0] + HIS_WAY(g.tread) * HIS_IDLE + g.stand / 6 % HIS_IDLE : HERO_LEGS[HIS_COAT][1] + HIS_WAY(g.tread) * HIS_RUN + (g.phase >> 15)); }
static u32 his_top(void)
{
    const u16 *t = HERO_TOP[HIS_COAT][g.arm]; s32 w = HIS_WAY(g.face);
    return (u32)(g.recoil < HIS_FIRE ? t[2] + w * HIS_FIRE + g.recoil : g.go >= 0 ? t[1] + w * HIS_RUN + (g.phase >> 15) : t[0] + w * HIS_IDLE + g.stand / 6 % HIS_IDLE);
}
static void him_riding(void)                        /* From behind, with what he has on and in his hands */
{
    s32 x, y, on = along(g.ride, RIDE_WALKS, RIDE_WALKS + 36), coat = HIS_COAT, i;
    ride_place(on, &x, &y); i = on > 0 && on < F(1) ? g.ride * 2 / 3 % HIS_RUN : g.ride / 6 % HIS_IDLE;
    draw((u32)(HERO_LEGS[coat][on > 0 && on < F(1)] + i), x, y, STILL | MUST); draw((u32)(HERO_TOP[coat][g.arm][on > 0 && on < F(1)] + i), x, y, STILL | MUST);
}
static void him(void)
{
    s32 i = g.phase >> 16; u32 how = MUST;
    if (g.mode == FALLS) { draw((u32)(HERO_DIES + g.aim * HIS_FALL + min_(HIS_FALL - 1, g.phase * 3 >> 16)), g.x, g.y, how); return; }
    turns();
    if (g.safe > 0 && g.safe / 4 % 2 && g.lit <= 0) return;
    if (beamed(g.x, g.y)) { draw((u32)(g.go < 0 ? MY_BONES[0] + g.aim * 8 + (g.stand / 7 & 7) : MY_BONES[1] + g.aim * 12 + i), g.x, g.y, how); return; }
    if (g.lit > 0) how |= HIT;
    if (g.asks >= ASKS_AFTER) {
        draw((u32)(HERO_ASKS[HIS_COAT] + min_(HIS_ASKS - 1, (g.asks - ASKS_AFTER) / 3)), g.x, g.y, how);
        return;
    }
    draw(his_legs(), g.x, g.y, how); draw(his_top(), g.x, g.y, how);
}
static void number(u32 n, s32 x, s32 y)
{
    s32 i, w = n > 999999 ? 7 : 6;
    for (i = w - 1; i >= 0; i--) { u32 q = n / 10; draw_at(E_DIGIT + n - 10 * q, 2 * (x + 7 * i), 2 * y, STILL | MUST); n = q; }
}
static void words(u32 image, s32 x, s32 y) { draw(image, x << 16, y << 16, STILL | MUST); }
static void announced(void)                         /* What the loudspeakers say right now */
{
    u32 i, first = NEWS[g.news % NEWS_N].page, k = first + NEWS[g.news % NEWS_N].pages - 1;
    while (k > first && g.news_t < (u32)NEWS_FROM + PAGE[k].at[0]) k--;
    for (i = 0; i < 2; i++) if (PAGE[k].text[i] && (!i || g.news_t >= (u32)NEWS_FROM + PAGE[k].at[i])) draw_at(PAGE[k].text[i], 320 - wide(PAGE[k].text[i]) / 2, 76 + 28 * (s32)i, STILL | MUST);
}
static void hud(void)
{
    s32 x = 306, sx = g.mode == CROSSES ? 270 : 139, sy = g.mode == CROSSES ? 14 : 222, u = g.mode == CROSSES ? 506 : 370;      /* The boat is where the score was */
    words(W_PATIENT, 24, 7); bar(8, 15, 98, 9, g.health, HEALTH, g.health > 8 ? 0x2C7038 : g.health > 4 ? 0x785018 : 0x781A14); number(g.shown, sx, sy);
    if (g.chain > 0) { if (times() > 1) { draw_at(E_TIMES, u, 2 * sy, STILL | MUST); draw_at((u32)(E_TIMES + times()), u + 14, 2 * sy, STILL | MUST); } bar(sx, sy + 11, 44, 4, g.chain, 150, 0x784F17); }
    words((u32)(E_ICON + g.arm), 18, 222); if (g.ammo) bar(6, 233, 24, 4, g.ammo, GUN[g.arm].shots, 0x784F17);
    lab_bar(); works_bar();
    if (g.lyssa > 0) { words(E_ICON + LYSSA, x, 217); bar(x - 9, 233, 18, 4, g.lyssa, LYSSA_LASTS, 0x784F17); x -= 24; }
    if (g.lethe > 0) { words(E_ICON + LETHE, x, 217); bar(x - 9, 233, 18, 4, g.lethe, LETHE_LASTS, 0x784F17); x -= 24; }
    if (g.armour) words(E_ICON + ARMOUR, x, 220);
    /* At the top, what opens something: the Head Surgeon's card for the bridge, the Director's permit for the exit, the Ker for the river. New ones blink */
    u = (g.beaten & 3) | (g.ker ? 4 : 0); if (g.mode == CROSSES || ON_ROAD || ON_WORKS) u = 0;
    if (u != g.keys) { if (u & ~g.keys) { g.keys_t = 90; heard(S_TAKE, g.x, g.y); } g.keys = u; }
    if (g.keys_t > 0) g.keys_t--;
    for (x = 302, sx = 2; sx >= 0; sx--) if (u >> sx & 1) { if (g.keys_t / 8 % 2 == 0) words((u32)(sx == 2 ? E_ICON + KER : E_ICON + CARD_ + sx), x, 14); x -= 27; }
    if (g.title && g.title_t < 150) words(g.title, 160, 60);
    else if (g.news_t > NEWS_FROM - 30) announced();
    if (g.demo && !watch && g.t / 40 % 2) words(PADS & PAD_THERE ? B_START : B_PAD, 160, 200);
    if (g.demo && !watch) words(B_DEMO, 160, 30);
    if (g.paused) words(B_PAUSED, 160, 110);
}
typedef struct { s32 y; s16 what, n; } order_t;
static void unseen(s32 floor_)
{
    s32 i;
    for (i = 0; i < ROOM_N; i++) if (fade[i] && ROOM[i].y0 / FLOOR == floor_) {       /* What he hasn't seen is dark; of a room with nothing in it, only the wall above has to be hidden */
        const room_t *r = &ROOM[i]; s32 h = fade[i] == 256 ? 38 : r->y1 - r->y0;
        block_(2 * r->x0, 2 * (r->y0 - 26), 2 * (r->x1 - r->x0), 2 * h, 0x030305, (u32)(fade[i] * 15 >> 8), 0);
    }
}
static void in_the_dark(void)                       /* Nearly all of the basement: one sprite hides what is round him, and what gives light is drawn over it */
{
    s32 i;
    dim_x = (F(320) + 2 * mul(g.x - view_x, g.z)) >> 16; dim_y = (F(240) + 2 * mul(g.y - F(14) - view_y, g.z)) >> 16;
    dims = cmds; draw(E_GLOOM, dim_x * 32768, dim_y * 32768, STILL | MUST);
    for (i = 0; i < FOES; i++) if (foe[i].on && !foe[i].down && foe[i].act != DIE && !foe[i].pop && g.t / 6 % 24 != (u32)i) {         /* Their eyes; now and then they blink */
        const foe_t *a = &foe[i]; s32 r = room_at(a->x, a->y), x = a->x >> 15, y = (a->y - U(a->kind == BRUTE ? 42 : a->kind == HOUND ? 12 : a->kind == RAT ? 6 : 27)) >> 15;
        if (r >= 0 && fade[r]) continue;
        if (BEAST(a->kind)) { const s32 ahead = a->kind == RAT ? 7 : 14; x += (ahead * si(a->face)) >> 15; y -= (ahead * mul(SI, co(a->face))) >> 15; }        /* Their heads are in front of them */
        block_(x - 4, y, 2, 2, 0xFF4020, 16, MUST); block_(x + 2, y, 2, 2, 0xFF4020, 16, MUST);
    }
}
static void light_floor(void)
{
    s32 i; const u32 c = colors;
    for (i = 0; i < glows; i++) {
        const glow_t *q = &glow[i]; const u32 k = (u32)q->f * 3 >> 3;
        colors = (q->c >> 16) * k >> 8 << 16 | ((q->c >> 8 & 255) * k >> 8) << 8 | (q->c & 255) * k >> 8; draw_sized(E_GLOW, q->x, q->y, LIGHT, 8 * q->r, 8 * q->r);
    }
    colors = c;
}
static void shadow(u32 image, s32 x, s32 y)         /* Longer, and away from the light that is strongest there */
{
    s32 i, k, most = 24; const glow_t *q = 0;
    for (i = 0; i < glows; i++) if ((k = lit_by(&glow[i], x, y)) > most) { most = k; q = &glow[i]; }
    if (!q) { draw(image, x, y, 0); return; }
    k = angle(x - q->x, y - q->y); draw_sized(image, x + co(k) * 12, y + si(k) * 8, 0, 340, 340);
}
static void scene(void)
{
    static order_t o[90]; s32 i, k, n = 0, half_w = 40960 / (g.z >> 8) + 8, half_h = 30720 / (g.z >> 8) + 8, top = view_y / 32768 - 2 * half_h, bottom = view_y / 32768 + 2 * half_h, left = view_x / 32768 - 2 * half_w, right = view_x / 32768 + 2 * half_w, floor_ = (g.y >> 16) / FLOOR;
#define PUT(at, w, m) do { if (n < (s32)N(o)) { order_t *q = &o[n++]; q->y = (at) >> 12; q->what = (s16)(w); q->n = (s16)(m); } } while (0)
    const u32 all = colors;                         /* The tint of all that he sees; the light is added to it */
    if (floor_ == 4) street_back();
    if (floor_ == 5) works_back();
    for (i = 0; i < TILE_N && floor_ < 4; i++) {
        const tile_t *t = &TILE[i]; u32 size;
        if (t->y >= bottom || t->x >= right || (t->room >= 0 && fade[t->room] == 256)) continue;
        size = IMAGES[4 * t->image + 1];
        if (t->y + (s32)(size >> 16) >= top && t->x + (s32)(size & 0xFFFF) >= left) draw_at(t->image, t->x, t->y, MUST);
    }
    for (i = 0; i < MARKS; i++) if (mark[i].image) draw(mark[i].image, mark[i].x, mark[i].y, 0);
    glows_are(); light_floor();
    for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].down && (foe[i].gone < 150 || foe[i].gone / 4 % 2)) { dye = foe[i].dye; colors = shine(all, foe[i].x, foe[i].y); if (small(&foe[i])) draw_sized(foe_image(&foe[i]), foe[i].x, foe[i].y, 0, 115, 115); else draw(foe_image(&foe[i]), foe[i].x, foe[i].y, 0); dye = 0; colors = all; }
    for (i = 0; i < (s32)N(drop); i++) if (drop[i].on && (drop[i].stays || drop[i].t < 750 || drop[i].t / 6 % 2)) { if (drop[i].t > 26) draw((u32)(E_FIND + (drop[i].what >= ARMOUR)), drop[i].x, drop[i].y, LIGHT); PUT(drop[i].y, 3, i); }
    shadow(E_SHADE22, g.x + F(2), g.y + F(1)); PUT(g.y, 0, 0);
    for (i = 0; i < FOES; i++) if (foe[i].on && !foe[i].down) { shadow(foe[i].kind == BRUTE ? E_SHADE46 : foe[i].kind == HOUND ? E_SHADE30 : foe[i].kind == RAT ? E_SHADE14 : E_SHADE22, foe[i].x + F(2), foe[i].y + F(1)); PUT(foe[i].y, 1, i); }
    for (i = 0; i < GOODS_N; i++) if (crate[i].hp > 0 && crate[i].y / FLOOR == floor_) { shadow(E_SHADE30, (crate[i].x + 3) << 16, crate[i].y << 16); PUT(crate[i].y << 16, 2, i); }
    for (i = 0; i < FXS; i++) if (fx[i].on && fx[i].back && fx[i].t >= 0) draw_fx(&fx[i]);
    for (i = 0; i < DOOR_N; i++) if (door[i] < 256 && DOOR[i].y0 / FLOOR == floor_) PUT((DOOR[i].y0 << 16) + F(11.9), 4, i);
    if (floor_ == 4 && lab_y()) PUT(lab_y(), 6, 0);
    for (i = 0; i < (s32)N(CITY_Y); i++) if (CITY_Y[i] / FLOOR == floor_) PUT((CITY_Y[i] << 16) + F(11.8), 5, i);
    if (floor_ == 1 && !fade[R_TRIALS]) PUT(F(BED_Y), 7, 0);
    for (i = 1; i < n; i++) { order_t q = o[i]; for (k = i; k && o[k - 1].y > q.y; k--) o[k] = o[k - 1]; o[k] = q; }
    for (i = sort_at[floor_], k = 0; i < sort_at[floor_ + 1] || k < n; ) {
        if (i < sort_at[floor_ + 1] && (k == n || THING[i].sort <= o[k].y)) {
            const thing_t *t = &THING[i++]; u32 size;
            if (t->y >= bottom || t->x >= right || (t->room >= 0 && fade[t->room] == 256)) continue;
            size = IMAGES[4 * t->image + 1];
            if (t->y + (s32)(size >> 16) >= top && t->x + (s32)(size & 0xFFFF) >= left) { colors = both(all, t->tint); if (glows && (size & 0xFFFF) < 200) colors = glowing(colors, (t->x + (s32)(size & 0xFFFF) / 2) << 15, t->sort << 12); draw_at(t->image, t->x, t->y, MUST); colors = all; }
            continue;
        }
        {
            s32 j = o[k].n; colors = all;
            switch (o[k++].what) {
            case 0: colors = shine(all, g.x, g.y); if (g.frozen > 0) colors = both(colors, ICE_TINT); him(); break;
            case 1: {
                foe_t *a = &foe[j]; s32 r = room_at(a->x, a->y); u32 image = foe_image(a);
                if (r >= 0 && fade[r] == 256) break;
                dye = a->dye; colors = shine(all, a->x, a->y);
                if (a->pop) { s32 x = a->x + (a->pop & 2 ? a->pop * F(1) / SWELLS : 0); draw(image, x, a->y, MUST); draw_sized(FOE_POP[a->look][0], x, a->y - NECK[a->look] * F(.5), MUST, SWELL[a->pop][0], SWELL[a->pop][1]); dye = 0; break; }
                if (small(a)) { draw_sized(image, a->x, a->y, MUST, 115, 115); dye = 0; break; }
                if (TIED(a)) {                      /* The leash, from hand to collar */
                    const foe_t *b = &foe[a->led - 1]; s32 x0 = b->x + 9 * si(b->face), y0 = b->y - 7 * co(b->face) - F(21), x1 = a->x + 7 * si(a->face), y1 = a->y - 5 * co(a->face) - F(15), m;
                    for (m = 1; m < 12; m++) draw(E_LEASH, x0 + (x1 - x0) / 12 * m, y0 + (y1 - y0) / 12 * m + m * (12 - m) * F(.1), 0);
                }
                if (ICED(a)) colors = both(colors, ICE_TINT);
                draw(image, a->x, a->y, MUST | (a->lit > 0 ? HIT : 0));
                dye = 0;
                colors = all; if (g.lethe > 0 && a->act != DIE) draw(W_HUH, a->x, a->y - F(48), 0);
                break; }
            case 6: lab_draw(); break;
            case 7: draw(E_BED, rolls, F(BED_Y), MUST); break;
            case 2: colors = shine(all, crate[j].x << 16, crate[j].y << 16); draw((u32)(E_GOODS + crate[j].kind), crate[j].x << 16, crate[j].y << 16, MUST); break;
            case 3: { drop_t *d = &drop[j]; s32 f = min_(d->t, 26); draw((u32)(E_ICON + d->what), d->x, d->y - F(5) - (d->t > 26 ? F(3) + si((s32)d->t * 4) : F(136) / 676 * f * (26 - f)), MUST); break; }
            case 4: { const door_t *d = &DOOR[j]; s32 w = d->x1 - d->x0, open = w * door[j] >> 8, y = 2 * (d->y0 + 12) + ((s32)IMAGES[4 * d->panel + 3] >> 16); colors = shine(all, (d->x0 + w / 2) << 16, (d->y0 + 19) << 16); draw_at(d->panel, 2 * d->x0 - open, y, MUST); draw_at(d->panel + 1u, 2 * d->x0 + w + open, y, MUST); if ((j == LIFT_DOOR[2] || j == LIFT_DOOR[3]) && !door[j]) draw(E_ORDER, F(272), U(d->y0 + 1), MUST); break; }
            default: { s32 y = CITY_Y[j], m, x = y < FLOOR ? max_(0, (view_x / 65536 - 80) * 3 / 10) : (view_x / 65536 - 520) * 9 / 20 - 256; for (m = 0; m < (y < FLOOR ? 1 : 3); m++) draw_at(E_CITY, 2 * (x + 512 * m), 2 * (y - 11), MUST); }
            }
        }
    }
    colors = all;
    if (floor_ == 1) { unseen(1); in_the_dark(); }
    for (i = 0; i < (s32)N(shot); i++) if (shot[i].on) {
        const shot_t *s = &shot[i];
        if (s->side && s->gun) { const u32 was = colors; colors = both(colors, ICE_TINT); draw((u32)(E_AIR + min_(3, (150 - s->left) / 9)), s->x, s->y, MUST); colors = was; }
        else if (s->side) draw((u32)((s->side == 1 ? E_THEIRS : E_NEEDLE) + ((s->turn + 8) >> 4 & 15)), s->x, s->y, MUST);
        else if (s->gun == ROCKET) draw((u32)(E_MISSILE + ((s->turn + 8) >> 4 & 15)), s->x, s->y, MUST);
        else if (s->gun == PUMP) draw((u32)(E_AIR + min_(3, (AIR_LASTS - s->left) / 9)), s->x, s->y, MUST);
        else draw((u32)(E_BULLET + ((s->turn + 4) >> 3 & 31)), s->x, s->y, LIGHT | MUST);
    }
    for (i = 0; i < FXS; i++) if (fx[i].on && !fx[i].back && fx[i].t >= 0) draw_fx(&fx[i]);
    if (floor_ != 1) unseen(floor_);
    if (floor_ == 4) street_front();
    for (i = 0; i < (s32)N(label); i++) if (label[i].t < 45) draw(label[i].image, label[i].x, label[i].y - min_(label[i].t, 24) * F(.6), MUST);
    if (floor_ < 4 && g.stairs < 0 && BELOW[floor_] >= 0) draw(W_DOWN, F(486), (floor_ * FLOOR + 84) << 16, 0);
    if (floor_ < 4 && g.stairs < 0 && ABOVE[floor_] >= 0) draw(W_UP, F(272), (floor_ * FLOOR + 174) << 16, 0);
    for (i = 0; i < (s32)N(flung); i++) if (flung[i].on) at_the_glass(&flung[i]);
    hud();
}
static void riding(void)
{
    him_riding();
    if (g.ride < 100) words(g.title, 160, 14);
    if (g.demo && !watch && g.t / 40 % 2) words(PADS & PAD_THERE ? B_START : B_PAD, 160, 226);
    if (g.paused) words(B_PAUSED, 160, 110);
}
static void sum(u32 n, s32 x, s32 y, u32 digits)    /* Its last digit ends at x; with commas */
{
    s32 k = 0;
#define PUT_(c) do { u32 im_ = digits + (c); x -= 16; draw_at(im_, x + (s16)IMAGES[4 * im_ + 3] - (s16)IMAGES[4 * digits + 3], y + ((s32)IMAGES[4 * im_ + 3] >> 16) - ((s32)IMAGES[4 * digits + 3] >> 16), STILL | MUST); } while (0)       /* An image has no empty edges */
    do { u32 q = n / 10; if (k == 3 || k == 6) PUT_(10); PUT_(n - 10 * q); n = q; k++; } while (n);
#undef PUT_
}
static void typed(u32 image, s32 x, s32 y, s32 letters)       /* From the left, and a cover on what isn't typed yet */
{
    s32 w = wide(image), k = 16 * letters;
    if (letters <= 0) return;
    draw_at(image, x, y, STILL | MUST); if (k < w) block_(x + k, y, w - k, (s32)(IMAGES[4 * image + 1] >> 16) + 1, 0x030305, 16, STILL);
}
static void the_bill(void)
{
    s32 i, t = (s32)g.typed, paid = g.score >= g.total ? max_(0, min_(60, t - (s32)g.pays)) : 0;
    for (i = 0; i < bills; i++) {
        s32 y = !i ? 40 : i == bills - 2 ? 354 : i == bills - 1 ? 380 : 54 + 26 * i, x = 40 + wide(bill[i].image) + 14; u32 n = bill[i].cost;
        if (t < (s32)bill[i].at) break;
        if (i == bills - 2) block_(40, 346, 560, 2, 0xE8DCB8, 16, STILL);
        typed(bill[i].image, 40, y, t - (s32)bill[i].at + 1);
        if (t < (s32)bill[i].ends) break;
        if (!i) { u32 who = g.deaths > 1 ? B_AGAIN : B_YOU; draw_at(who, 600 - wide(who), y, STILL | MUST); continue; }
        if (bill[i].n) { s32 w = bill[i].n > 99 ? 48 : bill[i].n > 9 ? 32 : 16; sum((u32)bill[i].n, x + w, y, B_PALE); draw_at(B_PALE + 11, x + w + 16, y + ((s32)IMAGES[4 * (B_PALE + 11) + 3] >> 16) - ((s32)IMAGES[4 * B_PALE + 3] >> 16), STILL | MUST); sum((u32)bill[i].each, x + w + 96, y, B_PALE); }
        if (i == bills - 1) n -= g.total / 60 * (u32)paid + g.total % 60 * (u32)paid / 60;
        sum(n, 600, y, B_GOLD);
    }
    if (t >= (s32)g.closes) { u32 last = g.mode == FARE ? g.score >= g.total ? B_REFUND : B_LATER : g.mode == OVER ? B_DECLINED : g.deaths > 1 ? B_LOYAL : B_THANKS; typed(last, 320 - wide(last) / 2, 412, t - (s32)g.closes + 1); }
    if (t >= (s32)g.done) { u32 last = (t - (s32)g.done) / 50 % 2 ? B_START : g.mode == FARE ? B_NEXT : g.mode == OVER ? B_OVER : B_DOUBLE; draw_at(last, 320 - wide(last) / 2, 442, STILL | MUST); }
}
static u32 pick;                                    /* Which of these, on the title */
#define PICK_N          6
#define PICK_WATCH      5                           /* The game plays itself, all of it, and he can't die */
static const struct { u16 image; s16 x, y; } PICKS[PICK_N] = { { B_HOSPITAL, 112, 420 }, { B_STYX, 340, 420 }, { B_ROAD, 550, 420 }, { B_BURNING, 127, 446 }, { B_WORKS, 384, 446 }, { B_WATCH, 577, 446 } };
static void name(void)                              /* The title: he crosses the Styx, smokes and shoots with his fingers, and a pill turns behind him */
{
    s32 t = (s32)(g.t - g.since), k, y = si(t * 3 / 2) * 3 >> 17; u32 start = PADS & PAD_THERE ? B_START : B_PAD;
    draw_at(E_NAME, 320 - wide(E_NAME) / 2, 30 + (si(t) >> 15), STILL | MUST);
    for (k = 0; k < 26; k++) {                      /* Light on the water: longer and faster the nearer it is */
        s32 near_ = 3 + k * k / 9, v = 376 + near_ + k, w = 14 + 3 * k, x = (k * 211 + t * (4 + k) / 9) % (640 + w) - w, dim = 3 + (si(t * 2 + k * 57) + 65536) * 5 / 131072;
        if (x < 0) { w += x; x = 0; }
        if (x + w > 640) w = 640 - x;
        block_(x, v, w, k > 14 ? 2 : 1, k % 5 ? 0x2C5A54 : 0x6A3A2C, (u32)dim, STILL);
    }
    draw(E_TITLE_BOAT, F(160), F(202) + y * 32768, STILL | MUST); draw((u32)(E_TITLE_MAN + t / 3 % TITLE_MEN), F(160), F(196) + y * 32768, STILL | MUST); draw(E_TITLE_SIDE, F(160), F(202) + y * 32768, STILL | MUST);
    draw(E_LAMP + (u32)(t / 5 % 7 == 0), F(290), F(161) + y * 32768, STILL | LIGHT);
    for (k = 0; k < 9; k++) {                       /* From the end of his cigar */
        s32 a = (t + k * 16) % 144, n = cmds; if (t < 144 - k * 16 && a > t) continue;
        draw((u32)(E_FUME + a * FUMES / 144), (300 - a / 5 + (si(a * 3 + k * 40) * (a / 9) >> 16)) * 32768, (175 - a * 3 / 4 + y) * 32768, STILL | MUST); if (n < cmds) cmd[n].alpha = (u8)(11 - a / 15);
    }
    draw_at(B_FARE, 320 - wide(B_FARE) / 2, 112, STILL | MUST);
    if (t / 40 % 2) draw_at(start, 320 - wide(start) / 2, 392, STILL | MUST);
    for (k = 0; k < PICK_N; k++) {                  /* Where to begin: on the water */
        s32 w = wide(PICKS[k].image), x = PICKS[k].x - w / 2, v = PICKS[k].y, n, me = k == (s32)pick;
        if (me) block_(x - 8, v - 1, w + 16, 27, 0x784F17, (u32)(12 + (si(t * 6) >> 15)), STILL);
        n = cmds; draw_at(PICKS[k].image, x, v, STILL | MUST); if (!me && n < cmds) cmd[n].alpha = 11;
    }
}
#include "charon_waders.h"
#include "charon_lab.h"
#include "charon_road.h"
#include "charon_works.h"
#include "charon_backdrop.h"
#include "charon_city.h"
#include "charon_dawn.h"
#include "charon_walkway.h"
#include "charon_ferry.h"
static s32 road_flash(void) { return road.flash; }
static s32 fallen(void) { return river.sinks ? ++river.sinks : 0; }
static void styx_again(void)                        /* Paid: he is back in the boat where he fell */
{
    s32 gone = river.gone;
    river_begin(); g.mode = CROSSES; g.since = g.t - (u32)gone; g.health = HEALTH; g.safe = 120; g.aim = 0; g.recoil = 99; g.lethe = g.lyssa = g.kills = g.chain = 0; says(W_AGAIN, F(160), F(110));
}
static void screen(void)                            /* Black, with words */
{
    s32 n = (s32)(g.t - g.since);
    if (g.mode == TITLE) { name(); return; }
    if (g.mode != CLEAR) { the_bill(); return; }
    words(g.way == 2 ? B_CLEAR3 : g.way ? B_CLEAR2 : B_CLEAR, 160, 70);
    if (n > 40) { words(B_OWE, 160, 116); number(g.score, 139, 126); }
    if (n > 60) { words(g.way == 2 ? B_SIX : B_OVER, 160, 160); if (g.t / 30 % 2) words(B_START, 160, 200); }
}

static u16 band[BANDS];
static s32 fits(s32 y, s32 h, s32 cost, s32 most) { s32 i, e = (y + h - 1) >> 3; for (i = y >> 3; i <= e; i++) if (band[i] + cost > most) return 0; return 1; }
static void takes(s32 y, s32 h, s32 cost) { s32 i, e = (y + h - 1) >> 3; for (i = y >> 3; i <= e; i++) band[i] = (u16)(band[i] + cost); }
/* On Lethe the building sways, and all that is in it: each line of the screen goes to the side by its own number of dots, at most SWAY */
#define SWAY            6
#define SWAY_FULL       48                          /* Pictures until it does so fully, and until it has stopped */
static s32 sway;
/* And after an explosion a wave goes up and down the picture from where it was, three screens a second. Not on Lethe as well */
#define SHOCK           7                           /* Dots to the side, at most */
#define SHOCK_WIDE      48                          /* Lines on each side of where it is */
static struct { s32 t, y; } shock;                  /* Pictures since it, -1 for none; its line on the screen */
static void shocks(s32 y0)
{
    s32 i; shock.t = -1;
    if (g.mode >= BILL || g.ride || g.lids || sway) return;
    for (i = 0; i < FXS; i++) { const fx_t *f = &fx[i]; if (f->on && f->image == E_GLOW && f->ticks == BLAST_LASTS && (shock.t < 0 || f->t < shock.t)) { shock.t = f->t; shock.y = (y0 + 2 * mul(f->y, g.z)) >> 16; } }
}
static void waves(void)                             /* For the list that has just been loaded, before its first line is looked for */
{
    s32 y;
    if (shock.t >= 0) {
        const s32 strong = (BLAST_LASTS - shock.t) * (SHOCK - 1) * 256 / (SHOCK_WIDE * BLAST_LASTS);
        SE_PUT(0x74, 0);
        for (y = 0; y < 480; y++) { const s32 d = abs_(y - shock.y) - 12 * shock.t, e = SHOCK_WIDE - abs_(d); SE_PUT(0x78, e > 0 ? (u32)((e * strong >> 2) * (si(5 * d) >> 4) >> 18) : 0); }
        return;
    }
    if (!sway) return;
    SE_PUT(0x74, 0);
    for (y = 0; y < 480; y++) SE_PUT(0x78, (u32)(sway * (3 * si(y + (s32)g.t * 2) + si(3 * y - (s32)g.t * 3)) >> 21));
}
typedef struct { s16 x, y, w, h; s32 l, t; } box_t;
static box_t box[N(cmd)];
static void place(s32 i, s32 x0, s32 y0)            /* Where it is on the screen; w is 0 if it isn't */
{
    cmd_t *c = &cmd[i]; box_t *b = &box[i]; u32 size = c->how & SOLID ? (u32)(c->h - 1) << 16 | (c->w - 1u) : IMAGES[4 * c->image + 1];
    s32 z = c->how & STILL ? F(1) : g.z, l = c->x * z, t = c->y * z, zx = z, zy = z, r, e, x, y, shut = c->how & TOP ? 0 : 320 * g.lids >> 8;      /* What the lift's doors hide isn't drawn */
    if ((sway || shock.t >= 0) && !(c->how & STILL)) shut = -SHOCK;    /* So that no edge of it comes into the picture */
    if (!(c->how & STILL)) { l += x0; t += y0; }
    if (c->how & SIZED) { zx = (z >> 8) * c->w; zy = (z >> 8) * c->h; }
    if (c->how & TURN) {                            /* l and t: its anchor. The box is as large as what its corners need */
        u32 o = IMAGES[4 * c->image + 3]; s32 p = mul(zx, co(c->angle)), q = mul(zx, si(c->angle)), x1 = (s16)o, y1 = (s32)o >> 16, x2 = x1 + (s32)(size & 0xFFFF) + 1, y2 = y1 + (s32)(size >> 16) + 1;
        l = c->ax * z; t = c->ay * z; if (!(c->how & STILL)) { l += x0; t += y0; }
        b->l = l; b->t = t; r = l + max_(p * x1, p * x2) - min_(q * y1, q * y2); e = t + max_(q * x1, q * x2) + max_(p * y1, p * y2); l += min_(p * x1, p * x2) - max_(q * y1, q * y2); t += min_(q * x1, q * x2) + min_(p * y1, p * y2);
    } else { b->l = l; b->t = t; r = l + (s32)((size & 0xFFFF) + 1) * zx; e = t + (s32)((size >> 16) + 1) * zy; }
    if (c->foot) e = min_(e, c->foot << 16);
    if (i < dims) { l = max_(l, (dim_x - POOL) * 65536); t = max_(t, (dim_y - POOL) * 65536); r = min_(r, (dim_x + POOL) * 65536); e = min_(e, (dim_y + POOL) * 65536); }
    x = max_(shut, (l + 32767) >> 16); y = max_(0, (t + 32767) >> 16); b->x = (s16)x; b->y = (s16)y;
    b->w = (s16)(min_(640 - shut, (r + 32767) >> 16) - x); b->h = (s16)(min_(480, (e + 32767) >> 16) - y);
    if (b->w <= 0 || b->h <= 0) b->w = 0;
}
static u32 sharp;                                   /* 1: nothing is smooth. Z while the game is held, to compare */
static s32 clocks(s32 i)                            /* That it takes of a line, about; turned, some of its texels have to be waited for, the more the smaller it is */
{
    s32 w = box[i].w;
    if (!(cmd[i].how & SOLID) && IMAGES[4 * cmd[i].image + 2] >> 22 & 1) w += w >> 4;      /* Smooth */
    return (cmd[i].how & TURN ? w + w * 96 / max_(32, cmd[i].w) : w) + 12;
}
static void dark(s32 n) { if (n > 0) block_(0, 0, 640, 480, 0x000000, (u32)(min_(256, n) >> 4), STILL | MUST); }       /* n of 256 */
static void on_the_styx(void)                       /* He stands in the boat, his back to us */
{
    corner_t c = styx_at(0, 31, 520); s32 i, x, y; u32 hit = g.lit > 0 ? HIT : 0;
    styx_spot(&c, &x, &y); river_draw(0);
    if (river.sinks) draw_sized((u32)(HERO_DIES + min_(HIS_FALL - 1, river.sinks * 3 / 5)), x, y, STILL | MUST, HE_IS, HE_IS);
    else if (g.safe <= 0 || g.safe / 4 % 2 == 0 || g.lit > 0) {
        if (styx.lamp < 256) { u32 c = (u32)(64 + styx.lamp / 4); colors = c << 16 | c << 8 | c; }
        g.go = -1; turns(); draw_sized(his_legs(), x, y, STILL | MUST | hit, HE_IS, HE_IS); draw_sized(his_top(), x, y, STILL | MUST | hit, HE_IS, HE_IS); colors = 0x808080;
    }
    river_draw(1);
    for (i = 0; i < FXS; i++) if (fx[i].on && fx[i].t >= 0) draw((u32)(fx[i].image + fx[i].t / fx[i].ticks), fx[i].x, fx[i].y, STILL | (fx[i].light ? LIGHT : 0));
    for (i = 0; i < (s32)N(label); i++) if (label[i].t < 45) draw(label[i].image, label[i].x, label[i].y - min_(label[i].t, 24) * F(.6), STILL | MUST);
    hud(); dark(river.dark);
}
static void tinted(void)                            /* What all that he sees is tinted with */
{
    colors = 0x808080;
    if (beamed(g.x, g.y)) colors = 0x3666AD;        /* As on a film */
    else if (g.lyssa > 0) { s32 q = (s32)g.t % 44, beat = q < 9 ? 9 - q : 0; colors = (u32)(0x90 + 6 * beat) << 16 | 0x5050; }
    else if (g.lethe > 0) colors = (u32)(0x80 + (si((s32)g.t * 2) >> 11)) << 16 | (u32)(0x80 + (si((s32)g.t * 2 + 85) >> 11)) << 8 | (u32)(0x80 + (si((s32)g.t * 2 + 170) >> 11));
    if (g.drowsy > 0 && g.mode == PLAYS) { const u32 k = (u32)(0x80 - min_(64, min_(g.drowsy, 170 - g.drowsy + 8) * 2)); colors = both(colors, (k + 8) << 16 | (k - 8) << 8 | (k + 16)); }      /* It gets dim */
    if (ON_ROAD && road_flash() && g.mode < BILL) colors = 0x808080 + 0x0E1012 * (u32)road_flash();         /* Lightning */
}
#define PARTS(image)    ((image)[2] >> 24 & 1)      /* It is a picture of people: its first word leads to its two parts. See in_two() in charon_game_image.py */
static s32 parts_of(const cmd_t *c) { const u32 *image = &IMAGES[4 * c->image]; return c->how & SOLID || !PARTS(image) || !((const u32 *)image[0])[1] ? 1 : 2; }
/* s is the whole of it. Each part gets that of the box where it is, and where that is in its own texels; both have a row of the other, so nothing is to be seen where they meet */
static sprite_t *in_parts(sprite_t *s, const cmd_t *c, const box_t *b, const u32 *image)
{
    const u32 *p = (const u32 *)image[0]; const sprite_t all = *s; const s32 W = (s32)(image[1] & 0xFFFF) + 1, H = (s32)(image[1] >> 16) + 1, cut = p[1] ? (s32)p[4] : H, flip = image[2] >> 31;
    const s32 z = c->how & STILL ? F(1) : g.z, zx = c->how & SIZED ? (z >> 8) * c->w : z, zy = c->how & SIZED ? (z >> 8) * c->h : z, v = (s32)all.v0, u = flip ? (W << 16) - 1 - (s32)all.u0 : (s32)all.u0, a = flip ? -(s32)all.a : (s32)all.a; s32 i;
    for (i = 0; i < (p[1] ? 2 : 1); i++) {
        const s32 w = (s32)(p[2 + i] & 0xFFFF), at = (s32)(p[2 + i] >> 16), x = flip ? W - at - w : at, top = i ? cut - 1 : 0, h = p[1] ? (i ? H - cut + 1 : cut + 1) : H;
        const s32 x0 = max_(b->x, (b->l + x * zx + 32767) >> 16), x1 = min_(b->x + b->w, (b->l + (x + w) * zx + 32767) >> 16), y0 = i ? max_(b->y, (b->t + cut * zy + 32767) >> 16) : b->y, y1 = i || !p[1] ? b->y + b->h : min_(b->y + b->h, (b->t + cut * zy + 32767) >> 16);
        if (x0 >= x1 || y0 >= y1) continue;
        *s = all; s->xy = XY(x0, y0); s->box = SIZE(x1 - x0, y1 - y0); s->tex_adr = p[i]; s->tex_size = SIZE(w, h); s->tex_row = all.tex_row + (u32)((w + 7) & ~7);
        s->u0 = (u32)(u + (x0 - b->x) * a - x * F(1)); if (flip) s->u0 = (u32)((w << 16) - 1) - s->u0; s->v0 = (u32)(v + (y0 - b->y) * (s32)all.d - top * F(1)); s++;
    }
    return s;
}
static void make_list(sprite_t *s)
{
    s32 i, n = 0, must = 0, cx, cy, x0, y0, step_;
    cmds = dims = 0; dye = 0; tinted();
    view(); cx = view_x; cy = view_y;
    if (g.mode == SPANS) { colors = 0x808080; on_the_span(); cx = view_x; cy = view_y; } else if (g.mode == ROWS) { colors = 0x808080; on_the_ferry(); } else if (g.mode == CROSSES) { colors = 0x808080; on_the_styx(); } else if (g.mode >= BILL) { colors = 0x808080; screen(); } else if (g.ride) riding(); else {
        if (g.ker) { u32 f = (u32)max_(0, 128 - (s32)g.ker * 2); colors = f << 16 | f << 8 | f; }      /* It gets dark */
        scene(); colors = 0x808080;
        if (g.ker > 24) words(B_KER1, 160, 90);
        if (g.ker > 74) words(ON_ROAD ? B_KER3 : B_KER2, 160, 112);
    }
    if (g.lids) lids();
    if (g.mode >= BILL || g.ride || g.lids) sway = 0; else sway = g.lethe > 0 ? min_(SWAY_FULL, sway + 1) : max_(0, sway - 1);
    cx += mul(g.shake, co((s32)g.t * 98)); cy += mul(g.shake, si((s32)g.t * 127));
    x0 = F(320) - 2 * mul(cx, g.z); y0 = F(240) - 2 * mul(cy, g.z);
    step_ = 0x40000000 / (g.z >> 2);                                                     /* Texels a dot */
    shocks(y0);
    for (i = 0; i < BANDS; i++) band[i] = 0;
    for (i = 0; i < cmds; i++) {
        place(i, x0, y0);
        if (box[i].w && cmd[i].how & MUST) { must += parts_of(&cmd[i]); if (!(cmd[i].how & SIZED)) takes(box[i].y, box[i].h, clocks(i)); }
    }
    for (i = cmds - 1; i >= 0; i--) if ((cmd[i].how & (SIZED | MUST)) == (SIZED | MUST) && box[i].w) {       /* The heads get what the lines have left: in a big crowd they swell less */
        cmd_t *c = &cmd[i]; s32 k;
        for (k = 0; k < 4 && c->w > 256 && !fits(box[i].y, box[i].h, clocks(i), LINE_MOST); k++) { c->w = (u16)((c->w + 256) >> 1); c->h = (u16)((c->h + 256) >> 1); resize(c); place(i, x0, y0); }
        if (box[i].w) takes(box[i].y, box[i].h, clocks(i)); else must -= parts_of(c);
    }
    for (i = cmds - 1; i >= 0 && n < MOST; i--) {
        cmd_t *c = &cmd[i]; box_t *b = &box[i]; const u32 *image; s32 a, d, k;
        if (!b->w) continue;
        k = parts_of(c);
        if (c->how & MUST) { if (n + k > MOST) break; must -= k; }
        else {
            s32 most = LINE_MOST, m;
            if (c->image == E_GLOW && !(c->how & SOLID)) { most = LIGHT_MOST; for (m = 0; m < 4 && b->w && !fits(b->y, b->h, clocks(i), most); m++) { c->w = c->h = (u16)(c->w * 3 >> 2); resize(c); place(i, x0, y0); } if (!b->w) continue; }
            if (n + must + k > MOST || !fits(b->y, b->h, clocks(i), most)) { g.dropped++; continue; } takes(b->y, b->h, clocks(i)); }
        s->xy = XY(b->x, b->y); s->box = SIZE(b->w, b->h); s->color = c->how & HIT ? MIX(6) | COLOR(c->alpha, 0xFFFFFF) : COLOR(c->alpha, c->tint);
        if (c->how & SOLID) { s->ctrl = SPR_SOLID | (c->how & TOP ? SPR_PRI(2) : 0); s->tex_size = s->box; s->tex_adr = 0; s->tex_row = 0; s->u0 = s->v0 = 0; }
        else {
            image = &IMAGES[4 * c->image]; a = d = c->how & STILL ? F(1) : step_;
            if (c->how & SIZED) { s32 z = (c->how & STILL ? F(1) : g.z) >> 8; a = 0x40000000 / (z * c->w >> 2); d = 0x40000000 / (z * c->h >> 2); }
            s->ctrl = (image[2] >> 28 & 1 ? SPR_ARGB8888 : image[2] >> 29 & 1 ? SPR_ARGB1555 : SPR_IDX8) | SPR_AFFINE | (c->how & LIGHT ? SPR_ADD : 0) | (image[2] >> 30 & 1 ? SPR_BLOCK : 0) | (g.mode == ROWS ? FERRY_PRI(c->image) : 0) | (sharp ? 0 : SPR_LOOK(image[2] >> 22)); s->tex_adr = image[0]; s->tex_size = image[1]; s->tex_row = ROW(image[2] & 0xFFFF, (image[2] >> 16 & 63) + c->dye);
            s->u0 = (u32)mul(b->x * 65536 + 32768 - b->l, a); s->v0 = (u32)mul((b->y << 16) + 32768 - b->t, d); s->a = (u32)a; s->d = (u32)d; s->b = s->c = 0;
            if (c->how & TURN) {
                s32 p = mul(a, co(c->angle)), q = mul(a, si(c->angle)), x = b->x * 65536 + 32768 - b->l, y = (b->y << 16) + 32768 - b->t;
                s->a = s->d = (u32)p; s->b = (u32)q; s->c = (u32)-q; s->u0 = (u32)(mul(x, p) + mul(y, q) - (s16)image[3] * F(1)); s->v0 = (u32)(mul(y, p) - mul(x, q) - ((s32)image[3] >> 16) * F(1));
            } else if (image[2] >> 31) { s->u0 = (((image[1] & 0xFFFF) + 1) << 16) - 1 - s->u0; s->a = (u32)-a; }
        }
        if ((sway || shock.t >= 0) && !(c->how & STILL)) s->box |= BOX_WAVE;
        if (!(c->how & SOLID) && PARTS(&IMAGES[4 * c->image])) { sprite_t *e = in_parts(s, c, b, &IMAGES[4 * c->image]); n += e - s; s = e; continue; }
        s++; n++;
    }
    if (must > 0) g.dropped += 1000;
    s->ctrl = SPR_END;
}

/* ---- All of it, once a picture ---- */
static void to_title(void) { watch = 0; begin(); wake(F(140), F(130)); g.demo = g.paused = 0; g.mode = TITLE; g.since = g.t; g.idle = 0; }
static u32 turn_;                                   /* Whose turn it is: the demonstration begins in another place each time, in the game's order */
enum { TURN_BASEMENT, TURN_HOSPITAL, TURN_WALKWAY, TURN_RIVER, TURN_ROAD, TURN_RIVER2, TURN_WORKS, TURNS };
static void to_demo(u32 n)
{
    watch = 0; begin(); wake(F(140), F(130));
    if (n == TURN_BASEMENT) wake_below(); else if (n == TURN_WALKWAY) span_begin(0); else if (n == TURN_RIVER) to_styx(); else if (n == TURN_WORKS) works_begin(); else if (n == TURN_ROAD) road_begin(); else if (n == TURN_RIVER2) { road_begin(); g.demo = 1; to_styx(); }
    g.demo = 1; g.since = g.t; seed += now_;        /* Not twice the same */
}
static u32 pads_were;
#define CROSS           (PAD_UP | PAD_DOWN | PAD_LEFT | PAD_RIGHT)
static void start_at(u32 n)                         /* What the title offers: the hospital, the Styx, the road, the Styx again, the makers' building */
{
    begin(); g.demo = 0; g.idle = 0; watch = n == PICK_WATCH;
    if (watch) { wake_below(); g.demo = 1; return; }
    if (n == 4) { works_begin(); return; }
    if (n < 2) wake_below(); else road_begin();
    if (n & 1) to_styx();
}
static u32 aimed(u32 s)                             /* The right stick shoots to where it points, one of eight ways, as the four buttons do */
{
    s32 x = (signed char)(s >> 16), y = (signed char)(s >> 24), w = abs_(x), h = abs_(y);
    if (w * w + h * h < 48 * 48) return 0;
    return (h * 5 > w * 2 ? y < 0 ? PAD_X : PAD_B : 0) | (w * 5 > h * 2 ? x < 0 ? PAD_Y : PAD_A : 0);
}
static void press(void)
{
    u32 now = PADS & 0xFFFF, on = now & ~pads_were & 0xFFF;                 /* on: what goes down in this picture */
    pads_were = now; g.held = g.pad;
    if (now & PAD_STICKS && g.mode != TITLE) now |= aimed(STICKS);
    if (g.mode == TITLE) {
        if (on & PAD_SELECT) pick = 1;
        if (on & PAD_R) pick = 2;
        if (on & PAD_L) pick = 3;
        if (on & ~CROSS) { start_at(pick); now = on = 0; }
        else if (on & (PAD_UP | PAD_DOWN)) pick = pick < 3 ? pick + 3 : pick - 3;
        else pick = (pick + (on & PAD_RIGHT ? 1 : 0) + (on & PAD_LEFT ? PICK_N - 1 : 0)) % PICK_N;
        if (now & 0xFFF) g.idle = 0;
        else if (g.mode == TITLE && ++g.idle >= TITLE_LASTS) { pick = 0; to_demo(turn_); turn_ = (turn_ + 1) % TURNS; }
    } else if (now & 0xFFF) { if (g.demo && on) { to_title(); now = on = 0; } g.idle = 0; }                 /* From the demonstration to the title, where he can choose */
    else if (g.mode != CROSSES && ++g.idle > 1800 && !g.demo) to_title();   /* A crossing ends by itself */
    if (g.demo && !watch && !g.ride && !(OPTION(1) >> 18 & 1) && (g.t >= DEMO_LASTS || g.mode == CLEAR || (g.mode == FARE && g.t - g.since > 300)) && g.mode != BILL) to_title();
    g.pad = g.demo ? (g.mode == SPANS ? span_demo() : g.mode == ROWS ? PAD_RIGHT : g.mode == PLAYS && !g.ride ? demo_pad() : g.mode == CROSSES ? (g.t / 90 % 4 == 0 ? PAD_LEFT : g.t / 90 % 4 == 2 ? PAD_RIGHT : 0) : 0) : now;
    if (g.out > 0) g.pad = (g.pad & 0xFF0) | PAD_DOWN;
    if (!g.demo && (g.mode == PLAYS || g.mode == CROSSES || g.mode == SPANS || g.mode == ROWS) && on & PAD_START) g.paused ^= 1;
    if (g.paused && on & PAD_SELECT) sharp ^= 1;
}
static void setup(void)
{
    s32 i, f; u32 n;
    for (i = 0, f = 0; f < 7; f++) { while (i < THING_N && THING[i].sort < f * FLOOR * 16) i++; sort_at[f] = i; }
    sort_at[6] = THING_N; mood = 32768u << 16 | 128u << 8 | 9u << 4;
    to_title(); ride_setup(); behind.tables = 1; if (OPTION(1) >> 18 & 1) to_demo(TURN_HOSPITAL);
    if (OPTION(1) & 255) g.demo = 1;                /* A room to begin in: he plays there by himself */
    if (OPTION(1) & 255) { const room_t *r = &ROOM[(OPTION(1) & 255) - 1]; s32 arm = (s32)(OPTION(1) >> 8 & 255); wake((r->x0 + r->x1) << 15, (r->y1 - 30) << 16); g.arm = arm ? arm : REPEATER; g.ammo = GUN[g.arm].shots; }
    title(B_TITLE); if (OPTION(1) >> 16 & 1) { g.ride = 1; g.lids = 256; title(B_RIDE); } g.later = 1;
    if (OPTION(1) >> 21 & 1) { g.demo = 0; wake(KER_X, KER_Y + F(24)); g.beaten = 3; g.score = 12000; }                       /* At the Ker */
    if (OPTION(1) >> 23 & 1) { g.demo = 0; g.asks = ASKS_AFTER - 20; g.health = 8; title(0); }  /* Left standing, in a torn shirt */
    if (OPTION(1) >> 22 & 1) { g.demo = 0; to_styx(); g.score = 12000; fare(); }                 /* At the fare */
    if (OPTION(1) >> 20 & 1) { g.demo = 0; if (!(OPTION(1) & 255) && OPTION(1) >> 8 & 1) road_begin(); if (OPTION(1) >> 9 & 127) { to_tunnel(); g.since = g.t - (OPTION(1) >> 9 & 127) * 60; } else to_styx(); }      /* On the Styx; with bit 8 and no room the second time, and with a time in the tunnel, so many seconds of it over */
    if (OPTION(1) >> 19 & 1) { title(0); g.news_t = 80; }                                      /* An announcement */
    if (OPTION(1) >> 24 & 1) { s32 x; g.demo = !(OPTION(1) >> 28 & 1); road_begin(); x = (s32)(OPTION(1) >> 25 & 7) * 130 + 40; g.x = g.cx = U(x); if (OPTION(1) >> 30 & 1) { road.wave = N(WAVE); lab_comes(); if (OPTION(1) >> 8 & 255) { lab.x = LAB_HOME; lab.v = 0; lab.hp = (s32)(OPTION(1) >> 8 & 255); lab_is(LAB_STANDS); } } view(); field_begin(); }       /* On the road, and how far along it; whether he is steered; and bit 30: the boss comes */
    if (OPTION(1) >> 31) { s32 x = (s32)(OPTION(1) >> 25 & 7) * 130 + 60; g.demo = !(OPTION(1) >> 28 & 1); works_begin(); g.x = g.cx = U(x); g.y = g.cy = U(WORKS_Y + 214); for (i = 0; i < MACHINES; i++) if (OPTION(1) >> (8 + i) & 1) { works.hp[i] = 0; works.left--; } if (OPTION(1) >> 13 & 1) works.wave = N(SHIFT); view(); field_begin(); }      /* In the makers' building, how far along it, which machines have been stopped, and whether everybody has been */
    if ((OPTION(1) >> 24 & 0x8F) == 8) { g.demo = 1; span_begin(OPTION(1) >> 8 & 1); title(0); }                     /* On the walkway between the two buildings: bit 27 without the road or the works */
    if (OPTION(1) >> 29 & 1) g.lethe = LETHE_LASTS;                                              /* On Lethe */
    if (OPTION(1) >> 17 & 1) { g.hits[0] = 7; g.hits[1] = 12; g.hits[2] = 3; g.heads = 9; g.lethes = g.effects = 1; g.score = 24680; charge(); }      /* A bill with all its lines */
    for (n = OPTION(0); n; n--) { press(); step(); view(); }
    g.later = 0;
}
#define PILL_HIGH       1500
static const u32 *back_is;
static struct { s32 want, is; u32 flow, flows; } dawn;       /* How light the river's sky should be, of 128, and how light it is, and one more: 0, it isn't there; and which of the four pictures of what runs should be there, and is */
static void backdrop(const u32 *of)                 /* Behind the triangles, if it isn't there yet: while the engine is off, nobody sees it change */
{
    u32 i;
    if (back_is == of) return;
    back_is = of; dawn.is = 0; TE_PUT(TE_BACK_ADR, 0); for (i = 0; i < 240; i++) TE_PUT(TE_BACK_DAT, of[i]);
}
static u32 dimmed(u32 c, u32 l) { return ((c & 0xFF00FF) * l >> 7 & 0xFF00FF) | ((c & 0xFF00) * l >> 7 & 0xFF00); }
static void dawn_sky(void)                          /* When the picture that it belongs to has just begun, as behind_colors(): the sky's lines, and the colours of what stands in the water */
{
    u32 i;
    if (behind.tables < 4 || g.mode != ROWS) return;
    if (RIDE->fall != 255 && dawn.flow != dawn.flows) { dawn.flows = dawn.flow; TE_PUT(TE_TEX_NUM, RIDE->fall); TE_PUT(TE_TEX_DAT, RIDE->texture[RIDE->fall + dawn.flow]); }
    if (dawn.want + 1 == dawn.is) return;
    dawn.is = dawn.want + 1; TE_PUT(TE_BACK_ADR, 0); for (i = 0; i < 480; i++) TE_PUT(TE_BACK_DAT, dimmed(RIDE->line[i], (u32)dawn.want));
    TE_PUT(TE_PAL_ADR, 0); for (i = 0; i < RIDE->colors; i++) TE_PUT(TE_PAL_DAT, dimmed(RIDE->color[i], (u32)dawn.want));
}
#define ON_STREET       (ON_ROAD && g.mode < BILL)
static u32 three(void) { return NO_3D ? 0 : g.ride || g.mode == TITLE || g.mode == CROSSES ? 1 : g.mode == SPANS ? 3 : g.mode == ROWS ? 4 + (u32)(g.way & 1) : ON_STREET ? 2 : 0; }        /* What the triangle engine has to draw: nothing, something of 320 x 240, what is behind the road, the city behind the walkway, or what stands in the Styx on the first ride, or on the one after the road */
#ifdef MEASURE
static void measure_camera(void) { measure.next.x = (u32)view_x; measure.next.y = (u32)view_y; measure.next.z = (u32)g.z; measure.next.now = now_; measure.next.shake = (u32)g.shake; measure.next.t = g.t; }
#define WALKS           (ON_TOUR && TOUR[0] >> 1 == LOOKS_ALONG)
static void measure_walk(void)                      /* 3 units further in each picture: view() stops it at the street's ends, and at its top */
{
    u32 k = measure.pictures;
    g.z = k < 280 ? F(1) : F(1.5); g.cx = U(100 + 3 * (s32)(k % 280)); g.cy = U(ROAD_Y); g.shake = 0; g.safe = 9;
}
#endif
static u32 drew;                                    /* The triangle engine has been given a set for the picture that is made now */
static void game_picture(sprite_t *s)
{
    u32 what;
    press(); if (!g.paused) step();
    what = three(); behind.off = what && what != behind.tables && drew;      /* Other textures: it is off for one picture, so that nobody sees them change */
    if (what && !behind.off) {
#ifndef HOST
        while (!(TE_STATE & TE_FREE)) ;             /* The set shown before is still there for a moment */
#endif
        if (what != behind.tables) { if (behind.tables == 3) city_ends(); if (what == 1) { ride_setup(); behind.turns = 0; } else { if (what == 3) city_begin(); else if (what >= 4) { dawn_begin(); dawn.is = 0; dawn.flow = dawn.flows = 0; } else behind_begin(); back_is = 0; } behind.tables = what; if (what >= 4) { dawn.want = ferry_light(); dawn_sky(); } }
    }
    if (!g.ride && g.mode != CROSSES) eye.ride = 0;
    if (!what || behind.off) eye.ride = 0;      /* Nothing is handed over that isn't committed: it would be in the next set (only as it measures without the 3D is there a ride and nothing to draw) */
    else if (g.ride) { backdrop(RIDE_BACK); ride_triangles(RIDE_OF((g.y >> 16) / FLOOR), g.ride); }
    else if (g.mode == CROSSES) { backdrop(STYX_BACK); styx_triangles(); }
    else if (what >= 4) { dawn.want = ferry_light(); dawn.flow = (g.t - g.since) / 5 & 3; dawn_triangles(ferry.x >> 8, g.t - g.since); }
    else if (g.mode == TITLE) { backdrop(TITLE_BACK); pill_triangles((s32)(g.t - g.since), PILL_HIGH); }
    else if (what == 3) city_triangles((g.cx >> 7) - 320 * 256, g.t - g.since, (u32)span.back);
#ifdef MEASURE
    else if (what && WALKS) { measure_walk(); view(); tinted(); behind_triangles(colors); }
#endif
    else if (what) { view(); tinted(); behind_triangles(colors); }
    drew = what && !behind.off;
    make_list(s);
}
#define THREE           (three() && !behind.off)                                 /* The triangle engine draws */
#define THREE_HOW       (!THREE ? 0 : three() == 1 ? TE_CTRL_ON | TE_CTRL_DOUBLE : TE_CTRL_ON)
static void game_show(const sprite_t *s) { TE_PUT(TE_CTRL, THREE_HOW); if (drew) TE_PUT(TE_COMMIT, 1); show_list(s); }       /* Both from the next picture on. The set isn't ended before: if a picture ended while the list is still made, the 3D would be ahead of the sprites */
static u32 say_(u32 which)                          /* The recorded voice, on a drum's; the music steps back for it */
{
    u32 o = SM_VOICE(12);
    SM_PUT(o, SPOKEN[which][0]); SM_PUT(o + 4, SPOKEN[which][1]); SM_PUT(o + 8, 0); SM_PUT(o + 12, SPOKEN_STEP); SM_PUT(o + 16, SPOKEN_LOUD << 16 | SPOKEN_LOUD);
    return 1u << 12;
}
static u32 wind_on;                                 /* The walkway's: the muzak is silent, and nobody speaks */
static void wind_is(u32 on)
{
    u32 i;
    if (on == wind_on) return;
    wind_on = on;
    if (!on) { SM_PUT(SM_KEY_OFF, 3); snd.at = snd.next = 0; for (i = 0; i < TUNED; i++) snd.step[i] = snd.off[i] = 0; return; }
    sound_stop(); snd.taken = 0;
    for (i = 0; i < 2; i++) { u32 o = SM_VOICE(i); SM_PUT(o, WIND[0]); SM_PUT(o + 4, WIND[1]); SM_PUT(o + 8, 3u << 30); SM_PUT(o + 12, SOUND_STEP / (i ? 2 : 3)); SM_PUT(o + 16, i ? WIND_LOUD : WIND_LOUD << 16); }      /* The same one on both sides, but deeper and slower on the left */
    SM_PUT(SM_KEY_ON, 3);
}
static u32 metal;                                   /* The title's music is on */
static void metal_begins(void)                      /* Instead of the hospital's: two voices, one for each side */
{
    u32 i;
    sound_stop();
    for (i = 0; i < 2; i++) { u32 o = SM_VOICE(i); SM_PUT(o, METAL[i]); SM_PUT(o + 4, METAL_LONG); SM_PUT(o + 8, 3u << 30); SM_PUT(o + 12, SOUND_STEP); SM_PUT(o + 16, i ? METAL_LOUD : METAL_LOUD << 16); }
    SM_PUT(SM_KEY_ON, 3); metal = 1; snd.taken = 0;
}
static void metal_ends(void)                        /* The hospital's begins from its first note */
{
    u32 i;
    SM_PUT(SM_KEY_OFF, 3); metal = 0; snd.at = snd.next = 0;
    for (i = 0; i < TUNED; i++) snd.step[i] = snd.off[i] = 0;
}
static void game_sound(void)
{
    if (g.mode == TITLE) { wind_on = 0; if (!metal) metal_begins(); if (fx_on) SM_PUT(SM_KEY_ON, fx_on); fx_on = speaks = 0; return; }
    if (metal) metal_ends();
    wind_is(g.mode == SPANS);
    if (wind_on) { if (fx_on) SM_PUT(SM_KEY_ON, fx_on); fx_on = speaks = 0; return; }
    if (speaks) { snd.taken = 1; fx_on |= say_(speaks - 1); speaks = 0; }
    else if (snd.taken && !g.news_t) { snd.taken = 0; SM_PUT(SM_KEY_OFF, 1u << 12); }                  /* It is over, or he is somewhere else */
    mood = 32768u << 16 | (g.lyssa > 0 ? 166u : g.lethe > 0 ? 84u : 128u) << 8 | (snd.taken ? 5u : g.mode >= BILL || g.ride ? 15u : 9u) << 4 | (g.lyssa > 0) << 3 | (g.lethe > 0 ? 3u : 0u);
    sound_picture(0);
    if (fx_on) SM_PUT(SM_KEY_ON, fx_on);
    fx_on = 0;
}
#ifndef HOST
int main(void)
{
    u32 i, which = 0, seen;
#ifdef MEASURE
    measure_begin();
#endif
    SE_CTRL = 0; SE_PAL_ADR = 0;
    for (i = 0; i < COLORS; i++) SE_PAL_DAT = PALETTE[i];
    SE_SCREEN = SIZE(640, 480); SE_BACKDROP = 0;
    setup(); sound_begin(SOUND, 0); snd.moods = &mood;                                      /* Before the first picture: somebody may make a noise in it */
    game_picture(list[0]); game_show(list[0]);
    SE_IRQ_STATUS = 0xFF; SE_IRQ_ENABLE = SE_IRQ_LIST; seen = loaded; SE_BACKDROP = 0x06060A; SE_CTRL = SE_CTRL_ON;
    irq_on();
    for (;;) {
        while (loaded == seen) ;                    /* The list that was shown last is on chip: the other one is free */
#ifdef MEASURE
        if (measure.pictures) measure_note(ON_TOUR);
        measure.shown = measure.next;
        if (ON_TOUR && measure.pictures > (TOUR[1] ? TOUR[1] : PLACE[TOUR[0] >> 1].pictures)) measure_next(list[which ^ 1]);
        measure.pictures++; measure.seed = seed; measure.mode = g.mode; measure.three = THREE_HOW;
        measure_from();
#endif
        behind_colors(); dawn_sky(); waves();
        if (g.paused) sound_stop(); else game_sound();
        which ^= 1;
        game_picture(list[which]);
#ifdef MEASURE
        measure_to(); measure_camera();
        if (ON_TOUR) { picture_ends(); measure_note(0); measure.shown = measure.next; }
#endif
        seen = loaded;
        game_show(list[which]);
    }
}
#endif
