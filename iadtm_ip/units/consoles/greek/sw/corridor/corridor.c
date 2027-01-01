/* Author: Kyle D. Gilsdorf */
/* Along a corridor of the hospital, 72 m of it and then from its beginning again. The triangle engine draws it, with textures; the staff that
   comes towards us are sprites, smaller the farther away. A program for the DDR, as Charon is.

     Up, Down, Left, Right   to walk and turn by oneself; Start goes back to being led
     A                       the corridor at 640 x 480, or at 320 x 240, as it begins
     B                       five times as many of the staff, or as at first

   For the bench (greek_pill_tb): OPTION(0) is the picture to begin with, OPTION(1) adds up 1 the corridor at 640 x 480, 2 more staff,
   4 looking back */
#include "greek.h"
typedef int s32;
typedef short s16;
typedef unsigned char u8;
typedef long long s64;
#include "corridor_data.h"
#ifndef HOST
#define OPTION(n)       (((const volatile u32 *)0x04000008)[n])
#endif

/* Lengths are in 1/65536 m, a turn is 1024. x to the right, y up, z along the corridor */
#define M(v)            ((s32)((v) * 65536))
#define NEAR            M(.5)
#define CELL            M(3)
#define CELLS           24
#define ROUND           (CELLS * CELL)              /* 72 m */
#define STAFF           60
enum { FLOOR, CEILING, WALL, DOOR, POSTER, SIGN = 10 };

static volatile u32 loaded;
static sprite_t list[2][STAFF + 1];
static u32 options;
static u32 corner;                                  /* The next one */
static s32 eye_x, eye_y, eye_z, yaw, alone;         /* alone: he walks by himself */

static inline s32 si(s32 a) { return SINE[a & 1023]; }
static inline s32 co(s32 a) { return SINE[(a + 256) & 1023]; }
static inline s32 mul(s32 a, s32 b) { return (s32)((s64)a * b >> 14); }
static inline s32 around(s32 z) { z %= ROUND; return z < 0 ? z + ROUND : z; }

static void camera(s32 t)
{
    s32 a;
    if (alone) return;
    t %= 1536; a = t * 2 / 3;                       /* 3 m a second */
    eye_z = t * (M(72) / 1536); eye_x = M(.55) * (si(2 * a) >> 6) >> 8; eye_y = M(1.25) + (M(.05) * (si(12 * a) >> 6) >> 8);
    yaw = (26 * si(2 * a + 130) >> 14) + (options & 4 ? 512 : 0);
}

typedef struct { s32 x, y, z, u, v, light; } point_t;   /* As seen: z is the depth */
static point_t seen(s32 x, s32 y, s32 z)
{
    point_t p; s32 far_;
    x -= eye_x; z -= eye_z; far_ = z < 0 ? -z : z;
    p.x = mul(x, co(yaw)) - mul(z, si(yaw)); p.y = y - eye_y; p.z = mul(x, si(yaw)) + mul(z, co(yaw)); p.u = p.v = 0;
    far_ = 136 - far_ / (M(25) / 136); p.light = far_ > 0 ? far_ : 0;
    return p;
}

/* How far a point is inside one of three sides: nearest depth, left, right */
static inline s32 inside(const point_t *p, s32 side) { return side == 0 ? p->z - NEAR : side == 1 ? (p->z >> 2) * 3 + p->x : (p->z >> 2) * 3 - p->x; }
static inline s32 between(s32 a, s32 b, s32 f) { return a + (s32)((s64)(b - a) * f >> 16); }

