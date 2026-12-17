/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   screen_check.c

  Host check of the probe's screen code (make cdb_probe_screen): fills a log with
  sample records, draws page 1 and 2 into a VDP2-shaped bitmap, checks a few pixels
  and writes the pages as PGM images for a look.
---------------------------------------------------------------------------------------*/
#include <stdio.h>
#include <string.h>
#include "cdb_log.h"

static uint16_t vram[512 * 256 / 2];
static struct cdb_log log_;

static int pixel(int x, int y)          /* the left pixel is the high byte */
{
    uint16_t w = vram[(y * 512 + x) / 2];
    return (x & 1) ? (w & 0xFF) : (w >> 8);
}

static void pgm(const char *name)
{
    FILE *f = fopen(name, "wb");
    if (!f) { perror(name); return; }
    fprintf(f, "P5\n320 224\n255\n");
    for (int y = 0; y < 224; y++)
        for (int x = 0; x < 320; x++)
            fputc(pixel(x, y) == 0 ? 0 : pixel(x, y) == 1 ? 255 : 160, f);
    fclose(f);
}

int main(int argc, char **argv)
{
    const char *out = argc > 1 ? argv[1] : ".";
    log_.magic = CDB_MAGIC;
    log_.version = CDB_VERSION;
    log_.step = 0xFF;
    for (unsigned i = 0; i < 30; i++) {
        struct cdb_rec *r = &log_.r[log_.count++];
        r->tag = (uint16_t)(0xD00 + i);
        r->valid = (i == 0) ? 0x1F : 0x3F;
        for (int k = 0; k < 6; k++)
            r->v[k] = (uint16_t)(0x0123 * (k + 1) + i);
        r->t = 0x000002A1u + i;
    }
    int errors = 0;
    if (cdb_pages(&log_) != 2) { printf("FAIL pages %u\n", cdb_pages(&log_)); errors++; }

    char name[512];
    for (unsigned p = 0; p < 2; p++) {
        memset(vram, 0xAA, sizeof vram);
        cdb_draw(vram, &log_, p);
        snprintf(name, sizeof name, "%s/cdb_probe_page%u.pgm", out, p + 1);
        pgm(name);
        if (p == 0) {
            /* 'C' of the title at (16, 8): its top row is .###. */
            if (pixel(16, 8) != 0 || pixel(17, 8) != 2 || pixel(19, 8) != 2 || pixel(20, 8) != 0)
                { printf("FAIL title glyph\n"); errors++; }
            /* the first record's tag "D00" at row 2: 'D' top row ####. */
            if (pixel(16, 24) != 1 || pixel(19, 24) != 1 || pixel(20, 24) != 0)
                { printf("FAIL record glyph\n"); errors++; }
            /* the cleared area is 0 and the right of the bitmap untouched */
            if (pixel(318, 220) != 0 || pixel(400, 100) != 0xAA)
                { printf("FAIL clear\n"); errors++; }
        }
    }
    printf("cdb_probe_screen: %s\n", errors ? "FAIL" : "PASS");
    return errors != 0;
}
