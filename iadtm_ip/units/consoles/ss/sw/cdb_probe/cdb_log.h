/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   cdb_log.h

  The CD block probe's results (doc/SS_GATE3.md, step 6): a header and up to CDB_MAXREC
  records, kept in WRAM-H at CDB_LOG_ADR so a RAM dump carries them too. Each record
  has a tag (three hex digits: step, item, part), six 16-bit values, a mask of which
  values were read, and a time in FRT ticks (the SH-2's clock / 8).
---------------------------------------------------------------------------------------*/
#ifndef CDB_LOG_H
#define CDB_LOG_H

#include <stdint.h>

#define CDB_MAGIC    0x43444250u        /* "CDBP" */
#define CDB_VERSION  1u
#define CDB_MAXREC   160
#define CDB_LOG_ADR  0x260C0000u        /* WRAM-H + H'C0000, cache-through */

struct cdb_rec {
    uint16_t tag;                       /* H'SIP: step, item, part */
    uint16_t v[6];                      /* values */
    uint16_t valid;                     /* bit n: v[n] was read */
    uint32_t t;                         /* FRT ticks (meaning per tag) */
};

struct cdb_log {
    uint32_t magic;
    uint32_t version;
    uint32_t step;                      /* the step running, or H'FF when all done */
    uint32_t count;
    struct cdb_rec r[CDB_MAXREC];
};

/* Draws records into a 512-wide, 8-bit VDP2 bitmap (16-bit writes only). */
void cdb_draw(volatile uint16_t *vram, const struct cdb_log *log, unsigned page);
unsigned cdb_pages(const struct cdb_log *log);

#endif
