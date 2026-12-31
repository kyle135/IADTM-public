/* Author: Kyle D. Gilsdorf */
/* Greek plays a recorded scene from DDR, over and over. sw/charon/art/charon_scene_image.py makes it, and
   describes its words: textures, a palette, and for each picture what is where in the world, front first.
   For each picture this program works out where every sprite is on the screen and writes a new list into work RAM; the
   engine reads the list there and the textures in DDR. The recording says whether the picture has 240
   lines, each shown twice, or 480. Each picture has its own zoom, tint and slant, and
   a sprite may have a size of its own. greek_sound.h plays the sound.
   If there is a program in DDR instead (sw/charon/charon.c), it is started.
   Pad 1 works the recording: Start stops it and lets it go on, Left and Right go 10 seconds back and
   on, L and R a minute, and Select goes to the beginning. */
#include "greek.h"

typedef short s16;
typedef int s32;
typedef long long s64;

#define SCENE           ((const u32 *)0x04000000u)
#define SCENE_MAGIC     0x47524B33u         /* "GRK3" */
#define PROGRAM_MAGIC   0x47524B50u         /* "GRKP": a program, not a scene; the next word is where it starts */
#define MOST            200                 /* Sprites in a list */
enum { MAGIC, PICTURES, FIRST, IMAGES, INDEX, PALETTE, COLORS, LINES, STILL, SOUND = 16 };

static sprite_t      list[2][MOST + 1];
static volatile u32  loaded;                /* Lists that the engine has loaded */

void __attribute__((interrupt_handler)) sprites_irq(void)
{
    SE_IRQ_STATUS = SE_IRQ_LIST;
    (void)SE_IRQ_STATUS;                    /* The write is done before interrupts are back on */
    loaded++;
}

typedef struct { s32 a, d, b, m, n, x0, y0, lean; } view_t;     /* 16 bits after the point: charon_scene_image.py */

#include "greek_sound.h"

static inline s32 mul(s32 x, s32 y) { return (s32)(((s64)x * y) >> 16); }

/* Where a sprite with its corner at texel x, y of the world is on the screen, and what the screen's edge leaves of it. */
static void project(sprite_t *s, s32 x, s32 y, u32 size, const view_t *v, s32 lines)
{
    s32 l = x * v->m + v->x0, t = y * v->n + v->y0;
    s32 r = l + (s32)((size & 0xFFFF) + 1) * v->m, e = t + (s32)((size >> 16) + 1) * v->n;
    s32 top = (t + 32767) >> 16, end = (e + 32767) >> 16, left, right, first = 0;
    if (top < 0) top = 0;
    if (end > lines) end = lines;
    if (v->lean) {
        s32 last = (v->lean * (2 * end - 1 - lines)) >> 1;
        first = (v->lean * (2 * top + 1 - lines)) >> 1;
        left  = (l + (first < last ? first : last) + 32767) >> 16;
        right = (r + (first < last ? last : first) + 32767) >> 16;
    } else {
        left  = (l + 32767) >> 16;
        right = (r + 32767) >> 16;
    }
    if (left < 0) left = 0;
    if (right > 640) right = 640;
    s->xy  = (u32)top << 16 | (u32)left;
    s->box = (u32)(end - top - 1) << 16 | (u32)(right - left - 1);
    s->u0  = (u32)mul((left << 16) + 32768 - first - l, v->a);
    s->v0  = (u32)mul((top << 16) + 32768 - t, v->d);
    s->a   = (u32)v->a;
    s->d   = (u32)v->d;
    s->b   = (u32)v->b;
}

