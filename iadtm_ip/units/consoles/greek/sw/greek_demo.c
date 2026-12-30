/* Author: Kyle D. Gilsdorf */
/* Greek's first program: four sprites, three of which move with each picture. greek_tb knows the
   same rules and checks every pixel, so what is changed here has to change there.

     front  see-through green bar    100 x 20 at (440, 320), ALPHA 8
            ARGB8888 texture 8 x 8   shown 32 x 32 at (100 + 4 n, 50)
            IDX8 texture 16 x 8      at (300, 200 + 2 n)
     back   red box                  64 x 64 at (500 - 8 n, 300)

   n is the picture's number. At the screen's edges the three turn back. There are two lists: while one is shown the next is made in the other. */
#include "greek.h"

static sprite_t      list[2][5];
static u32           tex_argb[64] __attribute__((aligned(32)));
static u32           tex_idx8[32] __attribute__((aligned(32)));
static volatile u32  loaded;                /* Lists that the engine has loaded */

void __attribute__((interrupt_handler)) sprites_irq(void)
{
    SE_IRQ_STATUS = SE_IRQ_LIST;
    (void)SE_IRQ_STATUS;                    /* The write is done before interrupts are back on */
    loaded++;
}

static void make_textures(void)
{
    u32 x, y, i;
    for (y = 0; y < 8; y++)
        for (x = 0; x < 8; x++)
            tex_argb[8 * y + x] = 0xFF000080u | (x * 32) << 16 | (y * 32) << 8;
    for (i = 0; i < 128; i += 4)            /* Texel 0 is in a word's lowest bits */
        tex_idx8[i / 4] = (i + 1) | (i + 2) << 8 | (i + 3) << 16 | (i + 4) << 24;
    SE_PAL_ADR = 0;
    for (i = 0; i < 256; i++)
        SE_PAL_DAT = 16u << 24 | (i * 7 & 255) << 16 | (255 - i) << 8 | i;
}

static int argb_x, argb_step, idx8_y, idx8_step, box_x, box_step;

static void move(int *at, int *step, int last)
{
    *at += *step;
    if (*at <= 0 || *at >= last) *step = -*step;
}

static void make_list(sprite_t *s)
{
    s[0].ctrl     = SPR_SOLID;
    s[0].xy       = XY(440, 320);
    s[0].box      = SIZE(100, 20);
    s[0].tex_size = SIZE(100, 20);
    s[0].color    = COLOR(8, 0x008000);

    s[1].ctrl     = SPR_ARGB8888 | SPR_AFFINE;
    s[1].xy       = XY(argb_x, 50);
    s[1].box      = SIZE(32, 32);
    s[1].tex_adr  = (u32)tex_argb;
    s[1].tex_size = SIZE(8, 8);
    s[1].tex_row  = 32;
    s[1].color    = COLOR(16, 0x808080);
    s[1].a        = 0x4000;                 /* A quarter of a texel a dot */
    s[1].d        = 0x4000;
    s[1].u0       = 0x2000;
    s[1].v0       = 0x2000;

    s[2].ctrl     = SPR_IDX8;
    s[2].xy       = XY(300, idx8_y);
    s[2].box      = SIZE(16, 8);
    s[2].tex_adr  = (u32)tex_idx8;
    s[2].tex_size = SIZE(16, 8);
    s[2].tex_row  = 16;
    s[2].color    = COLOR(16, 0x808080);

    s[3].ctrl     = SPR_SOLID;
    s[3].xy       = XY(box_x, 300);
    s[3].box      = SIZE(64, 64);
    s[3].tex_size = SIZE(64, 64);
    s[3].color    = COLOR(16, 0x800000);

    s[4].ctrl     = SPR_END;
}

int main(void)
{
    u32 n;
    argb_x = 100;  argb_step = 4;
    idx8_y = 200;  idx8_step = 2;
    box_x  = 500;  box_step  = -8;
    make_textures();
    SE_SCREEN     = SIZE(640, 480);
    SE_BACKDROP   = 0x203040;
    make_list(list[0]);
    show_list(list[0]);
    SE_IRQ_STATUS = 0xFF;
    SE_IRQ_ENABLE = SE_IRQ_LIST;
    SE_CTRL       = 1;
    irq_on();
    for (n = 1; ; n++) {
        while (loaded < n) ;                /* List n - 1 is on chip: the other one is free */
        move(&argb_x, &argb_step, 640 - 32);
        move(&idx8_y, &idx8_step, 480 - 8);
        move(&box_x, &box_step, 640 - 64);
        make_list(list[n & 1]);
        show_list(list[n & 1]);
    }
}
