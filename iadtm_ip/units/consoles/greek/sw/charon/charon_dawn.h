/* Author: Kyle D. Gilsdorf */
/* What stands in the water on the rides over the Styx, drawn by the triangle engine; art/charon_dawn.py and charon_river2.py have the shapes. Each group of
   things has a matrix: the sky's, which the camera's way doesn't move, a wheel's, which turns, and its image's in the water, which turns the other way, and the
   last one, for every other row of corners in the water, which sways a little. All of its tables are in the DDR. */
#define RIDE            (&DAWN[g.way & 1])           /* The first one, or the one after the road */
static const u32 *dawn_triangle;                    /* They stay in the DDR: the work RAM has no room for them */
static void dawn_begin(void)                        /* While the engine is off: textures have one set only. The colours are dawn_sky()'s */
{
    const u32 *w = RIDE->data; u32 i;
    TE_PUT(TE_TEX_NUM, 0); for (i = 0; i < RIDE->textures; i++) TE_PUT(TE_TEX_DAT, RIDE->texture[i]);
    for (i = 0; i < RIDE->corners; i++, w += 4) { TE_SPACE(i, 0, w[0]); TE_SPACE(i, 1, w[1]); TE_CORNER(i, 2, w[2]); TE_CORNER(i, 3, w[3]); }
    dawn_triangle = w;
}
static void dawn_matrix(u32 n, s32 x, s32 y)              /* In 1/256 of its units */
{
    TE_MATRIX(n, 0, 0x4000u << 16); TE_MATRIX(n, 1, 0); TE_MATRIX(n, 2, 0x4000u << 16); TE_MATRIX(n, 3, 0); TE_MATRIX(n, 4, 0x4000u << 16);
    TE_MATRIX(n, 5, (u32)x); TE_MATRIX(n, 6, (u32)y); TE_MATRIX(n, 7, 0);
}
static void dawn_turns(u32 n, s32 a, s32 x, s32 mx, s32 my)        /* Round mx, my, by a of 256 */
{
    s32 c = co(a) >> 2, s = si(a) >> 2;
    TE_MATRIX(n, 0, (u32)c << 16 | ((u32)-s & 0xFFFF)); TE_MATRIX(n, 1, (u32)s & 0xFFFF); TE_MATRIX(n, 2, (u32)c << 16);
    TE_MATRIX(n, 5, (u32)(x + ((mx * (16384 - c) + my * s) >> 6))); TE_MATRIX(n, 6, (u32)((my * (16384 - c) - mx * s) >> 6));
}
#ifdef HOST
static u32 dawn_all;                                /* All is handed over, to compare with */
#endif
static void dawn_triangles(s32 x, u32 t)            /* x: where the camera is, 0 to DAWN_WAY, in 1/512 metre; t: pictures since it began */
{
    const u32 *r, *p, *e; s32 at = max_(0, min_(DAWN_WAY * 512, x)), sway = (s32)(t & 127), drop; u32 i; sway = ((sway < 64 ? sway : 127 - sway) - 32) * 8 / 5; drop = (s32)(t & 127) - 90; drop = drop < 0 ? 0 : drop < 34 ? -45 * drop * drop : 100 << 15;          /* It hangs there, falls, and is gone */
    TE_PUT(TE_FOCAL, (u32)DAWN_FOCAL << 20 | (u32)DAWN_FOCAL << 4); TE_PUT(TE_MIDDLE, XY(16 * DAWN_SEA, 16 * 320)); TE_PUT(TE_NEAREST, DAWN_NEAREST);
    for (i = 0; i < RIDE->groups; i++) {
        s32 how = RIDE->group[i].how, far = ((how == 1 ? sway : 0) - at * RIDE->group[i].fast) * RIDE->group[i].unit / 2;
        dawn_matrix(i, far, how == 2 ? drop : 0); if (how >= 3) dawn_turns(i, (s32)(t * 3 / 4 & 255) * (how == 3 ? 1 : -1), far, RIDE->x, how == 3 ? RIDE->y : RIDE->under);
        TE_PUT(TE_RUN, TE_CORNERS(i, RIDE->group[i].first, RIDE->group[i].last));
    }
    r = RIDE->run + RIDE->seen[at / (512 * DAWN_STEP)];
#ifdef HOST
    { static u32 all[2]; all[0] = RIDE->triangles; all[1] = ~0u; if (dawn_all) r = all; }
#endif
    for (; *r != ~0u; r++) for (p = dawn_triangle + 2 * (*r >> 16), e = dawn_triangle + 2 * (*r & 65535); p < e; p += 2) { TE_PUT(TE_TRI_A, p[0]); TE_PUT(TE_TRI_B, p[1]); }
}
