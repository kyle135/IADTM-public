/* Author: Kyle D. Gilsdorf */
/* What is behind the water on the first crossing, drawn by the triangle engine; art/charon_dawn.py has the shapes. Each group of things has a
   matrix: the sky's, which the camera's way doesn't move, and the last one, for every other row of corners in the water, which sways a little. */
static const u32 *dawn_triangle;                    /* They stay in the DDR: the work RAM has no room for them */
static void dawn_begin(void)                        /* While the engine is off: textures have one set only. The colours are dawn_sky()'s */
{
    const u32 *w = DAWN_DATA; u32 i;
    TE_PUT(TE_TEX_NUM, 0); for (i = 0; i < N(DAWN_TEXTURE); i++) TE_PUT(TE_TEX_DAT, DAWN_TEXTURE[i]);
    for (i = 0; i < DAWN_CORNERS; i++, w += 4) { TE_SPACE(i, 0, w[0]); TE_SPACE(i, 1, w[1]); TE_CORNER(i, 2, w[2]); TE_CORNER(i, 3, w[3]); }
    dawn_triangle = w;
}
static void dawn_matrix(u32 n, s32 x, s32 y)              /* In 1/256 of its units */
{
    TE_MATRIX(n, 0, 0x4000u << 16); TE_MATRIX(n, 1, 0); TE_MATRIX(n, 2, 0x4000u << 16); TE_MATRIX(n, 3, 0); TE_MATRIX(n, 4, 0x4000u << 16);
    TE_MATRIX(n, 5, (u32)x); TE_MATRIX(n, 6, (u32)y); TE_MATRIX(n, 7, 0);
}
#ifdef HOST
static u32 dawn_all;                                /* All is handed over, to compare with */
#endif
static void dawn_triangles(s32 x, u32 t)            /* x: where the camera is, 0 to DAWN_WAY, in 1/512 metre; t: pictures since it began */
{
    const u16 *r; const u32 *p, *e; s32 at = max_(0, min_(DAWN_WAY * 512, x)), sway = (s32)(t & 127), drop; u32 i; sway = ((sway < 64 ? sway : 127 - sway) - 32) * 8 / 5; drop = (s32)(t & 127) - 90; drop = drop < 0 ? 0 : drop < 34 ? -45 * drop * drop : 100 << 15;          /* It hangs there, falls, and is gone */
    TE_PUT(TE_FOCAL, (u32)DAWN_FOCAL << 20 | (u32)DAWN_FOCAL << 4); TE_PUT(TE_MIDDLE, XY(16 * DAWN_SEA, 16 * 320)); TE_PUT(TE_NEAREST, DAWN_NEAREST);
    for (i = 0; i < N(DAWN_GROUP); i++) { dawn_matrix(i, ((i + 1 == N(DAWN_GROUP) ? sway : 0) - at * DAWN_GROUP[i].fast) * DAWN_GROUP[i].unit / 2, i + 2 == N(DAWN_GROUP) ? drop : 0); TE_PUT(TE_RUN, TE_CORNERS(i, DAWN_GROUP[i].first, DAWN_GROUP[i].last)); }
    r = DAWN_RUN + DAWN_SEEN[at / (512 * DAWN_STEP)];
#ifdef HOST
    { static u16 all[3]; all[1] = DAWN_TRIANGLES; all[2] = 65535; if (dawn_all) r = all; }
#endif
    for (; r[0] != 65535; r += 2) for (p = dawn_triangle + 2 * r[0], e = dawn_triangle + 2 * r[1]; p < e; p += 2) { TE_PUT(TE_TRI_A, p[0]); TE_PUT(TE_TRI_B, p[1]); }
}
