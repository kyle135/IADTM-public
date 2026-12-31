/* Author: Kyle D. Gilsdorf */
/* The hero of Charon on show: the salesman as he was approved, before he is in the game. Large, and beside that as the game's camera sees him.
   A program for the DDR, as Charon is. sw/charon/art/charon_salesman_image.py draws him.

     Left, Right             turn him; Up, Down   closer, and back
     B, A, X                 he stands, walks, runs
     Y                       finger guns, once, and he goes on with what he did. Left standing he does it by himself
     L, R                    he reads his bill; he is armed
     Select                  his shirt, torn, the gown
     Start                   the show: all of it by itself, as at first, and again when nobody has touched the pad for a while

   For the bench (greek_pill_tb): OPTION(0) is the picture to begin with, OPTION(1) 0 for the show, or 512 + act + 8 clothes + 32 direction + 256 closer */
#include "greek.h"
typedef int s32;
typedef short s16;
typedef unsigned char u8;
#include "salesman_data.h"
#ifndef HOST
#define OPTION(n)       (((const volatile u32 *)0x04000008)[n])
#endif
#define N(a)            ((s32)(sizeof(a) / sizeof(*(a))))
#define QUIET           1200                        /* Pictures without the pad until the show begins again */
#define STANDS_FOR      300                         /* Until he does something about it */
enum { STAND, WALK, RUN, GUNS, BILL, ARMED };
enum { FRONT = 4 };

static volatile u32 loaded;
static sprite_t list[2][12];
static u32 options;
static struct { s32 act, wear, turn, since, close, show, before; } v;     /* before: what he did before the finger guns */

/* What he does in the show, in which clothes, for how many pictures; and how many a direction lasts, 0 to face us */
static const struct { u8 act, wear; s16 lasts, each; } SHOW[] = {
    { STAND, 0, 320, 40 }, { WALK, 0, 384, 48 }, { GUNS, 0, 155, 0 }, { RUN, 0, 288, 36 }, { BILL, 0, 216, 0 }, { ARMED, 0, 256, 32 },
    { STAND, 1, 256, 32 }, { RUN, 1, 288, 36 }, { GUNS, 1, 155, 0 }, { WALK, 2, 384, 48 }, { RUN, 2, 288, 36 }, { GUNS, 2, 155, 0 } };

static void shows(s32 t)
{
    s32 i, all = 0;
    for (i = 0; i < N(SHOW); i++) all += SHOW[i].lasts;
    for (t %= all, i = 0; t >= SHOW[i].lasts; i++) t -= SHOW[i].lasts;
    v.act = SHOW[i].act; v.wear = SHOW[i].wear; v.since = t; v.turn = SHOW[i].each ? (FRONT + t / SHOW[i].each) & 7 : FRONT; v.show = 1; v.close = 0; v.before = STAND;
}
static s32 moment(void)                             /* Which of its pictures an act has come to */
{
    s32 i, t = v.since % LASTS[v.act];
    for (i = FIRST[v.act]; t >= TICKS[i]; i++) t -= TICKS[i];
    return i;
}

