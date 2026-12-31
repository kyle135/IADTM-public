/* Author: Kyle D. Gilsdorf */
/* sw/pill/pill.c, sw/corridor/corridor.c or sw/charon/salesman.c on a PC (PROGRAM names it), right to the bit as on the SH-2, shown by the reference models of both engines.

     greek_<program>_host <art.bin> <file> <first picture> <options> <pictures>        640 x 480 dots of 3 bytes a picture, for greek_pill_tb */
#include <stdio.h>
#include <stdlib.h>
typedef unsigned int u32;
/* The models: hvl/c_model/..._dpi.cpp of units/graphics/triangle_engine and sprite_engine */
void triangle_engine_write(u32 adr, u32 data);
void triangle_engine_frame_go(int ready);
void triangle_engine_reset(void), triangle_engine_poke(u32 adr, u32 data);
int triangle_engine_on(void), triangle_engine_width(void), triangle_engine_line(int y, int limit), triangle_engine_kept(void);
u32 triangle_engine_dot(int x);
void *sprite_engine_new(int max_sprites, int line_sprites, int line_width, int cache_kb, int bg_in);
int sprite_engine_write(void *h, u32 adr, u32 data, u32 strobes);
void sprite_engine_poke(void *h, u32 adr, u32 data), sprite_engine_frame_go(void *h, int descriptors), sprite_engine_line_go(void *h, int line);
void sprite_engine_background_on(void *h, int on), sprite_engine_background(void *h, int x, int y, u32 rgb, int pri);
u32 sprite_engine_shown(void *h, int x);

#define HOST
static u32 host_option[2], host_se[64];
#define OPTION(n)       host_option[n]
#define TE_PUT(o, v)    triangle_engine_write(o, v)
#include "greek.h"
#undef SE
#define SE(offset)      host_se[(offset) / 4]
#include PROGRAM

int main(int argc, char **argv)
{
    static unsigned char dots[480][640][3]; static u32 behind[480][640];
    void *model[2]; FILE *f; u32 word, at = 0x04040000; int n, i, m, x, y;
    if (argc != 6) return 1;
    host_option[0] = (u32)atoi(argv[3]); host_option[1] = (u32)atoi(argv[4]); options = OPTION(1);
    for (m = 0; m < 2; m++) model[m] = sprite_engine_new(256, 128, 640, 16, 1);     /* The second for the lines' second time, since something else may be behind them then */
    if (!(f = fopen(argv[1], "rb"))) return 1;
    triangle_engine_reset();
    for (; fread(&word, 4, 1, f) == 1; at += 4) { triangle_engine_poke(at, word); for (m = 0; m < 2; m++) sprite_engine_poke(model[m], at, word); }
    fclose(f);
    if (!(f = fopen(argv[2], "wb"))) return 1;
    backdrop(); screen();
#ifdef SPRITE_COLORS                                /* The program's sprites have a palette */
    for (m = 0; m < 2; m++) { sprite_engine_write(model[m], 0x6C, 0, 15); for (i = 0; i < SPRITE_COLORS; i++) sprite_engine_write(model[m], 0x70, SPRITE_PALETTE[i], 15); }
#endif
    for (n = 0; n < atoi(argv[5]); n++) {
        int twice = SE_CTRL & SE_CTRL_DOUBLE ? 2 : 1, wide;
        triangles((s32)OPTION(0) + n); sprites(list[0], (s32)OPTION(0) + n);
        if (!n) printf("%d corners, %d triangles kept\n", (int)corner, triangle_engine_kept());
        triangle_engine_frame_go(1); wide = 640 / triangle_engine_width();
        for (y = 0; y < 480; y++) { if (y % wide == 0) triangle_engine_line(y / wide, -1); for (x = 0; x < 640; x++) behind[y][x] = triangle_engine_dot(x / wide); }
        for (m = 0; m < twice; m++) {
            for (i = 0; i < (int)(sizeof list[0] / 4); i++) sprite_engine_poke(model[m], 0x03000000 + 4 * (u32)i, ((const u32 *)list[0])[i]);
            sprite_engine_write(model[m], 0x20, SE_CTRL, 15); sprite_engine_write(model[m], 0x24, 0x03000000, 15);
            sprite_engine_write(model[m], 0x28, SE_SCREEN, 15); sprite_engine_write(model[m], 0x2C, SE_BACKDROP, 15);
            sprite_engine_background_on(model[m], triangle_engine_on()); sprite_engine_frame_go(model[m], -1);
            for (y = -2; y < 480 / twice; y++) {
                if (y >= 0) for (x = 0; x < 640; x++) sprite_engine_background(model[m], x, y, behind[twice * y + m][x] & 0xFFFFFF, (int)(behind[twice * y + m][x] >> 24));
                sprite_engine_line_go(model[m], y);
                if (y >= 0) for (x = 0; x < 640; x++) for (i = 0; i < 3; i++) dots[twice * y + m][x][i] = (unsigned char)(sprite_engine_shown(model[m], x) >> (16 - 8 * i));
            }
        }
        fwrite(dots, 1, sizeof dots, f);
    }
    return fclose(f) != 0;
}
