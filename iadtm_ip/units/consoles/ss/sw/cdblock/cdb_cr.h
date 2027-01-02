/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * The host's commands (Saturn Gate 10 steps 5 and 6): CR1-CR4 as eight bytes, the high byte of CR1
 * first, become calls of cdb.c, and their results the eight bytes of the response. The formats
 * are doc/SS_CD_COMMANDS.md's, which has the names of the functions; what they do is in Sega's
 * ST-162. VERIFY: what neither says. Included by fw.c and, for the tests, by cdb_host.c. They give:
 *   cr_get, cr_put   start the transfer of cdb_xfer_piece's pieces to or from the host
 *   cr_own           start one of these n 16-bit words of our own, the high half first; 1524 at most
 *   cr_stop          end it; the 16-bit words the host has moved
 */
static void cr_get(void);
static void cr_put(void);
static void cr_own(const u32 *w, u16 n);
static u32  cr_stop(void);

static u16 own_n;                               /* A transfer of our own words: how many */

static u32 cr24(const u8 *b) { return (u32)b[0] << 16 | b[1] << 8 | b[2]; }
static u16 cr16(const u8 *b) { return b[0] << 8 | b[1]; }
static void to24(u8 *b, u32 v) { b[0] = v >> 16; b[1] = v >> 8; b[2] = v; }
static void to16(u8 *b, u16 v) { b[0] = v >> 8; b[1] = v; }

static cdb_pos cr_pos(const u8 *b)
{
    u32 v = cr24(b);
    if (!v) return (cdb_pos){ POS_DFL, 0 };
    if (v == 0xFFFFFF) return (cdb_pos){ POS_NOCHG, 0 };
    if (v & 0x800000) return (cdb_pos){ POS_FAD, v & 0x7FFFFF };
    return (cdb_pos){ POS_TNO, v & 0xFFFF };
}

/* The status and the CD report. flags: 20h the periodic one, 80h WAIT */
static void cr_report(u8 r[8], u8 flags)
{
    cdb_report p;
    cdb_get_report(&p);
    /* 40h: the host has a transfer to end (162 3.3). VERIFY its bit: 5 and 7 are the BIOS's. With
     * WAIT bits 4-6 are 0. */
    r[0] = p.status | flags | (!(flags & 0x80) && (own_n || cdb_xfer_n()) ? 0x40 : 0);
    r[1] = p.flgrep; r[2] = p.ctladr; r[3] = p.tno; r[4] = p.idx;
    to24(r + 5, p.fad);
}

static cdb_ret cr_words(const u32 *w, u16 n, u8 *r)
{
    cr_own(w, own_n = n);
    to24(r + 1, n);
    cdb_hirq |= H_DRDY;
    return CDB_OK;
}

