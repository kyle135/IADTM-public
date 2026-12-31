/* Author: Kyle D. Gilsdorf */
/* Greek plays a recorded scene from DDR, over and over. sw/art/greek_scene_image.py makes it, and
   describes its words: textures, a palette, and for each picture what is drawn where, front first.
   For each picture this program looks up every image and writes a new sprite list into work RAM; the
   engine reads the list there and the textures in DDR. The recording says whether the picture has 240
   lines, each shown twice, or 480. Each picture has its own zoom, tint and slant, and
   a sprite may have a size of its own. */
#include "greek.h"

#define SCENE           ((const u32 *)0x04000000u)
#define SCENE_MAGIC     0x47524B31u         /* "GRK1" */
#define MOST            200                 /* Sprites in a list */
enum { MAGIC, PICTURES, FIRST, IMAGES, INDEX, PALETTE, COLORS, LINES, STEP_A, STEP_D };

static sprite_t      list[2][MOST + 1];
static volatile u32  loaded;                /* Lists that the engine has loaded */

void __attribute__((interrupt_handler)) sprites_irq(void)
{
    SE_IRQ_STATUS = SE_IRQ_LIST;
    (void)SE_IRQ_STATUS;                    /* The write is done before interrupts are back on */
    loaded++;
}

static void make_list(sprite_t *s, u32 n)
{
    const u32 *p = (const u32 *)((const u32 *)SCENE[INDEX])[n];
    const u32 *images = (const u32 *)SCENE[IMAGES];
    u32 count = *p & 0xFF, color = COLOR(16, *p >> 8);
    u32 a = p[1], d = p[2], b = p[3], still_a = SCENE[STEP_A], still_d = SCENE[STEP_D];                 /* The zoom: steps for a dot and for a line; b slants it */
    if (count > MOST) count = MOST;
    for (p += 4; count; count--, s++) {
        const u32 *image = images + 4 * (p[0] & 0xFFFF);
        u32 own = p[0] & 0x80000;
        s->ctrl     = SPR_IDX8 | SPR_AFFINE | (p[0] & 0x10000 ? SPR_ADD : 0);
        s->xy       = p[1];
        s->tex_adr  = image[0];
        s->tex_size = image[1];
        s->box      = p[2];
        s->tex_row  = image[3];
        s->color    = color;
        s->a        = p[0] & 0x20000 ? still_a : a;     /* The score does not zoom */
        s->d        = p[0] & 0x20000 ? still_d : d;
        s->b        = p[0] & 0x20000 ? 0 : b;
        if (p[0] & 0x40000) {               /* Both below 1: they share a word */
            s->u0 = p[3] & 0xFFFF;
            s->v0 = p[3] >> 16;
            p += 4;
        } else {
            s->u0 = p[3];
            s->v0 = p[4];
            p += 5;
        }
        if (own) {                          /* A size of its own */
            s->a = p[0];
            s->d = p[1];
            s->b = p[2];
            p += 3;
        }
    }
    s->ctrl = SPR_END;
}

int main(void)
{
    const u32 *color;
    u32 n, i;
    while (SCENE[MAGIC] != SCENE_MAGIC) ;   /* No scene: a black screen */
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
    for (i = 1; ; i++) {
        while (loaded < i) ;                /* List i - 1 is on chip: the other one is free */
        if (++n == SCENE[PICTURES]) n = 0;
        make_list(list[i & 1], n);
        show_list(list[i & 1]);
    }
}
