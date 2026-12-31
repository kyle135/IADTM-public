/* Author: Kyle D. Gilsdorf */
/* The river Styx, between two levels: the ferry goes down it into the screen, and he steers. The tunnel comes from sw/charon/art/charon_styx.py, as the rides do from
   charon_ride.py, and is drawn by the same code (charon_ride.h). Its table has 56 m of it; after each 16 m we go back to where we were, for it repeats.
   Lengths in 1/512 m: x to the right, y up from the water, z down the river. */
#define RIVER           3                           /* Its place in RIDE */
#define STYX_AROUND     8192                        /* 16 m */
#define STYX_SPEED      46                          /* 5.4 m a second */
#define STYX_SIGHT      16384                       /* 32 m, where the table ends; beyond is only dark */
#define STYX_BOAT       1690                        /* So far before the camera is the stern */
#define STYX_BANK       1500                        /* As far as the boat's middle may go to a side */
typedef struct { s32 z, x, v, lean, tilt; } styx_t;        /* z: how far he has come; x, v: the boat, 256 to 1/512 m; lean: how far it rolls and turns, of 1024 */
static styx_t styx;

static u32 styx_dim(u32 c, u32 by, s32 f)           /* A colour in the colour of by, f of 256 */
{
    u32 r = (c >> 16) * (by >> 16) >> 8, g_ = (c >> 8 & 255) * (by >> 8 & 255) >> 8, b = (c & 255) * (by & 255) >> 8;
    return (r * (u32)f >> 8) << 16 | (g_ * (u32)f >> 8) << 8 | (b * (u32)f >> 8);
}
/* It gets dark with the distance. A quarter of the shapes each picture gets its colours anew; all of them when we go back, or begin */
static void styx_light(s32 z, u32 from, u32 step_)
{
    const u32 *w = RIDE[RIVER].table + 2 * RIDE[RIVER].points + 4 * RIDE[RIVER].shapes; u32 i, k, lap = (u32)styx.z / STYX_AROUND * 2;
    for (i = from; i < RIDE[RIVER].shapes; i += step_) {
        ride_shape_t *s = &ride_shapes[i]; u32 pipe = STYX_PIPE[i], by = 0xFFFFFF, n = s->n;
        if (pipe) { u32 who = (lap + pipe) % 5; if (s->a & TRI_TEXTURE) s->b = (s->b & 0xFFFF) | (u32)(STYX_POSTER + who) << 16; else by = STYX_POURS[who]; }
        for (k = 0; k < n; k++) {
            s32 d = STYX_SIGHT - (ride_point[s->p[k]].z - z), f = d <= 0 ? 0 : d >= STYX_SIGHT ? 256 : d * 15 >> 10;
            TE_CORNER(s->first + k, 3, styx_dim(w[2 * (s->first + k) + 1], by, f));
        }
    }
}
/* The boat, seen from behind: left and right are the same. Its points at the left: x, y, z, from the stern */
static const s16 STYX_HULL[4][3] = { { 236, 215, 0 }, { 307, 184, 410 }, { 266, 205, 870 }, { 26, 338, 1382 } };
static corner_t styx_at(s32 x, s32 y, s32 z)        /* Of the boat, as it rolls and lies on the water */
{
    corner_t c; s32 roll = styx.lean, bx = styx.x >> 8, by = 10 + (si(styx.z >> 6) * 14 >> 16);
    ride_turn(&c, bx + x - (y * roll >> 10), (by + y + (x * roll >> 10)) * 8192, styx.tilt + STYX_BOAT + z); c.uv = 0; return c;
}
static void styx_quad(const s16 *p, u32 rgb, u32 flags)
{
    corner_t c[4]; s32 i; for (i = 0; i < 4; i++) { c[i] = styx_at(p[3 * i], p[3 * i + 1], p[3 * i + 2]); c[i].rgb = rgb; }
    ride_shape(c, 4, flags, 0);
}
static void styx_boat(void)
{
    static const u32 WOOD[4] = { 0x3C241A, 0x684026, 0x925E34, 0xB27A46 }; s32 k, side;
    for (k = 0; k < 3; k++) {
        const s16 *a = STYX_HULL[k], *b = STYX_HULL[k + 1];
        { s16 p[12] = { (s16)(-a[0] * 4 / 5), 31, a[2], (s16)(-b[0] * 4 / 5), 31, b[2], (s16)(b[0] * 4 / 5), 31, b[2], (s16)(a[0] * 4 / 5), 31, a[2] }; styx_quad(p, WOOD[k & 1 ? 1 : 2] - 0x101008, TRI_BOTH); }
        for (side = -1; side < 2; side += 2) {
            s16 p[12] = { (s16)(side * a[0]), a[1], a[2], (s16)(side * b[0]), b[1], b[2], (s16)(side * b[0] * 7 / 10), -50, b[2], (s16)(side * a[0] * 7 / 10), -50, a[2] };
            styx_quad(p, WOOD[side > 0], TRI_BOTH);
            p[6] = (s16)(side * (b[0] - 36)); p[7] = b[1]; p[9] = (s16)(side * (a[0] - 36)); p[10] = a[1]; styx_quad(p, WOOD[3], TRI_BOTH);
        }
    }
    { static const s16 STERN[12] = { -236, 215, 0, 236, 215, 0, 164, -50, 0, -164, -50, 0 }, RIM[12] = { -236, 215, -4, 236, 215, -4, 230, 180, -4, -230, 180, -4 }, POST[12] = { -14, 338, 1382, -14, 690, 1400, 14, 690, 1400, 14, 338, 1382 }, LAMP[12] = { -40, 740, 1390, 40, 740, 1390, 40, 640, 1390, -40, 640, 1390 };
      styx_quad(STERN, WOOD[1], TRI_BOTH | TRI_PRI(1)); styx_quad(RIM, WOOD[3], TRI_BOTH | TRI_PRI(1)); styx_quad(POST, WOOD[0], TRI_BOTH); styx_quad(LAMP, 0xFFDC78, TRI_BOTH); }
}
static void styx_glow(void)                         /* Of its lamp */
{
    s32 i; corner_t c[4];
    for (i = 0; i < 4; i++) { c[0] = styx_at(0, 690, 1300); c[1] = styx_at(co(i * 64) * 440 >> 16, 690 + (si(i * 64) * 440 >> 16), 1300); c[2] = styx_at(co(i * 64 + 32) * 440 >> 16, 690 + (si(i * 64 + 32) * 440 >> 16), 1300); c[3] = styx_at(co(i * 64 + 64) * 440 >> 16, 690 + (si(i * 64 + 64) * 440 >> 16), 1300); c[0].rgb = 0x785024; c[1].rgb = c[2].rgb = c[3].rgb = 0; ride_shape(c, 4, TRI_ADD | TRI_BOTH, 0); }
}
static void styx_look(void)                         /* The camera: behind the boat and above it, and it turns a little with it */
{
    s32 yaw = styx.lean * 6 >> 4, x = (styx.x >> 8) * 7 / 10, z;
    styx.tilt = z = styx.z % STYX_AROUND; eye.sin = yaw * 8; eye.cos = 8192 - (yaw * yaw >> 8);
    eye.x = x * eye.cos - z * eye.sin; eye.z = x * eye.sin + z * eye.cos; eye.y = 1100 * 8192; eye.mid = 16 * 160; eye.level = 16 * 100;
}
static void styx_triangles(void)
{
    static s32 lap; u32 i; s32 begun = eye.ride != RIVER + 1, cos, sin;
    if (begun) ride_begin(RIVER);
    styx_look(); eye.triangles = 0; sin = eye.sin; cos = eye.cos;
    if (begun || lap != styx.z / STYX_AROUND) { lap = styx.z / STYX_AROUND; styx_light(styx.tilt, 0, 1); } else styx_light(styx.tilt, (u32)styx.z / STYX_SPEED & 3, 4);
    for (i = 0; i < RIDE[RIVER].points; i++) {
        const ride_point_t *p = &ride_point[i]; s32 x = p->x, z = p->z;
        if (z - styx.tilt > STYX_SIGHT + 2048) { ride_w[i] = 31; continue; }        /* Too far to be seen: outside of everything */
        ride_project((s16)x * (s16)cos - (s16)z * (s16)sin - eye.x, p->y * 8192 - eye.y, (s16)x * (s16)sin + (s16)z * (s16)cos - eye.z, &ride_xy[i], &ride_w[i]);
    }
    eye.corner = RIDE[RIVER].corners;
    ride_table(RIVER, 0, RIDE[RIVER].solid); styx_boat();
    ride_table(RIVER, RIDE[RIVER].solid, RIDE[RIVER].shapes); styx_glow();
    TE_PUT(TE_COMMIT, 1);
}
static void styx_spot(const corner_t *c, s32 *x, s32 *y) { u32 xy = 0, w; ride_project(c->x, c->y, c->z, &xy, &w); *x = ((s32)xy >> 16) * 4096; *y = (s32)(s16)xy * 4096; }      /* In units of the map, as ride_place */
static void styx_begin(void) { styx.z = styx.x = styx.v = styx.lean = 0; }
static void styx_step(u32 left, u32 right)
{
    s32 push = (right ? 420 : 0) - (left ? 420 : 0);
    styx.z += STYX_SPEED; styx.v += push - styx.v / 14; styx.x += styx.v;
    if (abs_(styx.x) > STYX_BANK * 256) { styx.x = styx.x < 0 ? -STYX_BANK * 256 : STYX_BANK * 256; styx.v = -styx.v / 3; }
    styx.lean += ((styx.v >> 5) - styx.lean) / 6;
}
