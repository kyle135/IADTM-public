/* Author: Kyle D. Gilsdorf */
/* The burning city behind the walkway, drawn by the triangle engine at 640 x 480; the walkway, its glass, the rain and he himself are sprites in front of
   it. Part of charon.c, before charon_walkway.h; art/charon_city.py has the shapes. The camera only goes sideways, so one matrix is enough; the corners stay
   in the engine, and for each picture it gets the triangles that can be seen from there. None ever has to be cut. */
#define CITY_PAIRS      (2 * CITY_TRIANGLES)
#define city_triangle   behind_triangle             /* The road's place in the work RAM: the engine has the tables of one of them at a time, and each begins by filling it */
_Static_assert(CITY_PAIRS <= N(behind_triangle), "the city has more triangles than the road");
static const u32 *city_flight;                      /* For each picture of the plane its matrix, 5 words, and where it is; then the same of its wreck, and of the clock tower's fall */

static void city_begin(void)                        /* While the engine is off: textures and colours have one set only */
{
    const u32 *w = CITY; u32 i;
    TE_PUT(TE_PAL_ADR, 0); for (i = 0; i < N(CITY_COLOR); i++) TE_PUT(TE_PAL_DAT, CITY_COLOR[i]);
    TE_PUT(TE_TEX_NUM, 0); for (i = 0; i < N(CITY_TEXTURE); i++) TE_PUT(TE_TEX_DAT, CITY_TEXTURE[i]);
    TE_PUT(TE_BACK_ADR, 0); for (i = 0; i < 480; i++) TE_PUT(TE_BACK_DAT, CITY_LINE[i]);
    for (i = 0; i < CITY_CORNERS; i++, w += 4) { TE_SPACE(i, 0, w[0]); TE_SPACE(i, 1, w[1]); TE_CORNER(i, 2, w[2]); TE_CORNER(i, 3, w[3]); }
    for (i = 0; i < CITY_PAIRS; i++) city_triangle[i] = w[i];
    city_flight = w + CITY_PAIRS;
    TE_PUT(TE_FOG_COLOR, CITY_FOG); TE_PUT(TE_FOG_FROM, CITY_FOG_FROM); TE_PUT(TE_FOG_STEP, CITY_FOG_STEP);
}
static void city_ends(void) { TE_PUT(TE_FOG_COLOR, 0); }               /* Nothing else has haze */
#ifdef HOST
static u32 city_all;                                /* All is handed over, to compare with */
#endif
static void city_hand(u32 i, u32 to, u32 t)
{
    const u32 *p = city_triangle + 2 * i;
    for (; i < to; p += 2, i++) { TE_PUT(TE_TRI_A, p[0]); TE_PUT(TE_TRI_B, i < CITY_FLAMES ? p[1] : p[1] + TRI_TEX(((t >> 2) + ((i - CITY_FLAMES) >> 1)) & 3)); }       /* Each flame has four pictures */
}
static void city_place(u32 n, const u32 *w, s32 along_)     /* A matrix for what moves */
{
    u32 i;
    for (i = 0; i < 5; i++) TE_MATRIX(n, i, w[i]);
    TE_MATRIX(n, 5, w[5] - (u32)along_); TE_MATRIX(n, 6, w[6] - (u32)CITY_UP); TE_MATRIX(n, 7, w[7]);
}
/* x: the left edge of the screen on the walkway, in 1/256 dot; t: pictures since he is on it; back: the second time, when the plane is a wreck and the clock strikes */
static void city_triangles(s32 x, u32 t, u32 back)
{
    const u16 *r; u32 i, flies = back ? 0 : t - CITY_LEAVES, falls = back && t >= CITY_FALLS ? t - CITY_FALLS : 0; s32 along_, at = max_(0, min_(CITY_DOTS * 256, x));
    TE_PUT(TE_FOCAL, (u32)CITY_FOCAL << 20 | (u32)CITY_FOCAL << 4); TE_PUT(TE_MIDDLE, XY(16 * CITY_LEVEL, 16 * 320)); TE_PUT(TE_NEAREST, CITY_NEAREST);
    TE_MATRIX(0, 0, 0x4000u << 16); TE_MATRIX(0, 1, 0); TE_MATRIX(0, 2, 0x4000u << 16); TE_MATRIX(0, 3, 0); TE_MATRIX(0, 4, 0x4000u << 16);
    along_ = at * (CITY_LONG / CITY_DOTS) / 256 + at / 256 * (CITY_LONG % CITY_DOTS) / CITY_DOTS;
    TE_MATRIX(0, 5, (u32)-along_); TE_MATRIX(0, 6, (u32)-CITY_UP); TE_MATRIX(0, 7, 0);
    TE_PUT(TE_RUN, TE_CORNERS(0, 0, CITY_STILL - 1));
    if (falls < CITY_FALL) {                        /* The clock tower */
        city_place(2, city_flight + 8 * (CITY_FLIGHT + 1 + falls), along_); TE_PUT(TE_RUN, TE_CORNERS(2, CITY_STILL, CITY_FOOT - 1)); city_hand(0, CITY_DIALS, t);
        for (i = CITY_DIALS; i < CITY_CLOCK; i++) { TE_PUT(TE_TRI_A, city_triangle[2 * i]); TE_PUT(TE_TRI_B, city_triangle[2 * i + 1] + TRI_TEX(!back || t < CITY_STRIKES ? 0 : t < CITY_STRIKES_TO ? 1 : 2)); }
    }
    if (flies < CITY_FLIGHT) {                      /* The plane comes down, once; its x is from the middle of the screen */
        city_place(1, city_flight + 8 * (back ? CITY_FLIGHT : flies), back ? along_ : 0); TE_PUT(TE_RUN, TE_CORNERS(1, CITY_FOOT, CITY_CORNERS - 1)); city_hand(CITY_CLOCK, CITY_WINGS, t);
    }
    r = CITY_RUN + CITY_SEEN[at / (256 * CITY_STEP)];
#ifdef HOST
    { static const u16 all[] = {CITY_WINGS, CITY_TRAIL, CITY_TRAIL_TO, CITY_BURNING, 65535}; if (city_all) r = all; }
#endif
    for (; r[0] != 65535; r += 2) city_hand(r[0], r[1], t);
    if (flies < CITY_FLIGHT) { city_hand(CITY_TRAIL, CITY_TRAIL_TO, t); city_hand(CITY_BURNING, CITY_TRIANGLES, t); }       /* Light comes after what is solid */
}