static void make_list(sprite_t *s, u32 n)
{
    const u32 *p = (const u32 *)((const u32 *)SCENE[INDEX])[n];
    const u32 *images = (const u32 *)SCENE[IMAGES];
    const u32 *back = 0;                    /* After a run of sprites from an earlier picture */
    u32 run = 0, count = *p & 0xFF, color = COLOR(16, *p >> 8), lines = SCENE[LINES], i;
    view_t view[2];                         /* The picture's, and that of the score, which stays where it is */
    for (i = 0; i < 8; i++) {
        ((s32 *)&view[0])[i] = (s32)p[1 + i];
        ((s32 *)&view[1])[i] = (s32)SCENE[STILL + i];
    }
    if (count > MOST) count = MOST;
    for (p += 9; count; count--, s++) {
        u32 what = p[0];
        const u32 *image;
        if (!run && what & 0x80000000u) {
            run  = (what >> 24 & 0x7F) + 1;
            back = p + 1;
            p    = (const u32 *)SCENE + (what & 0xFFFFFF);
            what = p[0];
        }
        image = images + 4 * (what & 0xFFFF);
        s->ctrl     = SPR_IDX8 | SPR_AFFINE | (what & 0x10000 ? SPR_ADD : 0);
        s->tex_adr  = image[0];
        s->tex_size = image[1];
        s->tex_row  = image[3];
        s->color    = color;
        if (what & 0x80000) {               /* A size of its own: worked out before */
            s->xy  = p[1];
            s->box = p[2];
            s->u0  = p[3];
            s->v0  = p[4];
            s->a   = p[5];
            s->d   = p[6];
            s->b   = p[7];
            p += 8;
        } else {
            project(s, (s16)p[1], (s32)p[1] >> 16, image[1], &view[what >> 17 & 1], (s32)lines);
            if (image[2]) {                     /* Mirrored: from its right edge, to the left */
                s->u0 = (((image[1] & 0xFFFF) + 1) << 16) - 1 - s->u0;
                s->a  = -s->a;
                s->b  = -s->b;
            }
            p += 2;
        }
        if (run && !--run) p = back;
    }
    s->ctrl = SPR_END;
}

#define SECONDS_10      600                 /* Pictures */
#define MINUTE          3600

/* What the pad makes of the next picture's number */
static u32 steer(u32 n, u32 pictures, u32 *paused)
{
    static u32 held;
    u32 now = PADS, new = now & ~held;
    s32 by = 0;
    held = now;
    if (new & PAD_START) {
        *paused ^= 1;
        if (*paused) sound_stop();
    }
    if (new & PAD_LEFT)  by -= SECONDS_10;
    if (new & PAD_RIGHT) by += SECONDS_10;
    if (new & PAD_L)     by -= MINUTE;
    if (new & PAD_R)     by += MINUTE;
    if (new & PAD_SELECT || (by < 0 && n < (u32)-by)) n = 0;
    else if (by) { n += (u32)by; if (n >= pictures) n = 0; }
    else { if (!*paused && ++n == pictures) n = 0; return n; }
    sound_jump(n);
    return n;
}

int main(void)
{
    const u32 *color;
    u32 n, i, paused = 0;
    while (SCENE[MAGIC] != SCENE_MAGIC)     /* Nothing there: a black screen */
        if (SCENE[MAGIC] == PROGRAM_MAGIC) ((void (*)(void))SCENE[1])();
    color = (const u32 *)SCENE[PALETTE];
    SE_PAL_ADR = 0;
    for (i = 0; i < SCENE[COLORS]; i++) SE_PAL_DAT = color[i];
    SE_SCREEN     = SIZE(640, SCENE[LINES]);
    SE_BACKDROP   = 0;
    n = SCENE[FIRST];
    make_list(list[0], n);
    show_list(list[0]);
    SE_IRQ_STATUS = 0xFF;
    SE_IRQ_ENABLE = SE_IRQ_LIST;
    SE_CTRL       = SE_CTRL_ON | (SCENE[LINES] == 240 ? SE_CTRL_DOUBLE : 0);
    irq_on();
    sound_begin((const u32 *)SCENE[SOUND], n);
    sound_picture(n);
    for (i = 1; ; i++) {
        while (loaded < i) ;                /* List i - 1 is on chip: the other one is free */
        n = steer(n, SCENE[PICTURES], &paused);
        make_list(list[i & 1], n);
        show_list(list[i & 1]);
        if (!paused) sound_picture(n);
    }
}