/* A flat shape of 4 corners, clockwise as seen, with what is outside the sides cut off */
static void quad(const point_t *a, const point_t *b, const point_t *c, const point_t *d, s32 across, s32 down, u32 flags, u32 texture, s32 light)
{
    static const u8 U[4] = { 0, 1, 1, 0 }, V[4] = { 0, 0, 1, 1 };
    point_t p[2][8]; s32 n = 4, side, i, fine = (s32)(options & 1), scale = fine ? 8320 : 4160, mid = fine ? 5120 : 2560, level = fine ? 3840 : 1920; u32 which = 0, first = corner;
    p[0][0] = *a; p[0][1] = *b; p[0][2] = *c; p[0][3] = *d;
    for (i = 0; i < 4; i++) { p[0][i].u = U[i] ? across : 0; p[0][i].v = V[i] ? down : 0; }
    for (side = 0; side < 3; side++) {
        const point_t *in = p[which]; point_t *out = p[which ^ 1]; s32 m = 0, k = inside(&in[n - 1], side), outside = 0, at[8];
        for (i = 0; i < n; i++) { at[i] = inside(&in[i], side); outside += at[i] < 0; }
        if (outside == n) return;
        if (!outside) continue;
        for (i = 0; i < n; k = at[i], i++) {
            const point_t *q = &in[i ? i - 1 : n - 1], *r = &in[i];
            if ((k >= 0) != (at[i] >= 0)) {
                s32 near_ = k < 0 ? -k : k, all = near_ + (at[i] < 0 ? -at[i] : at[i]), f; point_t *o = &out[m++];
                while (all >= 1 << 15) { all >>= 1; near_ >>= 1; }
                f = all ? (near_ << 16) / all : 0;
                o->x = between(q->x, r->x, f); o->y = between(q->y, r->y, f); o->z = between(q->z, r->z, f);
                o->u = between(q->u, r->u, f); o->v = between(q->v, r->v, f); o->light = between(q->light, r->light, f);
            }
            if (at[i] >= 0) out[m++] = *r;
        }
        which ^= 1; n = m;
        if (n < 3) return;
    }
    for (i = 0; i < n; i++, corner++) {
        const point_t *q = &p[which][i]; s32 z = q->z < NEAR ? NEAR : q->z, over = (s32)(0x80000000u / (u32)z), l = q->light * light >> 7;
        TE_CORNER(corner, 0, XY(level - (s32)((s64)(s32)((s64)q->y * over >> 17) * scale >> 14), mid + (s32)((s64)(s32)((s64)q->x * over >> 17) * scale >> 14)));
        TE_CORNER(corner, 1, (u32)(over > 65535 ? 65535 : over) << 16);
        TE_CORNER(corner, 2, (u32)(q->u < 0 ? 0 : q->u) << 16 | (u32)(q->v < 0 ? 0 : q->v));
        TE_CORNER(corner, 3, (u32)(l * 31 >> 5) << 16 | (u32)l << 8 | (u32)l);
    }
    for (i = 1; i < n - 1; i++) { TE_PUT(TE_TRI_A, TRI_TEXTURE | flags | (first + (u32)i) << 11 | first); TE_PUT(TE_TRI_B, TRI_TEX(texture) | (first + (u32)i + 1)); }
}

static u32 left_wall(s32 k)  { return k % 3 == 1 ? DOOR : k % 3 == 2 ? POSTER + (u32)k / 3 % 6 : WALL; }
static u32 right_wall(s32 k) { return k % 4 == 2 ? DOOR : k % 4 == 0 ? POSTER + ((u32)k / 4 + 3) % 6 : WALL; }

static void triangles(s32 t)
{
    point_t ring[20][4]; s32 i, j, here;
    camera(t); corner = 0; here = eye_z / CELL;
    for (i = 0; i < 20; i++) {
        s32 z = (here - 9 + i) * CELL;
        for (j = 0; j < 4; j++) ring[i][j] = seen(j == 0 || j == 3 ? -M(1.6) : M(1.6), j < 2 ? M(2.6) : 0, z);      /* Upper left, upper right, lower right, lower left */
    }
    for (i = 0; i < 19; i++) {
        const point_t *a = ring[i], *b = ring[i + 1]; s32 k = (here - 9 + i + CELLS) % CELLS, light = k % 8 == 5 && (t / 7 % 5 == 1 || t / 3 % 11 == 4) ? 64 : 128;
        quad(&b[3], &b[2], &a[2], &a[3], 2048, 2048, 0, FLOOR, light);
        quad(&a[0], &a[1], &b[1], &b[0], 1024, 1024, 0, CEILING, light);
        quad(&a[0], &b[0], &b[3], &a[3], 2048, 2048, 0, left_wall(k), light);
        quad(&b[1], &a[1], &a[2], &b[2], 2048, 2048, 0, right_wall(k), light);
        if (k % 8 == 3) {                           /* It hangs from the ceiling, for those who come from either side */
            s32 z = (here - 9 + i) * CELL + CELL / 2, back = eye_z > z; point_t s[4];
            for (j = 0; j < 4; j++) s[j] = seen(((j == 0 || j == 3) != back) ? -M(1.4) : M(1.4), j < 2 ? M(2.6) : M(1.9), z);
            quad(&s[0], &s[1], &s[2], &s[3], 4096, 1024, TRI_HOLES, SIGN, light);
        }
    }
    TE_PUT(TE_COMMIT, 1);
}

