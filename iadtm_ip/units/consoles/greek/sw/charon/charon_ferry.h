/* Author: Kyle D. Gilsdorf */
/* A ride over the Styx, seen from the side. The first time nothing has gone wrong with the river yet: dawn, still water, nobody. The second time, after the
   road (g.way), it is the same place, its light a little stale; a pipe runs and the water round it glows, and some flowers have wilted.
   Part of charon.c, after charon_walkway.h. He rows while right is held; let go, and the boat glides to a stop. Nothing attacks him.
   All is seen by one camera 2.45 m above the water, 10 m from the boat: art/charon_river.py in charon_preview draws it so.
   Lengths in 1/512 m. The sky, the columns, the temples and the shore are the triangle engine's: charon_dawn.h. */
#define FERRY_WAY       14336                       /* 28 m */
#define FERRY_BOAT      290                         /* Its middle, and its waterline */
#define FERRY_LINE      388
#define FERRY_OARS      24                          /* Pictures of a stroke, 3 ticks each */
#define FERRY_RESTS     12                          /* In this one the blade is out of the water */
#define FERRY_FADES     48
#define FERRY_PRI(i)    ((i) >= E_DAWN_UNDER && (i) < E_DAWN_MIST ? SPR_PRI(1) : (i) >= E_DAWN_CLOUD && (i) < E_DAWN_UNDER ? 0 : SPR_PRI(2))      /* What stands in the water comes between the clouds and the boat, its reflection before theirs */
static struct { s32 x, v, row, left; } ferry;       /* x, v: 256 to 1/512 m; row: of the stroke, in ticks; left: since he is across */

