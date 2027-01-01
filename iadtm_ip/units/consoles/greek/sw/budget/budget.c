/* Author: Kyle D. Gilsdorf */
/* Shows the scenes of the sprite engine's clock budget one after another and writes down what the engine itself counts: STAT_LINE, the
   clocks of each picture's busiest line, and STAT_LOST, lines that weren't finished. A program for the DDR, as Charon is; budget_scenes.py
   makes the scenes and says what the budget expects, and the results are read out of the DDR over JTAG (make budget_board on the
   ZedBoard). The textures are whatever the DDR holds: what is in them costs no clocks. The background is blue while it
   goes on and green when it is over.

   OPTION(0): pictures to count for each scene, 0 for 32. OPTION(1): the first scene, and in bits 31:16 how many, 0 for all */
#include "greek.h"
#define OPTION(n)       (((const volatile u32 *)0x04000008)[n])
#define SCENES          ((const u32 *)0x04040000)   /* How many; then each one's sprites, and 16 words a sprite */
#define RESULT          ((volatile u32 *)0x24080000) /* DONE at the end, scenes, pictures, 0; then STAT_LINE and STAT_LOST of each picture */
#define DONE            0x42554447u
#define SE_STAT_LINE    SE(0x64)
#define SE_STAT_LOST    SE(0x68)

static volatile u32 loaded;
static sprite_t list[2][132];

void game_irq(void) __attribute__((interrupt_handler));
void game_irq(void) { SE_IRQ_STATUS = SE_IRQ_LIST; (void)SE_IRQ_STATUS; loaded++; }

static void picture(void) { u32 seen = loaded; while (loaded == seen) ; }

int main(void)
{
    u32 pictures = OPTION(0) ? OPTION(0) : 32, first = OPTION(1) & 0xFFFF, count = OPTION(1) >> 16, scene, n, i, which = 0;
    const u32 *from = SCENES + 1;
    volatile u32 *to = RESULT + 4;
    if (!count) count = SCENES[0] - first;
    RESULT[0] = 0; RESULT[1] = count; RESULT[2] = pictures; RESULT[3] = first;
    SE_PAL_ADR = 0;
    for (i = 0; i < 1024; i++) SE_PAL_DAT = 0xFF000000u | i * 0x3B7D15u;
    SE_SCREEN = SIZE(640, 480); SE_BACKDROP = 0x000060; list[0][0].ctrl = SPR_END; show_list(list[0]);
    SE_IRQ_STATUS = 0xFF; SE_IRQ_ENABLE = SE_IRQ_LIST; SE_CTRL = SE_CTRL_ON;
    irq_on();
    for (scene = 0; scene < first + count; scene++) {
        u32 sprites = *from++;
        if (scene < first) { from += 16 * sprites; continue; }
        which ^= 1;
        for (i = 0; i < 16 * sprites; i++) ((u32 *)list[which])[i] = *from++;
        list[which][sprites].ctrl = SPR_END;
        show_list(list[which]);
        picture();                              /* Its first picture begins; the counts are still those of the one before */
        for (n = 0; n < pictures; n++) { picture(); *to++ = SE_STAT_LINE; *to++ = SE_STAT_LOST; }
    }
    list[which ^ 1][0].ctrl = SPR_END; show_list(list[which ^ 1]); SE_BACKDROP = 0x006000;
    RESULT[0] = DONE;
    for (;;) ;
}