static void sprites(sprite_t *s, s32 t)
{
    static point_t at[STAFF]; static u8 order[STAFF]; s32 i, j, n = 0, all = options & 2 ? STAFF : STAFF / 5, back = co(yaw) < 0;
    for (i = 0; i < all; i++) {                     /* The nearest first: the sprite engine shows the first in a list in front */
        s32 z = around(i * (ROUND / all) + (i * 7 % 5) * M(.4) - t % 4608 * (ROUND / 4608)) - eye_z; point_t p;
        if (z > ROUND / 2) z -= ROUND;
        if (z < -ROUND / 2) z += ROUND;
        p = seen((i * 5 % 7 - 3) * M(.33), 0, eye_z + z);
        if (p.z < M(1.1) || !p.light) continue;
        p.u = i;
        for (j = n++; j && at[order[j - 1]].z > p.z; j--) order[j] = order[j - 1];
        order[j] = (u8)(n - 1); at[n - 1] = p;
    }
    for (i = 0; i < n; i++) {
        const point_t *p = &at[order[i]]; s32 who = p->u % 4 * 2 + back, over = (s32)(0x80000000u / (u32)p->z), dot = (s32)((s64)742560 * over >> 15);       /* Of its own to one on the screen, in 1/65536 */
        const u32 *image = &IMAGE[3 * (12 * who + (t / 4 + 5 * p->u) % 12)]; s32 w = (s32)(image[1] & 0xFFFF) + 1, h = (s32)(image[1] >> 16) + 1, wide = w * (dot >> 4) >> 12, high = h * (dot >> 4) >> 12, x, y;
        if (wide < 2 || high < 2 || high > 1000) continue;
        x = 320 + ((s32)((s64)p->x * over >> 17) * 65 >> 11) - (FEET[2 * who] * (dot >> 4) >> 12); y = 240 - ((s32)((s64)p->y * over >> 17) * 65 >> 11) - (FEET[2 * who + 1] * (dot >> 4) >> 12);
        if (x > 640 || x + wide < 0) continue;
        s->ctrl = SPR_ARGB8888 | SPR_AFFINE; s->link = 0; s->xy = XY(x, y); s->box = SIZE(wide, high); s->tex_adr = image[0]; s->tex_size = image[1]; s->tex_row = image[2]; s->color = COLOR(16, (u32)p->light * 0x010101u);
        s->a = ((u32)w << 16) / (u32)wide; s->b = s->c = 0; s->d = ((u32)h << 16) / (u32)high; s->u0 = s->a / 2; s->v0 = s->d / 2; s->anim_step = s->anim = 0; s++;
    }
    s->ctrl = SPR_END;
}

static void backdrop(void)
{
    u32 i;
    TE_PUT(TE_BACK_ADR, 0); for (i = 0; i < 480; i++) TE_PUT(TE_BACK_DAT, 0x040408);
    TE_PUT(TE_PAL_ADR, 0);  for (i = 0; i < COLORS; i++) TE_PUT(TE_PAL_DAT, PALETTE[i]);
    TE_PUT(TE_TEX_NUM, 0);  for (i = 0; i < TEXTURES; i++) TE_PUT(TE_TEX_DAT, TEXTURE[i]);
    TE_PUT(TE_CTRL, options & 1 ? TE_CTRL_ON : TE_CTRL_ON | TE_CTRL_DOUBLE);
}
static void screen(void) { SE_SCREEN = SIZE(640, 480); SE_BACKDROP = 0; SE_CTRL = SE_CTRL_ON; }

#ifndef HOST
void game_irq(void) __attribute__((interrupt_handler));
void game_irq(void) { SE_IRQ_STATUS = SE_IRQ_LIST; (void)SE_IRQ_STATUS; loaded++; }

static void walk(u32 pad)
{
    s32 on = pad & PAD_UP ? M(.05) : pad & PAD_DOWN ? -M(.05) : 0;
    if (pad & PAD_LEFT) yaw -= 7;
    if (pad & PAD_RIGHT) yaw += 7;
    eye_x += mul(on, si(yaw)); eye_z = around(eye_z + mul(on, co(yaw)));
    if (eye_x > M(1.05)) eye_x = M(1.05);
    if (eye_x < -M(1.05)) eye_x = -M(1.05);
}

int main(void)
{
    s32 t = (s32)OPTION(0); u32 which = 0, before, held = 0;
    options = OPTION(1);
    backdrop(); triangles(t); sprites(list[0], t);
    while (!(TE_STATE & TE_READY)) ;                /* So that the first picture has both */
    show_list(list[0]);
    SE_IRQ_STATUS = 0xFF; SE_IRQ_ENABLE = SE_IRQ_LIST; before = loaded; screen();
    irq_on();
    for (;;) {
        u32 now = PADS & 0xFFFF, pressed = now & ~held;
        while (loaded == before) ;                  /* A picture has begun, with what was handed over last */
        before = loaded; held = now;
        while (!(TE_STATE & TE_FREE)) ;
        if (now & (PAD_UP | PAD_DOWN | PAD_LEFT | PAD_RIGHT)) { alone = 1; walk(now); }
        if (pressed & PAD_START) alone = 0;
        if (pressed & PAD_A) { options ^= 1; backdrop(); }
        if (pressed & PAD_B) options ^= 2;
        t++; which ^= 1;
        triangles(t); sprites(list[which], t);
        show_list(list[which]);
    }
}
#endif