static void cr_command(const u8 c[8], u8 r[8])
{
    static u32 w[102];
    cdb_ret k = CDB_OK;
    int busy = own_n != 0;
    int data = 1;                               /* The response has more than the report */
    u8 d[8] = { 0 };
    u16 n = 0, pos = cr16(c + 2), num = cr16(c + 6);
    u32 a = 0, b = 0;
    cdb_subh s = { 0 };
    const u32 *info;

    switch (c[0]) {
    /* Common */
    case 0x00: data = 0; break;
    case 0x01: d[2] = 2; d[3] = 1; d[6] = 4; break;     /* As before step 5, with which the BIOS runs. VERIFY */
    case 0x02: k = busy || cdb_xfer_n() ? CDB_WAIT : cdb_toc(w); if (!k) k = cr_words(w, 204, d); break;
    case 0x03: k = cdb_session(c[1], &a); d[4] = a >> 24; to24(d + 5, a); break;
    case 0x04:
        data = 0;
        if ((c[1] & 0x81) == 1) { cr_stop(); own_n = 0; }       /* A soft reset ends a transfer too */
        k = cdb_init(c[1], cr16(c + 2), c[6], c[7]);
        break;
    case 0x05: data = 0; k = cdb_open(); break;
    case 0x06: {
        u32 host = cr_stop();
        int32_t e = busy ? (int32_t)(host < own_n ? host : own_n) : cdb_xfer_end(host);
        own_n = 0;
        to24(d + 1, e);                         /* FFFFFFh: there was none (162 8.2.1 1.10) */
        break;
    }
    /* The drive */
    case 0x10: data = 0; k = cdb_play(cr_pos(c + 1), cr_pos(c + 5), c[4]); break;
    case 0x11: data = 0; k = cdb_seek(cr_pos(c + 1)); break;
    case 0x12: data = 0; k = cdb_scan(c[1]); break;
    /* Subcode. VERIFY: the BIOS has no such command; this is like the TOC's. R-W are not read, so
     * there is never a pack of them */
    case 0x20: {
        u8 q[12] = { 0 };
        if (c[1] > 1) { k = CDB_REJECT; break; }
        if (c[1] || busy || cdb_xfer_n()) { k = CDB_WAIT; break; }
        cdb_subq(q);
        for (int i = 0; i < 3; i++) w[i] = (u32)q[4 * i] << 24 | cr24(q + 4 * i + 1);
        k = cr_words(w, 5, d);
        break;
    }
    /* The CD device and the selectors */
    case 0x30: data = 0; k = cdb_set_cd(c[4]); break;
    case 0x31: d[4] = cdb_get_cd(); break;
    case 0x32: d[4] = cdb_last_buf(); break;
    case 0x40: data = 0; k = cdb_set_range(c[4], cr24(c + 1), cr24(c + 5)); break;
    case 0x41: k = cdb_get_range(c[4], &a, &b); to24(d + 1, a); to24(d + 5, b); break;
    case 0x42:
        data = 0;
        s = (cdb_subh){ .fn = c[5], .cn = c[1], .smmsk = c[2], .smval = c[6], .cimsk = c[3], .cival = c[7] };
        k = cdb_set_subh(c[4], &s);
        break;
    case 0x43:
        k = cdb_get_subh(c[4], &s);
        d[1] = s.cn; d[2] = s.smmsk; d[3] = s.cimsk; d[5] = s.fn; d[6] = s.smval; d[7] = s.cival;
        break;
    case 0x44: data = 0; k = cdb_set_mode(c[4], c[1]); break;
    case 0x45: k = cdb_get_mode(c[4], &d[1]); break;
    case 0x46: data = 0; k = cdb_set_con(c[4], c[1], c[2], c[3]); break;
    case 0x47: k = cdb_get_con(c[4], &d[2], &d[3]); break;
    case 0x48: data = 0; k = cdb_reset_sel(c[1], c[4]); break;
    /* The buffer */
    case 0x50: to16(d + 2, cdb_free()); d[4] = CDB_SEL; to16(d + 6, CDB_BUF); break;
    case 0x51: k = cdb_count(c[4], &n); to16(d + 6, n); break;
    case 0x52: data = 0; k = cdb_calc_size(c[4], pos, num); break;
    case 0x53: to24(d + 1, cdb_get_size()); break;
    case 0x54: {
        cdb_sct t = { 0 };
        k = cdb_info(c[4], pos, &t);
        to24(d + 1, t.fad); d[4] = t.fn; d[5] = t.cn; d[6] = t.sm; d[7] = t.ci;
        break;
    }
    case 0x55: data = 0; k = cdb_search(c[4], pos, cr24(c + 5)); break;
    case 0x56: cdb_get_search(&d[4], &n, &a); to16(d + 2, n); to24(d + 5, a); break;
    case 0x60: data = 0; k = cdb_set_len(c[1], c[2]); break;
    case 0x61:
    case 0x63:
        data = 0;
        k = busy ? CDB_WAIT : cdb_get(c[4], pos, num, c[0] == 0x63);
        if (!k) cr_get();
        break;
    case 0x62: data = 0; k = cdb_del(c[4], pos, num); break;
    case 0x64:
        data = 0;
        k = busy ? CDB_WAIT : cdb_put(c[4], num);
        if (!k && cdb_xfer_n()) cr_put();
        break;
    case 0x65:
    case 0x66: data = 0; k = cdb_copy(c[4], pos, num, c[1], c[0] == 0x66); break;
    case 0x67: break;                           /* No copy fails halfway here */
    /* Files */
    case 0x70: data = 0; k = cdb_chg_dir(c[4], cr24(c + 5)); break;
    case 0x71: data = 0; k = cdb_read_dir(c[4], cr24(c + 5)); break;
    case 0x72: k = cdb_file_scope(&a, &n, &d[4]); to16(d + 2, n); to24(d + 5, a); break;
    case 0x73:
        k = busy || cdb_xfer_n() ? CDB_WAIT : cdb_file_info(cr24(c + 5), &info, &n);
        if (!k) k = cr_words(info, 6 * n, d);
        break;
    case 0x74: data = 0; k = cdb_read_file(c[4], cr24(c + 5), cr24(c + 1)); break;
    case 0x75: data = 0; k = cdb_abort_file(); break;
    /* The disc check (step 7). There is no MPEG card: checked at once, nothing found */
    case 0xE0: data = 0; if (c[3] == 1) cdb_hirq |= 0x800; else k = cdb_check(); break;
    case 0xE1: if (c[3] != 1) d[3] = cdb_checked(); break;
    default: k = CDB_REJECT;                    /* The MPEG card's too */
    }

    if (k == CDB_REJECT) { for (int i = 0; i < 8; i++) r[i] = 0xFF; return; }
    cr_report(r, k == CDB_WAIT ? 0x80 : 0);     /* 162 3.2: with WAIT the status and the report count */
    if (data && !k) for (int i = 1; i < 8; i++) r[i] = d[i];
}
