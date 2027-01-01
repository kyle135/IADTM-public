/* Author: Kyle D. Gilsdorf */
/* The ride in the lift, drawn by the triangle engine at 320 x 240: a glass lift goes one floor up on the hospital's front, and the city burns. What there
   is to see comes from sw/charon/art/charon_ride.py, as a table of flat shapes; here are the camera, the doors and the flames. charon.c draws him, as a
   sprite, between what is behind him and the front of the cabin, and says when a ride begins and how far it is.

   The engine keeps a ride's corners, in space, with their texture places and colours, and its geometry unit turns and projects them: by one matrix for what
   stands still and by another for what goes up with the lift. What it can't, because it is partly too near or far out, it hands back, and ride_shape cuts it.
   The doors and the flames change their shape, so the SH-2 works them out. It has 1,680,000 clocks for a picture, about three for an instruction, and 90 for
   what it fetches from the DDR, so a ride's points and shapes are copied into the work RAM as it begins. The river (charon_styx.h) has the same tables, but its
   points are still turned here, each once, by ride_project.

   x to the right, y up from the street, z away from us; the tables are in 1/512 m, all else as seen from the camera in 1/2^22 m. at counts a ride's pictures. */
#define RIDE_MID        118                         /* Where straight ahead is on the screen: the lens is moved, not tilted, so what is upright stays so */
#define RIDE_LEVEL      44
#define RIDE_WIDE       260                         /* Dots at a depth of 1 m for 1 m across */
#define M(v)            ((s32)((v) * 4194304.0))    /* Only of constants */
#define RIDE_NEAR       M(.5)
#define RIDE_WALL       2816                        /* The hospital's front, 5.5 m */

typedef struct { s32 x, y, z; u32 uv, rgb; } corner_t;
typedef struct { s16 x, y, z, none; } ride_point_t;
typedef struct { u32 a, b; u16 p[4], first, n; } ride_shape_t;      /* TRI_A and TRI_B of its first triangle, and its corners in the engine */
static struct { s32 sin, cos, x, y, z, up; u32 corner, triangles, lost, ride; s32 mid, level; } eye;      /* sin and cos of 8192; x and z of the camera, turned; y its height; ride: 1 and more once its tables are there */
static ride_point_t ride_point[RIDE_POINTS];
static ride_shape_t ride_shapes[RIDE_SHAPES];
static u32          ride_xy[RIDE_POINTS], ride_w[RIDE_POINTS];      /* As the engine wants them; w has ride_project's answer in bits 5:0. Only the river's */
static u32          ride_runs[32], ride_run_n;      /* Which corners stand still (matrix 0), and which go up (1): each as TE_RUN wants it */

static s32 along(s32 at, s32 a, s32 b) { return at <= a ? 0 : at >= b ? F(1) : (at - a) * 65536 / (b - a); }
static void ride_look(s32 ride, s32 at)             /* Where the lift is, and we: round it, from above */
{
    s32 f = along(at, RIDE_RISES, RIDE_THERE), yaw, q, x, z;
    f = mul(mul(f, f), F(3) - 2 * f); yaw = F(.30) - f / 10; q = mul(yaw, yaw);
    x = yaw - mul(q, yaw) / 6; z = F(1) - q / 2 + mul(q, q) / 24; eye.sin = (x + 4) >> 3; eye.cos = (z + 4) >> 3;
    eye.up = ((ride - 1) * F(3.5) + F(.6) + f * 3 + f / 2) * 64; eye.y = eye.up + M(2.1);
    x = -5 * x; z = F(5) - 5 * z;                   /* The camera, in 1/65536 m */
    eye.x = (s32)(((s64)x * eye.cos - (s64)z * eye.sin) >> 7); eye.z = (s32)(((s64)x * eye.sin + (s64)z * eye.cos) >> 7);
}
static inline s32 high(s32 a, s32 b) { return (s32)((s64)a * b >> 32); }
/* Where a point is on the screen. The answer: in bits 4:0 what it is outside of, the nearest depth and four sides that lie outside the screen's; a shape
   whose points are all outside of the same isn't seen. Bit 5: so near or so far out (4 to the side for 1 of depth, 1,040 dots) that its shapes have to be cut */