static void ferry_begin(void)
{
    s32 i;
    g.dressed = 1;
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
    for (i = 0; i < FXS; i++) fx[i].on = 0;
    for (i = 0; i < (s32)N(label); i++) label[i].t = 99;
    for (i = 0; i < (s32)N(flung); i++) flung[i].on = 0;
    colors_to(16 * DYE_DAWN, DAWN_PALETTE, 256);
    g.mode = ROWS; g.way = ON_ROAD; g.since = g.t; g.ride = g.lift = g.out = g.ker = g.lids = g.shake = g.lit = g.news_t = 0; g.lethe = g.lyssa = 0; g.gun = g.turned = 0; g.safe = 90; g.afloat = 0; g.recoil = 99;
    ferry.x = ferry.v = ferry.left = 0; ferry.row = 3 * FERRY_RESTS; title(B_STYX);
}
static void ferry_step(void)
{
    s32 i = ferry.row / 3, pulls = i >= 18 || i < 6;
    if (ferry.left) { if (++ferry.left > FERRY_FADES + 30) { colors_to(16 * DYE_DAWN, PALETTE + 16 * DYE_DAWN, 256); fare(); } }
    else if (ferry.x >= FERRY_WAY * 256) ferry.left = 1;
    if ((g.pad & PAD_RIGHT && !ferry.left) || i != FERRY_RESTS) {       /* A stroke that he has begun he ends */
        if (ferry.row % 72 == 54) heard(S_SPLASH, g.cx, g.cy);
        ferry.row = (ferry.row + 1) % (3 * FERRY_OARS); if (pulls) ferry.v += 31;
    }
    ferry.v -= ferry.v / 128 + (ferry.v > 0); ferry.x += ferry.v;
}
static s32 ferry_at(s32 x, s32 by, s32 cam) { return 320 + (s32)(((s64)(x - cam) * by) >> 16); }      /* The column of what is x along; by: 65536 * 640 / 512 / its distance in metres */
static void ferry_put(u32 image, s32 x, s32 y) { draw_at(image, x + DAWN_AT[image - E_DAWN_CLOUD][0], y + DAWN_AT[image - E_DAWN_CLOUD][1], STILL | MUST); }
static void ferry_round(u32 image, s32 by, s32 wide) { s32 x = -(by % wide); for (; x < 640; x += wide) ferry_put(image, x, 0); }
static s32 ferry_light(void)                        /* Of 128. One dark sprite over all won't do: at a dot only those of the front one's PRI are drawn */
{
    s32 t = (s32)(g.t - g.since); return max_(0, min_(128, ferry.left ? 128 - (ferry.left - 30) * 128 / FERRY_FADES : t * 128 / FERRY_FADES));
}
#define FERRY_STALE     0x7B7C77                    /* The second time all has this tint; 128 is as it is */
#define FERRY_WILTED    0x5F4D36
#define FERRY_TAXI      0x80642C                    /* The light of the sign on the boat */
#define FERRY_GREEN     0x1D671A
#define FERRY_HOT       0x67803C
static const struct { s16 x, by, y, image; } FERRY_GLOWS[] = { { 1280, 3045, 294, 0 }, { 14848, 3690, 307, 1 } };      /* Where the water glows: 1/512 m along, its step, the row of what falls in, and which pictures */
static void ferry_glows(s32 cam, s32 t, u32 light)
{
    s32 i, x;
    for (i = 0; i < (s32)N(FERRY_GLOWS); i++) {
        x = ferry_at(FERRY_GLOWS[i].x, FERRY_GLOWS[i].by, cam); if (x < -170 || x > 810) continue;
        colors = both(light, FERRY_GREEN); ferry_put((u32)(E_DAWN_POOL + 8 * FERRY_GLOWS[i].image + (t / 5 & 7)), x, FERRY_GLOWS[i].y); cmd[cmds - 1].alpha = (u8)(14 + (si(t * 3) * 2 >> 16)); ferry_put((u32)(E_DAWN_HALO + FERRY_GLOWS[i].image), x, FERRY_GLOWS[i].y);
        colors = both(light, FERRY_HOT); ferry_put((u32)(E_DAWN_CORE + FERRY_GLOWS[i].image), x, FERRY_GLOWS[i].y);
    }
}
static s32 ferry_taxi(s32 t) { t %= 80; return ferry_light() == 128 && t < 46 && (t < 3 || t > 5); }      /* OFF DUTY: is the sign lit? It has a loose contact */
static void on_the_ferry(void)                      /* What is drawn first is furthest away */
{
    s32 i, x, t = (s32)(g.t - g.since), cam = ferry.x >> 8, bob = si(t * 2 / 3) * 5 >> 18, at[N(DAWN_CLOUD)], view_[N(DAWN_CLOUD)], oar = ferry.row / 3, taxi = ferry_taxi(t); const u32 light = 0x010101 * (u32)ferry_light(), all = g.way ? both(light, FERRY_STALE) : light;
    colors = all;
    for (i = 0; i < (s32)N(DAWN_CLOUD); i++) {      /* They turn as they go by */
        x = DAWN_CLOUD[i][0] - (s32)(((s64)cam * 12 * DAWN_CLOUD[i][1]) >> 16) - (s32)((u32)t * (u32)DAWN_CLOUD[i][2] >> 16); x = (x + 350) % 1340; if (x < 0) x += 1340;
        at[i] = x -= 350; view_[i] = max_(0, min_(DAWN_VIEWS - 1, (x + 200) * DAWN_VIEWS / 1040)); ferry_put((u32)(E_DAWN_CLOUD + i * DAWN_VIEWS + view_[i]), x, 0);
    }
    for (i = 0; i < (s32)N(DAWN_CLOUD); i++) ferry_put((u32)(E_DAWN_UNDER + i * (DAWN_VIEWS / 2) + view_[i] / 2), at[i], 0);
    ferry_round(E_DAWN_MIST, t / 9, 512);
    for (i = 0; i < (s32)N(DAWN_PACE); i++) ferry_round((u32)(E_DAWN_WATER + i), (s32)(((s64)cam * DAWN_PACE[i]) >> 16) + t / 8, 512);
    ferry_put((u32)(E_DAWN_GLITTER + (t / 9 & 3)), 446, 0);
    if (g.way) ferry_glows(cam, t, light);
    for (i = 0; i < (s32)N(DAWN_LILY); i++) { x = ferry_at(DAWN_LILY[i][0], DAWN_LILY[i][1], cam); colors = g.way && i % 7 == 6 ? both(light, 0x433626) : all; if (x > -40 && x < 680) ferry_put((u32)(E_DAWN_LILY + DAWN_LILY[i][3]), x, DAWN_LILY[i][2]); }
    colors = all; ferry_put(E_DAWN_MIRROR, FERRY_BOAT, FERRY_LINE - bob); ferry_put(E_DAWN_BOAT, FERRY_BOAT, FERRY_LINE + bob); ferry_put((u32)(E_DAWN_SIGN + taxi), FERRY_BOAT, FERRY_LINE + bob); ferry_put((u32)(E_DAWN_MAN + oar), FERRY_BOAT, FERRY_LINE + bob);
    ferry_put(E_DAWN_SIDE, FERRY_BOAT, FERRY_LINE + bob); ferry_put((u32)(E_DAWN_OAR + oar), FERRY_BOAT, FERRY_LINE + bob);
    if (taxi) { colors = both(light, FERRY_TAXI); ferry_put(E_DAWN_LAMP, FERRY_BOAT, FERRY_LINE + bob); ferry_put(E_DAWN_LAMP + 1, FERRY_BOAT, FERRY_LINE); colors = all; }
    x = (s32)(((s64)cam * 16384) >> 16); ferry_round(E_DAWN_BANK, x, 640);                                  /* 5 m away: 128 dots to the metre */
    for (i = 0; i < (s32)N(DAWN_FLOWER); i++) { x = ferry_at(DAWN_FLOWER[i][0], 16384, cam); if (x <= -40 || x >= 680) continue; if (g.way && i % 5 == 2) { colors = both(light, FERRY_WILTED); ferry_put((u32)(E_DAWN_WILT + DAWN_FLOWER[i][1]), x, 478 - DAWN_FLOWER[i][2]); colors = all; } else ferry_put((u32)(E_DAWN_FLOWER + 4 * DAWN_FLOWER[i][1] + ((t / 15 + i) & 3)), x, 478 - DAWN_FLOWER[i][2]); }
    for (i = 0; i < 26; i++) {          /* Fireflies */
        u32 k = (u32)(i + 1) * 2654435761u;
        if (((t / 7 + i * 5) & 15) > 4) { x = ((s32)(k >> 8) % 640 - t * (1 + i % 3) / 4 - cam / 16) % 640; ferry_put(E_DAWN_FLY, x < 0 ? x + 640 : x, 190 + (s32)(k >> 20) % 250 + (si(t * (1 + i % 3) + 40 * i) * 6 >> 16)); }
    }
    colors = 0x808080;
}
