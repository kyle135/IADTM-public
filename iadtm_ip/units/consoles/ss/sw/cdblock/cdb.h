/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * The Saturn CD block's logic (Saturn Gate 10 step 3, doc/SS_GATE10.md): the drive's states,
 * play ranges and repeat, the 24 selectors, the 200-sector buffer, transfers to and from the
 * host. From Sega's ST-38-R1 ("ST-38") and ST-162 ("162"); what they leave open is marked
 * VERIFY in cdb.c. One function per function of theirs; cdb_cr.h makes these calls of the
 * host's CR1-CR4.
 *
 * The caller (the firmware, or cdb_host.c in the tests) reports what happens:
 *   cdb_sector     the sector asked for first was handed over (ss_qk7_cdbuf's delivery)
 *   cdb_period     a subcode period: 75 or 150 a second while playing, 60 otherwise
 *   cdb_second, cdb_lid, cdb_audio_done
 * and gives the hardware's side, the hal_ functions. No interrupts in here: call it from
 * one place.
 */
#ifndef CDB_H
#define CDB_H
#include <stdint.h>
typedef uint8_t  u8;
typedef uint16_t u16;
typedef uint32_t u32;

enum { CDB_SEL = 24, CDB_BUF = 200, CDB_SLOTS = 256, CDB_AHEAD = 12, CDB_NUL = 0xFF };
enum { CDB_FILES = 254, CDB_NOFID = 0xFFFFFF };  /* Files held, besides the directory and its parent */
enum { CDB_END = 0xFFFF };                      /* A sector position: the last; a count: to the last */
enum { CDB_FAD0 = 150, CDB_NOFAD = 0xFFFFFF };
enum { CDB_SEEK_PERIODS = 10, CDB_SCAN_STEP = 12 };     /* Ours: the manuals give no times */

typedef enum { CDB_OK, CDB_WAIT, CDB_REJECT } cdb_ret;
/* 162 7.2.4 */
enum { ST_BUSY, ST_PAUSE, ST_STANDBY, ST_PLAY, ST_SEEK, ST_SCAN, ST_OPEN, ST_NODISC, ST_RETRY, ST_ERROR };
/* The interrupt causes this logic sets (162 3.1). CMOK is the command interface's. */
enum { H_DRDY = 2, H_CSCT = 4, H_BFUL = 8, H_PEND = 0x10, H_DCHG = 0x20, H_ESEL = 0x40, H_EHST = 0x80,
       H_ECPY = 0x100, H_EFLS = 0x200, H_SCDQ = 0x400 };

/* A position (162 6.4): v is a FAD (a play range's end: a number of sectors), or track << 8 | index */
enum { POS_DFL, POS_FAD, POS_TNO, POS_NOCHG };
typedef struct { u8 type; u32 v; } cdb_pos;

typedef struct { u8 status, flgrep, ctladr, tno, idx; u32 fad; } cdb_report;
typedef struct { u8 fn, cn, smmsk, smval, cimsk, cival; } cdb_subh;
typedef struct { u32 fad; u8 fn, cn, sm, ci; } cdb_sct;

/* The disc, from its image's header and index table (sw/tools/ss_disc_image.py) */
typedef struct {
    u8  first, last;
    u32 leadout;                                /* Its FAD */
    const u32 *track;                           /* Track t at [t - 1]: control/ADR << 24 | sector */
    const u32 *index;                           /* In the disc's order: number << 24 | sector */
    u16 n_index;
} cdb_disc;

/* ---- The hardware's side ---------------------------------------------------------------- */
void hal_read(u32 fad, u8 slot);                /* Read this sector into the slot, after those asked for */
void hal_flush(void);                           /* Forget what was asked for and not delivered */
void hal_pace(int on, int fast);                /* Deliver the sectors asked for, at 1x or 2x */
void hal_audio(u8 slot);                        /* Play the slot; then cdb_audio_done */
void hal_header(u8 slot, u8 h[8]);              /* The slot's bytes 12-19: header and subheader */

void hal_words(u8 slot, u16 first, u32 *w, u16 n);  /* n longwords of it, the first byte highest */

/* ---- Events ----------------------------------------------------------------------------- */
void cdb_power_on(void);                        /* The lid closed, no disc looked for yet: BUSY */
void cdb_lid(int open, const cdb_disc *d);      /* Closed: d is what is in it, 0 for no disc */
void cdb_sector(int err);
void cdb_period(void);
void cdb_second(void);
void cdb_audio_done(u8 slot);
extern u16 cdb_hirq;                            /* Causes set since the caller cleared it */

/* ---- 162 8.2.1-8.2.3: common, drive, subcode -------------------------------------------- */
void    cdb_get_report(cdb_report *r);
cdb_ret cdb_toc(u32 toc[102]);
cdb_ret cdb_session(u8 n, u32 *ses);
cdb_ret cdb_init(u8 flags, u16 standby, u8 ecc, u8 retry);
cdb_ret cdb_open(void);
cdb_ret cdb_play(cdb_pos start, cdb_pos end, u8 mode);
cdb_ret cdb_seek(cdb_pos pos);
cdb_ret cdb_scan(int reverse);
cdb_ret cdb_subq(u8 q[10]);
/* ---- 8.2.4, 8.2.5: the CD device and the selectors ---------------------------------------- */
cdb_ret cdb_set_cd(u8 filter);
u8      cdb_get_cd(void);
u8      cdb_last_buf(void);
cdb_ret cdb_set_range(u8 f, u32 fad, u32 num);
cdb_ret cdb_get_range(u8 f, u32 *fad, u32 *num);
cdb_ret cdb_set_subh(u8 f, const cdb_subh *s);
cdb_ret cdb_get_subh(u8 f, cdb_subh *s);
cdb_ret cdb_set_mode(u8 f, u8 mode);
cdb_ret cdb_get_mode(u8 f, u8 *mode);
cdb_ret cdb_set_con(u8 f, u8 which, u8 buf, u8 other);
cdb_ret cdb_get_con(u8 f, u8 *buf, u8 *other);
cdb_ret cdb_reset_sel(u8 flags, u8 buf);
/* ---- 8.2.6, 8.2.7: the buffer --------------------------------------------------------------- */
u16     cdb_free(void);
cdb_ret cdb_count(u8 buf, u16 *n);
cdb_ret cdb_calc_size(u8 buf, u16 pos, u16 num);
u32     cdb_get_size(void);                     /* Words */
cdb_ret cdb_info(u8 buf, u16 pos, cdb_sct *s);
cdb_ret cdb_search(u8 buf, u16 pos, u32 fad);
void    cdb_get_search(u8 *buf, u16 *pos, u32 *fad);
cdb_ret cdb_set_len(u8 get, u8 put);            /* 0: 2048 bytes, 1: 2336, 2: 2340, 3: 2352, FFh: no change */
cdb_ret cdb_get(u8 buf, u16 pos, u16 num, int del);
cdb_ret cdb_del(u8 buf, u16 pos, u16 num);
cdb_ret cdb_put(u8 filter, u16 num);
cdb_ret cdb_copy(u8 buf, u16 pos, u16 num, u8 filter, int move);
/* The transfer that get or put prepared: n pieces, each `words` words from byte `ofs` of a slot */
u16     cdb_xfer_n(void);
void    cdb_xfer_piece(u16 i, u8 *slot, u16 *ofs, u16 *words);
int32_t cdb_xfer_end(u32 host_words);           /* Words transferred that count; -1: there was no transfer */
/* ---- 8.2.8: the disc's files (ISO 9660). fid: 0 the directory, 1 its parent, then its records in order */
cdb_ret cdb_chg_dir(u8 filter, u32 fid);        /* CDB_NOFID: the root */
cdb_ret cdb_read_dir(u8 filter, u32 fid);       /* Hold the files from fid on */
cdb_ret cdb_file_scope(u32 *first, u16 *n, u8 *end);
cdb_ret cdb_file_info(u32 fid, const u32 **w, u16 *files);      /* Three longwords a file; CDB_NOFID: all */
cdb_ret cdb_read_file(u8 filter, u32 fid, u32 offset);
cdb_ret cdb_abort_file(void);
/* ---- The disc check: read the first sector; then (EFLS) 4 for a Saturn disc, else 0 */
cdb_ret cdb_check(void);
u8      cdb_checked(void);
#endif
