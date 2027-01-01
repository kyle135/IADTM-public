/* Author: Kyle D. Gilsdorf */
/* Writes to the DDR without a pause and reads back whether each word is where it belongs, while 40 sprites read their texture from there.
   For loads over Ethernet, which reset Greek in the middle of this (units/consoles/greek/doc/GREEK_ETHERNET_PLAN.md, step 3): if a reset comes between a
   write's address and its data, all later writes could go to the address of the one before. The background is green, and red from the first
   wrong word on. What it has found is at H'4080000, to be read over JTAG (iadtm_fpga/xilinx/zedboard_xc7z020/tcl/ps7_net_resets.tcl). */
#include "greek.h"
#define TEXTURE         0x04040000u
#define RESULT          ((volatile u32 *)0x24080000)    /* ALIVE, rounds, wrong words, the first one's address, what it should be, what it was; ~(rounds ^ wrong) */
#define TESTED          ((volatile u32 *)0x24100000)    /* 1 MB, past the cache */
#define ALIVE           0x44445254u
#define WORDS           64u
static sprite_t list[41];

static inline u32 place(u32 round, u32 i) { return (round * 7919u + i * 4099u) & 0x3FFFFu; }        /* Another row of the DDR each time */
static inline u32 value(u32 round, u32 at) { return (at + round) * 0x9E3779B1u ^ round; }

/* The start-up code wants one; no interrupt is ever let in */
void game_irq(void) __attribute__((interrupt_handler));
void game_irq(void) { }

int main(void)
{
    u32 round, i, wrong = 0;
    for (i = 0; i < 7; i++) RESULT[i] = 0;
    for (i = 0; i < 40; i++) {
        sprite_t *s = &list[i];
        s->ctrl = SPR_ARGB8888; s->xy = XY(20 + i % 8 * 76, 20 + i / 8 * 90); s->box = SIZE(64, 64); s->tex_adr = TEXTURE;
        s->tex_size = SIZE(64, 64); s->tex_row = ROW(256, 0); s->color = COLOR(255, 0xFFFFFF);
    }
    list[40].ctrl = SPR_END;
    SE_SCREEN = SIZE(640, 480); SE_BACKDROP = 0x006000; show_list(list); SE_CTRL = SE_CTRL_ON;
    for (round = 1; ; round++) {
        for (i = 0; i < WORDS; i++) { u32 at = place(round, i); TESTED[at] = value(round, at); }
        for (i = 0; i < WORDS; i++) {
            u32 at = place(round, i), is = TESTED[at];
            if (is == value(round, at)) continue;
            if (!wrong++) { RESULT[3] = (u32)&TESTED[at]; RESULT[4] = value(round, at); RESULT[5] = is; SE_BACKDROP = 0x800000; }
        }
        RESULT[0] = ALIVE; RESULT[1] = round; RESULT[2] = wrong; RESULT[6] = ~(round ^ wrong);
    }
}
