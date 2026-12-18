/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   cdb_screen.c

  Text pages of the CD block probe's log. A page is a title line, a column line and
  CDB_ROWS records; a record line is

      TAG V0   V1   V2   V3   V4   V5   TICKS
      D21 0001 FFFF 0700 0201 0000 0400 000002A1

  with "----" for a value that was not read. Cells are 6 x 8 pixels in a 512-wide
  8-bit bitmap: colour 0 is the background, 1 the text, 2 the title lines. Only 16-bit
  writes are used, two pixels at a time. Also built for the host (screen_check.c).
  The SCU probe (sw/scu_probe, magic "SCUP") shares it: only the title differs.
---------------------------------------------------------------------------------------*/
#include "cdb_log.h"
#include "cdb_font.h"

#define BMP_W    512                    /* bitmap width in pixels */
#define SCR_H    224
#define X0       16                     /* left margin (overscan) */
#define Y0       8                      /* top margin */
#define CDB_ROWS 23                     /* records per page */

static void put_char(volatile uint16_t *vram, int col, int row, char c, uint8_t colour)
{
    const unsigned char *g = cdb_font[(unsigned char)c & 0x7F];
    int x = X0 + col * 6, y = Y0 + row * 8;
    for (int r = 0; r < 8; r++) {
        unsigned bits = (r < 7) ? g[r] : 0;      /* five columns, bit 4 leftmost */
        volatile uint16_t *p = vram + ((y + r) * BMP_W + x) / 2;
        for (int k = 0; k < 3; k++) {            /* six pixels, two per write */
            int c0 = 2 * k, c1 = 2 * k + 1;
            uint16_t hi = (c0 < 5 && (bits >> (4 - c0)) & 1) ? colour : 0;
            uint16_t lo = (c1 < 5 && (bits >> (4 - c1)) & 1) ? colour : 0;
            p[k] = (uint16_t)((hi << 8) | lo);   /* big-endian: left pixel high */
        }
    }
}

static int put_str(volatile uint16_t *vram, int col, int row, const char *s, uint8_t colour)
{
    while (*s)
        put_char(vram, col++, row, *s++, colour);
    return col;
}

static int put_hex(volatile uint16_t *vram, int col, int row, uint32_t v, int digits,
                   uint8_t colour)
{
    static const char hex[] = "0123456789ABCDEF";
    for (int i = digits - 1; i >= 0; i--)
        put_char(vram, col++, row, hex[(v >> (4 * i)) & 0xF], colour);
    return col;
}

unsigned cdb_pages(const struct cdb_log *log)
{
    unsigned n = log->count;
    return n == 0 ? 1 : (n + CDB_ROWS - 1) / CDB_ROWS;
}

void cdb_draw(volatile uint16_t *vram, const struct cdb_log *log, unsigned page)
{
    unsigned pages = cdb_pages(log);
    if (page >= pages)
        page = pages - 1;

    for (int y = 0; y < SCR_H; y++)              /* clear the visible part */
        for (int x = 0; x < 320; x += 2)
            vram[(y * BMP_W + x) / 2] = 0;

    int c = put_str(vram, 0, 0, log->magic == 0x53435550u ? "SCU PROBE V"   /* "SCUP" */
                                                           : "CD BLOCK PROBE V", 2);
    c = put_hex(vram, c, 0, log->version, 1, 2);
    c = put_str(vram, c + 1, 0, "STEP ", 2);
    c = (log->step == 0xFF) ? put_str(vram, c, 0, "DONE", 2)
                            : put_hex(vram, c, 0, log->step, 1, 2);
    c = put_str(vram, c + 1, 0, "RECS ", 2);
    c = put_hex(vram, c, 0, log->count, 2, 2);
    c = put_str(vram, c + 1, 0, "PAGE ", 2);
    c = put_hex(vram, c, 0, page + 1, 1, 2);
    c = put_str(vram, c, 0, "/", 2);
    put_hex(vram, c, 0, pages, 1, 2);
    put_str(vram, 0, 1, "TAG V0   V1   V2   V3   V4   V5   TICKS", 2);

    for (unsigned i = 0; i < CDB_ROWS; i++) {
        unsigned n = page * CDB_ROWS + i;
        if (n >= log->count)
            break;
        const struct cdb_rec *r = &log->r[n];
        int row = 2 + (int)i;
        c = put_hex(vram, 0, row, r->tag, 3, 1);
        for (int k = 0; k < 6; k++)
            c = (r->valid >> k) & 1 ? put_hex(vram, c + 1, row, r->v[k], 4, 1)
                                    : put_str(vram, c + 1, row, "----", 1);
        put_hex(vram, c + 1, row, r->t, 8, 1);
    }
}
