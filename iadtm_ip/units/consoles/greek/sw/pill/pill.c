/* Author: Kyle D. Gilsdorf */
/* A pill tumbles behind a figure, its lower half of glass with beads in it, and six small ones go round both: behind the figure, then in
   front. Two searchlights go over them. The triangle engine draws all of that, the sprite engine the figure and its shadow. A program for the DDR, as Charon is.

     A      the 3D at 640 x 480, or at 320 x 240 with dots twice as large, as it begins
     B      the glass half solid, or clear again
     Start  stops, and goes on

   For the bench (greek_pill_tb): OPTION(0) is the picture to begin with, OPTION(1) adds up 1 the 3D at 640 x 480, 2 the
   sprites' 240 lines twice each, 4 the 3D switched off,
   8 the pill solid */
#include "greek.h"
typedef int s32;
typedef short s16;
typedef unsigned char u8;
typedef long long s64;
#include "pill_data.h"
#ifndef HOST
#define OPTION(n)       (((const volatile u32 *)0x04000008)[n])
#endif

static volatile u32 loaded;
static sprite_t list[2][3];
static u32 options;

static inline s32 si(s32 a) { return SINE[a & 1023]; }
static inline s32 co(s32 a) { return SINE[(a + 256) & 1023]; }
static inline s32 mul(s32 a, s32 b) { return (a * b) >> 14; }

static u32 corner;                                  /* The next one */
typedef struct { s32 x, y, z, size, a, b, c; u32 upper, lower; } pill_t;       /* Place in 1/4096, size in 1/16384, turns of 1024 */

/* Turned about x, then z, then y; lit from the left, above and in front; seen from 0, looking along z, y up */
static u32 draw(const pill_t *p, const s16 *at, s32 corners)
{
    s32 ca = co(p->a), sa = si(p->a), cb = co(p->b), sb = si(p->b), cc = co(p->c), sc = si(p->c), i, m[9], n[9], sun[3], half[3];
    s32 fine = (s32)(options & 1), far_ = fine ? 8320 : 4160, mid = fine ? 5120 : 2560, level = fine ? 3840 : 1920;
    u32 first = corner;
    n[0] = mul(cc, cb); n[1] = mul(sc, sa) - mul(mul(cc, sb), ca); n[2] = mul(sc, ca) + mul(mul(cc, sb), sa);
    n[3] = sb;          n[4] = mul(cb, ca);                        n[5] = -mul(cb, sa);
    n[6] = -mul(sc, cb); n[7] = mul(cc, sa) + mul(mul(sc, sb), ca); n[8] = mul(cc, ca) - mul(mul(sc, sb), sa);
    for (i = 0; i < 9; i++) m[i] = mul(n[i], p->size);
    for (i = 0; i < 3; i++) {                       /* The light turns the other way instead of every corner's direction */
        sun[i]  = mul(n[i], SUN[0])  + mul(n[i + 3], SUN[1])  + mul(n[i + 6], SUN[2]);
        half[i] = mul(n[i], HALF[0]) + mul(n[i + 3], HALF[1]) + mul(n[i + 6], HALF[2]);
    }
    for (i = 0; i < corners; i++, at += 6) {
        s32 x = p->x + ((m[0] * at[0] + m[1] * at[1] + m[2] * at[2]) >> 14), y = p->y + ((m[3] * at[0] + m[4] * at[1] + m[5] * at[2]) >> 14);
        s32 z = p->z + ((m[6] * at[0] + m[7] * at[1] + m[8] * at[2]) >> 14), near_ = (s32)(0x80000000u / (u32)z);
        s32 light = (sun[0] * at[3] + sun[1] * at[4] + sun[2] * at[5]) >> 14, shine = (half[0] * at[3] + half[1] * at[4] + half[2] * at[5]) >> 22, k;
        u32 c = i < corners / 2 ? p->upper : p->lower, rgb = 0;
        light = 107 + (light > 0 ? light * 192 >> 14 : 0);
        shine = shine > 64 ? SHINE[64] : shine > 0 ? SHINE[shine] : 0;
        for (k = 16; k >= 0; k -= 8) { s32 v = ((s32)(c >> k & 255) * light >> 8) + shine; rgb = rgb << 8 | (u32)(v > 255 ? 255 : v); }
        TE_CORNER(corner, 0, XY(level - (s32)((s64)(y * far_) * near_ >> 31), mid + (s32)((s64)(x * far_) * near_ >> 31)));
        TE_CORNER(corner, 1, (u32)near_ >> 4 << 16);
        TE_CORNER(corner, 3, rgb);
        corner++;
    }
    return first;
}
/* away: those that face away are seen, and only those, as the far side of glass */
static void hand_over(const u8 *tri, s32 triangles, u32 first, u32 flags, u32 away)
{
    for (; triangles; triangles--, tri += 3) { TE_PUT(TE_TRI_A, flags | (first + tri[1 + away]) << 11 | (first + tri[0])); TE_PUT(TE_TRI_B, first + tri[2 - away]); }
}
/* From above the picture down to the ground at x, brightest in its middle; in whole dots of 320 x 240 */
static void beam(s32 from, s32 x, s32 wide, u32 w, u32 bright, u32 dim)
{
    const s32 xs[4] = { from, x - wide, x, x + wide }; const u32 rgb[4] = { bright, 0, dim, 0 }; s32 i, by = options & 1 ? 32 : 16;
    for (i = 0; i < 4; i++) { TE_CORNER(corner + (u32)i, 0, XY(i ? 186 * by : -10 * by, xs[i] * by)); TE_CORNER(corner + (u32)i, 1, w << 16); TE_CORNER(corner + (u32)i, 3, rgb[i]); }
    for (i = 1; i < 3; i++) { TE_PUT(TE_TRI_A, TRI_ADD | TRI_BOTH | (corner + (u32)i) << 11 | corner); TE_PUT(TE_TRI_B, corner + (u32)i + 1); }
    corner += 4;
}

