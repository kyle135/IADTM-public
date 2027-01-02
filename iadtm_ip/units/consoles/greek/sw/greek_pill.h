/* Author: Kyle D. Gilsdorf */
/* A pill that tumbles, its lower half of glass with beads in it, six small ones that go round it, and two searchlights: for the triangle
   engine. sw/pill shows it, and it is Charon's title. pill_shapes.h, from sw/pill/pill_data.py, has the shapes.
   pill_options adds up 1 at 640 x 480, not 320 x 240, and 8 the pill solid */
#include "pill_shapes.h"
static u32 pill_options;

static inline s32 pill_si(s32 a) { return PILL_SINE[a & 1023]; }
static inline s32 pill_co(s32 a) { return PILL_SINE[(a + 256) & 1023]; }
static inline s32 pill_mul(s32 a, s32 b) { return (a * b) >> 14; }

static u32 pill_corner;                                  /* The next one */
typedef struct { s32 x, y, z, size, a, b, c; u32 upper, lower; } pill_t;       /* Place in 1/4096, size in 1/16384, turns of 1024 */

/* Turned about x, then z, then y; lit from the left, above and in front; seen from 0, looking along z, y up */
static u32 pill_draw(const pill_t *p, const s16 *at, s32 corners)
{
    s32 ca = pill_co(p->a), sa = pill_si(p->a), cb = pill_co(p->b), sb = pill_si(p->b), cc = pill_co(p->c), sc = pill_si(p->c), i, m[9], n[9], sun[3], half[3];
    s32 fine = (s32)(pill_options & 1), far_ = fine ? 8320 : 4160, mid = fine ? 5120 : 2560, level = fine ? 3840 : 1920;
    u32 first = pill_corner;
    n[0] = pill_mul(cc, cb); n[1] = pill_mul(sc, sa) - pill_mul(pill_mul(cc, sb), ca); n[2] = pill_mul(sc, ca) + pill_mul(pill_mul(cc, sb), sa);
    n[3] = sb;          n[4] = pill_mul(cb, ca);                        n[5] = -pill_mul(cb, sa);
    n[6] = -pill_mul(sc, cb); n[7] = pill_mul(cc, sa) + pill_mul(pill_mul(sc, sb), ca); n[8] = pill_mul(cc, ca) - pill_mul(pill_mul(sc, sb), sa);
    for (i = 0; i < 9; i++) m[i] = pill_mul(n[i], p->size);
    for (i = 0; i < 3; i++) {                       /* The light turns the other way instead of every pill_corner's direction */
        sun[i]  = pill_mul(n[i], PILL_SUN[0])  + pill_mul(n[i + 3], PILL_SUN[1])  + pill_mul(n[i + 6], PILL_SUN[2]);
        half[i] = pill_mul(n[i], PILL_HALF[0]) + pill_mul(n[i + 3], PILL_HALF[1]) + pill_mul(n[i + 6], PILL_HALF[2]);
    }
    for (i = 0; i < corners; i++, at += 6) {
        s32 x = p->x + ((m[0] * at[0] + m[1] * at[1] + m[2] * at[2]) >> 14), y = p->y + ((m[3] * at[0] + m[4] * at[1] + m[5] * at[2]) >> 14);
        s32 z = p->z + ((m[6] * at[0] + m[7] * at[1] + m[8] * at[2]) >> 14), near_ = (s32)(0x80000000u / (u32)z);
        s32 light = (sun[0] * at[3] + sun[1] * at[4] + sun[2] * at[5]) >> 14, shine = (half[0] * at[3] + half[1] * at[4] + half[2] * at[5]) >> 22, k;
        u32 c = i < corners / 2 ? p->upper : p->lower, rgb = 0;
        light = 107 + (light > 0 ? light * 192 >> 14 : 0);
        shine = shine > 64 ? PILL_SHINE[64] : shine > 0 ? PILL_SHINE[shine] : 0;
        for (k = 16; k >= 0; k -= 8) { s32 v = ((s32)(c >> k & 255) * light >> 8) + shine; rgb = rgb << 8 | (u32)(v > 255 ? 255 : v); }
        TE_CORNER(pill_corner, 0, XY(level - (s32)((s64)(y * far_) * near_ >> 31), mid + (s32)((s64)(x * far_) * near_ >> 31)));
        TE_CORNER(pill_corner, 1, (u32)near_ >> 4 << 16);
        TE_CORNER(pill_corner, 3, rgb);
        pill_corner++;
    }
    return first;
}
/* away: those that face away are seen, and only those, as the far side of glass */
static void pill_hand_over(const u8 *tri, s32 triangles, u32 first, u32 flags, u32 away)
{
    for (; triangles; triangles--, tri += 3) { TE_PUT(TE_TRI_A, flags | (first + tri[1 + away]) << 11 | (first + tri[0])); TE_PUT(TE_TRI_B, first + tri[2 - away]); }
}
/* From above the picture down to the ground at x, brightest in its middle; in whole dots of 320 x 240 */
static void pill_beam(s32 from, s32 x, s32 wide, u32 w, u32 bright, u32 dim)
{
    const s32 xs[4] = { from, x - wide, x, x + wide }; const u32 rgb[4] = { bright, 0, dim, 0 }; s32 i, by = pill_options & 1 ? 32 : 16;
    for (i = 0; i < 4; i++) { TE_CORNER(pill_corner + (u32)i, 0, XY(i ? 186 * by : -10 * by, xs[i] * by)); TE_CORNER(pill_corner + (u32)i, 1, w << 16); TE_CORNER(pill_corner + (u32)i, 3, rgb[i]); }
    for (i = 1; i < 3; i++) { TE_PUT(TE_TRI_A, TRI_ADD | TRI_BOTH | (pill_corner + (u32)i) << 11 | pill_corner); TE_PUT(TE_TRI_B, pill_corner + (u32)i + 1); }
    pill_corner += 4;
}