static inline u32 ride_project(s32 x, s32 y, s32 z, u32 *xy, u32 *w)
{
    s32 q; u32 out = (u32)(z < RIDE_NEAR) | (u32)(z + x < 0) << 1 | (u32)(z - x < 0) << 2 | (u32)(z + y < 0) << 3 | (u32)(z - y < 0) << 4;
    if (out && (z < RIDE_NEAR || 4 * z < abs_(x) || 4 * z < abs_(y))) { *w = out |= 32; return out; }
    q = (s32)((16u * RIDE_WIDE << 19) / ((u32)z >> 13));                        /* Dots, 16 a dot, for one of 2^-22 m, 32 bits after the point */
    *xy = XY(eye.level - high(y, q), eye.mid + high(x, q)); q = high(q, 33038210); *w = (u32)(q > 65535 ? 65535 : q) << 16 | out;       /* q / 130 is 65536 at .5 m */
    return out;
}
static inline void ride_turn(corner_t *c, s32 x, s32 y, s32 z)     /* Of 1/512 m; y as it comes out */
{
    c->x = (s16)x * (s16)eye.cos - (s16)z * (s16)eye.sin - eye.x; c->y = y - eye.y; c->z = (s16)x * (s16)eye.sin + (s16)z * (s16)eye.cos - eye.z;
}
static s32 ride_inside(const corner_t *c, s32 side)
{
    return side == 0 ? c->z - RIDE_NEAR : side == 1 ? 4 * c->z + c->x : side == 2 ? 4 * c->z - c->x : side == 3 ? 4 * c->z + c->y : 4 * c->z - c->y;
}
static s32 mixed(s32 a, s32 b, s32 f) { return a + (s32)(((s64)(b - a) * f) >> 16); }
static u32 mixed_pair(u32 a, u32 b, s32 f, u32 bits)        /* bits of 16 or 8: each part by itself */
{
    u32 out = 0, at, part = bits == 16 ? 0xFFFF : 0xFF;
    for (at = 0; at < 32; at += bits) out |= (u32)mixed((s32)(a >> at & part), (s32)(b >> at & part), f) << at;
    return out;
}
static void ride_shape(const corner_t *c, s32 n, u32 a, u32 b)      /* Clockwise as seen; what is outside is cut off. Its corners come after all that stay in the engine */
{
    corner_t p[2][9]; const corner_t *q = c; u32 which = 0, first = eye.corner; s32 side, i;
    for (side = 0; side < 5; side++) {
        s32 at[9], out = 0, m = 0, k;
        for (i = 0; i < n; i++) { at[i] = ride_inside(&q[i], side); out += at[i] < 0; }
        if (out == n) return;
        if (!out) continue;
        for (i = 0, k = n - 1; i < n; k = i++) {
            if ((at[k] >= 0) != (at[i] >= 0)) {
                const corner_t *u = &q[k], *v = &q[i]; corner_t *o = &p[which][m++]; s32 part = abs_(at[k]) >> 1, all = part + (abs_(at[i]) >> 1), f;
                while (all >= 1 << 15) { all >>= 1; part >>= 1; }
                f = all ? (part << 16) / all : 0;
                o->x = mixed(u->x, v->x, f); o->y = mixed(u->y, v->y, f); o->z = mixed(u->z, v->z, f); o->uv = mixed_pair(u->uv, v->uv, f, 16); o->rgb = mixed_pair(u->rgb, v->rgb, f, 8);
            }
            if (at[i] >= 0) p[which][m++] = q[i];
        }
        if (m < 3) return;
        q = p[which]; which ^= 1; n = m;
    }
    if (first + (u32)n > 2048) { eye.lost++; return; }
    for (i = 0; i < n; i++, eye.corner++) {
        u32 xy = 0, w; s32 z = max_(q[i].z, RIDE_NEAR);     /* What was cut is on the sides but for a trifle */
        ride_project(max_(-4 * z, min_(4 * z, q[i].x)), max_(-4 * z, min_(4 * z, q[i].y)), z, &xy, &w);
        TE_CORNER(eye.corner, 0, xy); TE_CORNER(eye.corner, 1, w); TE_CORNER(eye.corner, 2, q[i].uv); TE_CORNER(eye.corner, 3, q[i].rgb);
    }
    for (i = 1; i < n - 1; i++, eye.triangles++) { TE_PUT(TE_TRI_A, a | (first + (u32)i) << 11 | first); TE_PUT(TE_TRI_B, b | (first + (u32)i + 1)); }
}
static void ride_begin(s32 ride)                    /* Its tables into the work RAM, and what stays into the engine */
{
    const u32 *w = RIDE[ride].table; u32 i, k, corner = 0;
    for (i = 0; i < RIDE[ride].points; i++, w += 2) { ride_point_t *p = &ride_point[i]; p->x = (s16)(w[0] >> 16); p->y = (s16)w[0]; p->z = (s16)(w[1] >> 16); }
    for (i = 0; i < RIDE[ride].shapes; i++, w += 4) {
        ride_shape_t *s = &ride_shapes[i]; s->n = w[0] & 7; s->first = (u16)corner; s->a = (w[0] & ~7u) | (corner + 1) << 11 | corner; s->b = w[1] | (corner + 2);
        for (k = 0; k < 4; k++) s->p[k] = (u16)(w[2 + k / 2] >> (k & 1 ? 0 : 16));
        corner += s->n;
    }
    for (i = 0; i < corner; i++, w += 2) { TE_CORNER(i, 2, w[0]); TE_CORNER(i, 3, w[1]); }
    for (i = 0; i < N(RIDE_FIRE); i++) if (RIDE[ride].fires >> i & 1) for (k = 0; k < 9; k++, corner++) TE_CORNER(corner, 3, k % 3 ? 0xFF9628 : 0x3C0A00);
    eye.ride = (u32)ride + 1;
}
static void ride_table(s32 ride, u32 i, u32 end)
{
    const ride_shape_t *s = &ride_shapes[i]; const u32 *w = RIDE[ride].table + 2 * RIDE[ride].points + 4 * RIDE[ride].shapes;
    for (; i < end; i++, s++) {
        u32 n = s->n, w0 = ride_w[s->p[0]], w1 = ride_w[s->p[1]], w2 = ride_w[s->p[2]], w3 = ride_w[s->p[3]], at = s->first;     /* A triangle's last point is there twice */
        if (w0 & w1 & w2 & w3 & 31) continue;
        if ((w0 | w1 | w2 | w3) & 32) {
            corner_t c[4]; u32 k;
            for (k = 0; k < n; k++) { const ride_point_t *p = &ride_point[s->p[k]]; ride_turn(&c[k], p->x, p->y * 8192 + (s->p[k] >= RIDE[ride].still ? eye.up : 0), p->z); c[k].uv = w[2 * (at + k)]; c[k].rgb = w[2 * (at + k) + 1]; }
            ride_shape(c, (s32)n, s->a & 0xFFC00000, s->b & 0xFFFF0000); continue;
        }
        TE_CORNER(at, 0, ride_xy[s->p[0]]); TE_CORNER(at, 1, w0); TE_CORNER(at + 1, 0, ride_xy[s->p[1]]); TE_CORNER(at + 1, 1, w1); TE_CORNER(at + 2, 0, ride_xy[s->p[2]]); TE_CORNER(at + 2, 1, w2);
        TE_PUT(TE_TRI_A, s->a); TE_PUT(TE_TRI_B, s->b);
        if (n == 4) { TE_CORNER(at + 3, 0, ride_xy[s->p[3]]); TE_CORNER(at + 3, 1, w3); TE_PUT(TE_TRI_A, s->a + (1 << 11)); TE_PUT(TE_TRI_B, s->b + 1); }
        eye.triangles += n - 2;
    }
}
static void ride_space(s32 ride)                    /* All corners in space: the geometry unit keeps them for the whole ride */
{
    const ride_shape_t *s = ride_shapes; u32 i, k, was = 2;
    for (i = 0, ride_run_n = 0; i < RIDE[ride].shapes; i++, s++) for (k = 0; k < s->n; k++) {
        const ride_point_t *p = &ride_point[s->p[k]]; u32 n = s->first + k, up = s->p[k] >= RIDE[ride].still;
        TE_SPACE(n, 0, XY(p->y, p->x)); TE_SPACE(n, 1, (u32)p->z << 16);
        if (up != was) { if (ride_run_n == N(ride_runs)) { eye.lost++; return; } was = up; ride_runs[ride_run_n++] = TE_CORNERS(up, n, n); }
        else ride_runs[ride_run_n - 1] += 1 << 11;
    }
}
static void ride_turns(void)                        /* The unit begins: where the camera is, and the lift */
{
    u32 i, k;
    TE_PUT(TE_FOCAL, 16 * RIDE_WIDE << 16 | 16 * RIDE_WIDE); TE_PUT(TE_MIDDLE, (u32)eye.mid << 16 | (u32)eye.level); TE_PUT(TE_NEAREST, 65535);     /* .5 m, but for a trifle */
    for (k = 0; k < 2; k++) {
        TE_MATRIX(k, 0, (u32)(2 * eye.cos) << 16); TE_MATRIX(k, 1, (u32)(-2 * eye.sin) << 16); TE_MATRIX(k, 2, 1u << 30); TE_MATRIX(k, 3, (u32)(2 * eye.sin) << 16); TE_MATRIX(k, 4, (u32)(2 * eye.cos) << 16);
        TE_MATRIX(k, 5, (u32)(-eye.x >> 5)); TE_MATRIX(k, 6, (u32)(((k ? eye.up : 0) - eye.y) >> 5)); TE_MATRIX(k, 7, (u32)(-eye.z >> 5));
    }
    for (i = 0; i < ride_run_n; i++) TE_PUT(TE_RUN, ride_runs[i]);
}
static void ride_hand(u32 i, u32 end)               /* Shapes to the unit: it drops those that can't be seen */
{
    const ride_shape_t *s = &ride_shapes[i];
    for (; i < end; i++, s++) {
        TE_PUT(TE_TRI_A, s->a); TE_PUT(TE_TRI_B, s->b);
        if (s->n == 4) { TE_PUT(TE_TRI_A, s->a + (1 << 11)); TE_PUT(TE_TRI_B, s->b + 1); }
        eye.triangles += s->n - 2u;
    }
}
static void ride_cut(s32 ride)                      /* Those that it hands back, when it has looked at all */
{
    const u32 *w = RIDE[ride].table + 2 * RIDE[ride].points + 4 * RIDE[ride].shapes; u32 n, k;
    while (TE_STATE & TE_TURNS) ;
    for (n = TE_GET(TE_CUT_STAT); n; n--) {
        u32 a = TE_GET(TE_CUT_A), b = TE_GET(TE_CUT_B), at[3]; corner_t c[3]; at[0] = a & 2047; at[1] = a >> 11 & 2047; at[2] = b & 2047;
        for (k = 0; k < 3; k++) {
            u32 low = 0, high_ = RIDE[ride].shapes, m, q; const ride_point_t *p;
            while (high_ - low > 1) { m = (low + high_) >> 1; if (ride_shapes[m].first <= at[k]) low = m; else high_ = m; }        /* Whose corner it is */
            q = ride_shapes[low].p[at[k] - ride_shapes[low].first]; p = &ride_point[q];
            ride_turn(&c[k], p->x, p->y * 8192 + (q >= RIDE[ride].still ? eye.up : 0), p->z); c[k].uv = w[2 * at[k]]; c[k].rgb = w[2 * at[k] + 1];
        }
        ride_shape(c, 3, a & 0xFFC00000, b & 0xFFFF0000);
    }
}
static void ride_face(s32 x0, s32 x1, s32 y0, s32 y1, s32 z, u32 above, u32 below)     /* Upright, towards us */
{
    corner_t c[4]; s32 i;
    for (i = 0; i < 4; i++) { ride_turn(&c[i], i == 0 || i == 3 ? x0 : x1, (i < 2 ? y1 : y0) * 8192, z); c[i].uv = 0; c[i].rgb = i < 2 ? above : below; }
    ride_shape(c, 4, 0, 0);
}
static void ride_doors(s32 ride, s32 at)            /* Those that he comes from and goes to */
{
    s32 k;
    for (k = ride; k < ride + 2; k++) {
        s32 y = (k - 1) * 1792 + 307, open = k == ride ? F(1) - along(at, 4, 28) : along(at, RIDE_THERE + 4, RIDE_THERE + 28), w = 146 * ((F(1) - open) >> 8) >> 8, z = RIDE_WALL - 20;
        if (w > 5) { ride_face(-148, w - 148, y, y + 461, z, RIDE_DOOR_1, RIDE_DOOR_0); ride_face(148 - w, 148, y, y + 461, z, RIDE_DOOR_1, RIDE_DOOR_0); }
        if (w > 51) { s32 x = 148 - w * 9 / 16; ride_face(-x - 15, 15 - x, y + 256, y + 389, z - 3, 0xCEC48C, 0xCEC48C); ride_face(x - 15, x + 15, y + 256, y + 389, z - 3, 0xCEC48C, 0xCEC48C); }
        ride_face(-51, 51, y + 471, y + 492, z + 5, open ? 0x5AE678 : 0xC83228, open ? 0x5AE678 : 0xC83228);
    }
}
static void ride_flames(s32 ride, s32 at, u32 corner)
{
    u32 i, k, j, r;
    for (i = 0; i < N(RIDE_FIRE); i++) if (RIDE[ride].fires >> i & 1) {
        const s16 *f = RIDE_FIRE[i]; s32 w = f[3]; corner_t c[3];
        r = ((u32)at / 4 * 32 + i) * 2654435761u; r ^= r >> 15;     /* Its own chance: the game's isn't touched, so a ride changes nothing after it */
        for (k = 0; k < 3; k++, corner += 3) {
            s32 x = f[0] + (w * (s32)(2 * k + 1) * 43 >> 8), e = 358 + (s32)((r >> 8 & 255) * 77 >> 5), s = (s32)(r & 127) * 2 - 128, wide = w * 9 >> 5; u32 all = 31, any = 0, out;
            r = r * 1664525u + 1013904223u; r ^= r >> 13;
            ride_turn(&c[0], x + s, (f[1] + e) * 8192, f[2]); ride_turn(&c[1], x + wide, f[1] * 8192, f[2]); ride_turn(&c[2], x - wide, f[1] * 8192, f[2]);
            for (j = 0; j < 3; j++) { u32 xy = 0, q; out = ride_project(c[j].x, c[j].y, c[j].z, &xy, &q); all &= out; any |= out & 32; if (!any) { TE_CORNER(corner + j, 0, xy); TE_CORNER(corner + j, 1, q); } }
            if (all) continue;
            if (any) { c[0].uv = c[1].uv = c[2].uv = 0; c[0].rgb = 0x3C0A00; c[1].rgb = c[2].rgb = 0xFF9628; ride_shape(c, 3, TRI_ADD | TRI_BOTH, 0); continue; }
            TE_PUT(TE_TRI_A, TRI_ADD | TRI_BOTH | (corner + 1) << 11 | corner); TE_PUT(TE_TRI_B, corner + 2); eye.triangles++;
        }
    }
}
static void ride_triangles(s32 ride, s32 at)        /* ride: 0 up from the basement, 1 from floor one, 2 from floor two */
{
    u32 i, fires;
    if (eye.ride != (u32)ride + 1) { ride_begin(ride); ride_space(ride); }
    ride_look(ride, at); eye.triangles = 0; eye.mid = 16 * RIDE_MID; eye.level = 16 * RIDE_LEVEL; ride_turns();
    for (i = RIDE[ride].fires, fires = 0; i; i &= i - 1) fires++;
    eye.corner = RIDE[ride].corners + 9 * fires;
    ride_hand(0, RIDE[ride].solid);
    ride_doors(ride, at); ride_cut(ride);
    ride_flames(ride, at, RIDE[ride].corners);      /* Light and glass come after all that is solid */
    ride_hand(RIDE[ride].solid, RIDE[ride].shapes); ride_cut(ride);
    TE_PUT(TE_COMMIT, 1);
}
static void ride_place(s32 on, s32 *x, s32 *y)      /* Where he stands on the screen, in units of the map; on: how far he has gone to the door */
{
    corner_t c; u32 xy = 0, w;
    ride_turn(&c, 0, eye.up, 2570 + (on * 7 >> 11)); ride_project(c.x, c.y, c.z, &xy, &w); *x = ((s32)xy >> 16) * 4096; *y = (s32)(s16)xy * 4096;
}
static void ride_setup(void)
{
    u32 i;
    TE_PUT(TE_CTRL, 0);
    TE_PUT(TE_PAL_ADR, 0);  for (i = 0; i < N(RIDE_COLOR); i++) TE_PUT(TE_PAL_DAT, RIDE_COLOR[i]);
    TE_PUT(TE_TEX_NUM, 0);  for (i = 0; i < N(RIDE_TEXTURE); i++) TE_PUT(TE_TEX_DAT, RIDE_TEXTURE[i]);
}
