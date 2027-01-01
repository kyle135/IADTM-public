/* Author: Kyle D. Gilsdorf */
/* What is behind the road, in space, drawn by the triangle engine at 640 x 480 while all that moves and fights stays sprites: the first house, the gap beside
   it, the railway with its train, the city. Part of charon.c, after charon_road.h; art/charon_backdrop.py has the shapes.

   The camera goes along with the 2D one. What is at the depth of the fronts, BEHIND_AWAY dots from it, lies on the screen where a sprite would lie, so the
   fronts stand on the pavement; what is farther moves less. The lens is moved, not tilted, so what is upright stays so. The geometry unit does the work: the
   corners stay in the engine, and for each picture it gets two matrices and the triangles. None ever has to be cut: nothing is nearer than the fronts. */
#define BEHIND_EYE      310                         /* How high the camera is, in dots from the foot of the fronts, when the middle of the screen is at BEHIND_MID */
#define BEHIND_MID      350
#define BEHIND_PAIRS    (2 * BEHIND_TRIANGLES)
static struct { u32 tables, off, tint, turns, wrong; } behind;         /* tables: whose textures and colours the engine has, 1 the rides' and the title's, 2 the road's */
static u32 behind_triangle[BEHIND_PAIRS], behind_color[N(BEHIND_COLOR)];

static void behind_tint(u32 tint)                   /* Lightning, Lethe, Lyssa: as the sprites have it. Every corner has a texture, so its palette is enough */
{
    u32 i, k;
    if (tint == behind.tint) return;
    behind.tint = tint; behind.turns = 1;
    for (i = 0; i < N(BEHIND_COLOR); i++) {
        u32 c = BEHIND_COLOR[i], to = 0;
        for (k = 0; k < 24; k += 8) { u32 v = (c >> k & 255) * (tint >> k & 255) >> 7; to |= (v > 255 ? 255 : v) << k; }
        behind_color[i] = to;
    }
}
static void behind_colors(void)                     /* When the picture that they belong to has just begun, as waves(): the palette has one set only */
{
    u32 i;
    if (!behind.turns) return;
    behind.turns = 0; TE_PUT(TE_PAL_ADR, 0); for (i = 0; i < N(BEHIND_COLOR); i++) TE_PUT(TE_PAL_DAT, behind_color[i]);
}
static void behind_begin(void)                      /* While the engine is off: textures and colours have one set only */
{
    const u32 *w = BEHIND; u32 i;
    TE_PUT(TE_PAL_ADR, 0); for (i = 0; i < N(BEHIND_COLOR); i++) TE_PUT(TE_PAL_DAT, BEHIND_COLOR[i]);
    TE_PUT(TE_TEX_NUM, 0); for (i = 0; i < N(BEHIND_TEXTURE); i++) TE_PUT(TE_TEX_DAT, BEHIND_TEXTURE[i]);
    TE_PUT(TE_BACK_ADR, 0); for (i = 0; i < 480; i++) TE_PUT(TE_BACK_DAT, BEHIND_ALL);
    for (i = 0; i < BEHIND_CORNERS; i++, w += 4) { TE_SPACE(i, 0, w[0]); TE_SPACE(i, 1, w[1]); TE_CORNER(i, 2, w[2]); TE_CORNER(i, 3, w[3]); }
    for (i = 0; i < BEHIND_PAIRS; i++) behind_triangle[i] = w[i];
    behind.tint = 0x808080; behind.turns = 0;
}
static void behind_matrix(u32 n, s32 x, s32 y)      /* It moves, and doesn't turn; in 1/256 dot */
{
    TE_MATRIX(n, 0, 0x4000u << 16); TE_MATRIX(n, 1, 0); TE_MATRIX(n, 2, 0x4000u << 16); TE_MATRIX(n, 3, 0); TE_MATRIX(n, 4, 0x4000u << 16);
    TE_MATRIX(n, 5, (u32)x); TE_MATRIX(n, 6, (u32)y); TE_MATRIX(n, 7, BEHIND_AWAY * 256);
}
static void behind_triangles(u32 tint)
{
    s32 cx = view_x + mul(g.shake, co((s32)g.t * 98)), cy = view_y + mul(g.shake, si((s32)g.t * 127)) - U(ROAD_Y);          /* As make_list has it */
    s32 eye_y = BEHIND_EYE * 256 + (BEHIND_MID * 256 - (cy >> 7)) * 3 / 10, f = 16 * BEHIND_AWAY * (g.z >> 8) >> 8, level = 16 * 240 + mul(GROUND_TOP * 256 - eye_y - (cy >> 7), g.z) / 16;
    s32 train = (s32)(now_ * 5 % TRAIN_LONG) - 210; u32 i;
    TE_PUT(TE_CTRL, TE_CTRL_ON); behind_tint(tint);
    TE_PUT(TE_FOCAL, (u32)f << 16 | (u32)f); TE_PUT(TE_MIDDLE, XY(level, 16 * 320)); TE_PUT(TE_NEAREST, 65535);
    behind_matrix(0, -(cx >> 7), -eye_y); behind_matrix(1, -(cx >> 7) + train * 256 * BEHIND_FAR / BEHIND_AWAY + (BEHIND_FAR - BEHIND_AWAY) * -1040 * 256 / BEHIND_AWAY, BEHIND_RAIL * 256 - eye_y);
    TE_PUT(TE_RUN, TE_CORNERS(0, 0, BEHIND_STILL - 1)); TE_PUT(TE_RUN, TE_CORNERS(1, BEHIND_STILL, BEHIND_CORNERS - 1));
    for (i = BEHIND_STILL_PAIRS / 2; i < BEHIND_TRIANGLES; i++) {
        u32 car = (i - BEHIND_STILL_PAIRS / 2) / 2, burns = car == 2 || car == 3 || car == 6;
        TE_PUT(TE_TRI_A, behind_triangle[2 * i]); TE_PUT(TE_TRI_B, behind_triangle[2 * i + 1] + (burns ? TRI_TEX(1 + (((now_ >> 2) + car) & 3)) : 0));
    }
    for (i = 0; i < BEHIND_STILL_PAIRS; i += 2) { TE_PUT(TE_TRI_A, behind_triangle[i]); TE_PUT(TE_TRI_B, behind_triangle[i + 1]); }
#ifdef HOST
    behind.wrong += TE_GET(TE_CUT_STAT);
#endif
    TE_PUT(TE_COMMIT, 1);
}
