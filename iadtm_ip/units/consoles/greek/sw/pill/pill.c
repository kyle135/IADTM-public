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
#include "greek_pill.h"
#ifndef HOST
#define OPTION(n)       (((const volatile u32 *)0x04000008)[n])
#endif

static volatile u32 loaded;
static sprite_t list[2][3];
#define options pill_options
#define triangles(t) (pill_triangles(t, 2253), TE_PUT(TE_COMMIT, 1))
#define corner pill_corner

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
    for (i = 0; i < (fine ? 480 : 240); i++) TE_PUT(TE_BACK_DAT, PILL_BACK[i >> fine]);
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