static void triangles(s32 t)
{
    static const u32 UPPER[3] = { 0xC83028, 0x2C968C, 0xE2AA32 }, LOWER[3] = { 0xE2D6BA, 0xE2D6BA, 0x3C3C46 };
    pill_t p, big; s32 a = 2 * t, i; u32 at, glass = !(options & 8);
    corner = 0;
    p.x = 0; p.y = 2253; p.z = 36864; p.size = 23757; p.a = 57 * si(a) >> 14; p.b = a + 98; p.c = a + 65; p.upper = 0xBE2824; p.lower = glass ? 0x9CD8D0 : 0xE2D6BA;
    big = p; at = draw(&big, BIG_AT, BIG_CORNERS);
    if (glass) {
        hand_over(BIG_TRI, BIG_TRIANGLES / 2, at, TRI_BOTH, 0);
        p.upper = 0xE2AA32; p.lower = 0xC83028; hand_over(BEAD_TRI, BEAD_TRIANGLES, draw(&p, BEAD_AT, BEAD_CORNERS), 0, 0);
    } else hand_over(BIG_TRI, BIG_TRIANGLES, at, 0, 0);
    for (i = 0; i < 6; i++) {
        s32 b = a + i * 1024 / 6, side = si(b);
        p.x = 9626 * co(b) >> 14; p.y = -5530 + (614 * si(2 * b) >> 14); p.z = 25395 + (6963 * side >> 14); p.size = 3277;
        p.a = 2 * a + 163 * i; p.b = 3 * a + 163 * i; p.c = a; p.upper = UPPER[i % 3]; p.lower = LOWER[i % 3];
        hand_over(SMALL_TRI, SMALL_TRIANGLES, draw(&p, SMALL_AT, SMALL_CORNERS), TRI_PRI(side < 0), 0);     /* In front of him, or behind */
    }
    beam(40, 160 + (110 * si(3 * t) >> 14), 34, 2000, 0x605038, 0x201A12);          /* Behind the pill, so before its glass */
    if (glass) {
        hand_over(BIG_TRI + 3 * (BIG_TRIANGLES / 2), BIG_TRIANGLES / 2, at, TRI_CLEAR(6), 1);
        hand_over(BIG_TRI + 3 * (BIG_TRIANGLES / 2), BIG_TRIANGLES / 2, at, TRI_CLEAR(4), 0);
    }
    beam(280, 160 - (120 * si(2 * t + 200) >> 14), 30, 9000, 0x384C60, 0x12191F);  /* In front of it */
    TE_PUT(TE_COMMIT, 1);
}

static void sprites(sprite_t *s, s32 t)
{
    s32 i, half = (s32)(options >> 1 & 1);
    for (i = 0; i < 2; i++, s++) {
        const u32 *image = &IMAGE[3 * (i ? 8 : t / 7 % 8)]; s32 w = (s32)(image[1] & 0xFFFF) + 1, h = (s32)(image[1] >> 16) + 1;
        s->ctrl = SPR_ARGB8888; s->xy = XY(320 - w / 2, (i ? 416 - h / 2 : 416 - 2 * FOOT) >> half); s->box = image[1];
        s->tex_adr = image[0]; s->tex_size = image[1]; s->tex_row = image[2]; s->color = COLOR(16, 0x808080);
    }
    s->ctrl = SPR_END;
}

static void backdrop(void)
{
    s32 i, fine = (s32)(options & 1);
    TE_PUT(TE_BACK_ADR, 0);
    for (i = 0; i < (fine ? 480 : 240); i++) TE_PUT(TE_BACK_DAT, BACK[i >> fine]);
    TE_PUT(TE_CTRL, options & 4 ? 0 : fine ? TE_CTRL_ON : TE_CTRL_ON | TE_CTRL_DOUBLE);
}
static void screen(void)
{
    u32 half = options >> 1 & 1;
    SE_SCREEN = SIZE(640, 480 >> half); SE_BACKDROP = 0x123456; SE_CTRL = half ? SE_CTRL_ON | SE_CTRL_DOUBLE : SE_CTRL_ON;
}

#ifndef HOST
void game_irq(void) __attribute__((interrupt_handler));
void game_irq(void) { SE_IRQ_STATUS = SE_IRQ_LIST; (void)SE_IRQ_STATUS; loaded++; }

int main(void)
{
    s32 t = (s32)OPTION(0); u32 which = 0, seen, held = 0, still = 0;
    options = OPTION(1);
    backdrop(); triangles(t); sprites(list[0], t);
    while (!(TE_STATE & TE_READY)) ;                /* So that the first picture has both */
    show_list(list[0]);
    SE_IRQ_STATUS = 0xFF; SE_IRQ_ENABLE = SE_IRQ_LIST; seen = loaded; screen();
    irq_on();
    for (;;) {
        u32 now = PADS & 0xFFFF, pressed = now & ~held;
        while (loaded == seen) ;                    /* A picture has begun, with what was handed over last */
        seen = loaded; held = now;
        while (!(TE_STATE & TE_FREE)) ;
        if (pressed & PAD_START) still ^= 1;
        if (pressed & PAD_A) { options ^= 1; backdrop(); }
        if (pressed & PAD_B) options ^= 8;
        if (!still) t++;
        which ^= 1;
        triangles(t); sprites(list[which], t);
        show_list(list[which]);
    }
}
#endif