static sprite_t *put(sprite_t *s, const image_t *m, s32 x, s32 y, u32 bank, s32 twice)
{
    s->ctrl = SPR_IDX8 | (twice ? SPR_AFFINE : 0); s->link = 0; s->xy = XY(x + (m->x * (1 << twice)), y + (m->y * (1 << twice))); s->box = SIZE(m->w << twice, m->h << twice);
    s->tex_adr = m->adr; s->tex_size = SIZE(m->w, m->h); s->tex_row = ROW((u32)(m->w + 7) & ~7u, bank); s->color = COLOR(16, 0x808080);
    s->a = s->d = 0x10000u >> twice; s->b = s->c = 0; s->u0 = s->v0 = twice ? 0x4000 : 0; s->anim_step = s->anim = 0;
    return s + 1;
}
static sprite_t *bar(sprite_t *s, s32 row)          /* Light on a line of the list of buttons */
{
    s->ctrl = SPR_SOLID | SPR_ADD; s->link = 0; s->xy = XY(PANEL, ROWS + ROW_HIGH * row); s->box = s->tex_size = SIZE(198, ROW_HIGH - 1); s->tex_adr = s->tex_row = 0; s->color = COLOR(16, 0x281C08);
    s->a = s->d = 0x10000; s->b = s->c = s->u0 = s->v0 = s->anim_step = s->anim = 0;
    return s + 1;
}
static void sprites(sprite_t *s, s32 t)
{
    s32 k, at, feet;
    if (options >> 9 & 1) { v.act = (s32)(options & 7); v.wear = (s32)(options >> 3 & 3); v.turn = (s32)(options >> 5 & 7); v.close = (s32)(options >> 8 & 1); v.since = t; }
    else if (v.show || !options) shows(t);
    k = moment(); at = 16 * (MOMENTS * v.wear + k); feet = v.close ? 442 : FLOOR;
    /* What is in front comes first */
    if (v.act == GUNS && k >= FIRST[GUNS] + 4 && k < FIRST[GUNS] + 15) s = put(s, &SIGN[3], STAGE - 108, v.close ? 0 : 160, 0, 0);
    s = put(s, &FRAME[at + v.turn], STAGE, feet, 0, v.close);
    s = put(s, &FRAME[at + 8 + v.turn], PANEL + 98, 153, 0, 0);
    s = put(s, &SIGN[v.wear], PANEL + 3, 182, 0, 0);
    s = bar(s, v.act);
    if (v.show) s = bar(s, 8);
    s = put(s, &BACK[0], 0, 0, 16, 0);
    s->ctrl = SPR_END;
}
#ifdef HOST
static s32 corner;
static void triangles(s32 t) { (void)t; }           /* None: the wall is a sprite */
#endif
static void backdrop(void) { TE_PUT(TE_CTRL, 0); }
static void screen(void)
{
    s32 i;
    SE_PAL_ADR = 0; for (i = 0; i < SPRITE_COLORS; i++) SE_PAL_DAT = SPRITE_PALETTE[i];
    SE_SCREEN = SIZE(640, 480); SE_BACKDROP = 0; SE_CTRL = SE_CTRL_ON;
}

/* One picture on, with what is held and what has just been pressed. Returns whether the show goes on */
static void does(s32 act) { if (act == GUNS && v.act != GUNS) v.before = v.act; v.act = act; v.since = 0; }
static void picture(u32 now, u32 pressed)
{
    static s32 quiet, turns;
    v.since++;
    if (now) quiet = 0; else if (++quiet >= QUIET) v.show = 1;
    if (pressed & PAD_START) { v.show ^= 1; quiet = 0; if (!v.show) return; }
    else if (pressed) v.show = 0;
    if (v.show) return;
    if (v.act == GUNS && v.since >= LASTS[GUNS]) does(v.before);
    if (v.act == STAND && v.since >= STANDS_FOR && !now) does(GUNS);
    if (pressed & PAD_B) does(STAND);
    if (pressed & PAD_A) does(WALK);
    if (pressed & PAD_X) does(RUN);
    if (pressed & PAD_Y) does(GUNS);
    if (pressed & PAD_L) does(BILL);
    if (pressed & PAD_R) does(ARMED);
    if (pressed & PAD_SELECT) v.wear = v.wear == 2 ? 0 : v.wear + 1;
    if (pressed & PAD_UP) v.close = 1;
    if (pressed & PAD_DOWN) v.close = 0;
    if (!(now & (PAD_LEFT | PAD_RIGHT))) turns = 0;
    else if (turns++ % 10 == 0) v.turn = (v.turn + (now & PAD_RIGHT ? 7 : 1)) & 7;
}

#ifndef HOST
void game_irq(void) __attribute__((interrupt_handler));
void game_irq(void) { SE_IRQ_STATUS = SE_IRQ_LIST; (void)SE_IRQ_STATUS; loaded++; }

int main(void)
{
    s32 t = (s32)OPTION(0), was; u32 which = 0, seen, held = 0;
    options = OPTION(1); v.show = !options;
    backdrop(); sprites(list[0], t); show_list(list[0]);
    SE_IRQ_STATUS = 0xFF; SE_IRQ_ENABLE = SE_IRQ_LIST; seen = loaded; screen();
    if (!options) options = 1;                      /* From here on v.show says it */
    irq_on();
    for (;;) {
        u32 now = PADS & 0xFFF, pressed = now & ~held;
        while (loaded == seen) ;                    /* A picture has begun, with what was handed over last */
        seen = loaded; held = now; was = v.show;
        picture(now, pressed);
        t = v.show && !was ? 0 : t + 1; which ^= 1;
        sprites(list[which], t); show_list(list[which]);
    }
}
#endif