static void pill_triangles(s32 t, s32 high)         /* high: of the large one, in 1/4096. TE_COMMIT is left to the program, so that it can go with the list */
{
    static const u32 UPPER[3] = { 0xC83028, 0x2C968C, 0xE2AA32 }, LOWER[3] = { 0xE2D6BA, 0xE2D6BA, 0x3C3C46 };
    pill_t p, big; s32 a = 2 * t, i; u32 at, glass = !(pill_options & 8);
    pill_corner = 0;
    p.x = 0; p.y = high; p.z = 36864; p.size = 23757; p.a = 57 * pill_si(a) >> 14; p.b = a + 98; p.c = a + 65; p.upper = 0xBE2824; p.lower = glass ? 0x9CD8D0 : 0xE2D6BA;
    big = p; at = pill_draw(&big, BIG_AT, BIG_CORNERS);
    if (glass) {
        pill_hand_over(BIG_TRI, BIG_TRIANGLES / 2, at, TRI_BOTH, 0);
        p.upper = 0xE2AA32; p.lower = 0xC83028; pill_hand_over(BEAD_TRI, BEAD_TRIANGLES, pill_draw(&p, BEAD_AT, BEAD_CORNERS), 0, 0);
    } else pill_hand_over(BIG_TRI, BIG_TRIANGLES, at, 0, 0);
    for (i = 0; i < 6; i++) {
        s32 b = a + i * 1024 / 6, side = pill_si(b);
        p.x = 9626 * pill_co(b) >> 14; p.y = -5530 + (614 * pill_si(2 * b) >> 14); p.z = 25395 + (6963 * side >> 14); p.size = 3277;
        p.a = 2 * a + 163 * i; p.b = 3 * a + 163 * i; p.c = a; p.upper = UPPER[i % 3]; p.lower = LOWER[i % 3];
        pill_hand_over(SMALL_TRI, SMALL_TRIANGLES, pill_draw(&p, SMALL_AT, SMALL_CORNERS), TRI_PRI(side < 0), 0);     /* In front of him, or behind */
    }
    pill_beam(40, 160 + (110 * pill_si(3 * t) >> 14), 34, 2000, 0x605038, 0x201A12);          /* Behind the pill, so before its glass */
    if (glass) {
        pill_hand_over(BIG_TRI + 3 * (BIG_TRIANGLES / 2), BIG_TRIANGLES / 2, at, TRI_CLEAR(6), 1);
        pill_hand_over(BIG_TRI + 3 * (BIG_TRIANGLES / 2), BIG_TRIANGLES / 2, at, TRI_CLEAR(4), 0);
    }
    pill_beam(280, 160 - (120 * pill_si(2 * t + 200) >> 14), 30, 9000, 0x384C60, 0x12191F);  /* In front of it */
}
