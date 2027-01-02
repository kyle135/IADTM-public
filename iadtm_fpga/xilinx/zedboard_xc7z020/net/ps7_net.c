/* Author: Kyle D. Gilsdorf
   The ZedBoard's loader: files from a PC into the PS DDR over the board's Ethernet, with CPU 0 of the Zynq's PS. It runs from
   the OCM and goes on running beside the console in the PL, which it holds in reset while it writes. README.md has the protocol.
   It starts with ../unpack/ps7_unpack_start.S: caches on, a flat map, the OCM's top 64 KB and all registers uncached.
   No interrupts: one loop looks at the port, the link and the check of the DDR in turn.
   On a PC (-DHOST) it is a test: made-up and damaged frames for frame_in, with an array for the DDR. */
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long long u64;

/* ---- What both sides know; ps7_net.py has the same ---- */
enum { MAGIC = 0x4C4B5247, VERSION = 1, PORT = 18258, CHUNK = 1408, WINDOW = 384 };     /* "GRKL" */
enum { HELLO = 1, BEGIN, DATA, CHECK, RUN, PL, READ, ANSWER = 0x80 };
enum { GOOD = 0, WORKS, NO_SESSION, BAD_RANGE, NOT_ALL, DAMAGED, NOT_CHECKED, WRONG_PART, PL_FAILED, PL_EMPTY };
typedef struct { u32 magic, kind, session, word; } head_t;
#define LOW             0x10000000u                     /* All that may be written: Greek's 256 MB, to the DDR's end */
#define SIZE            0x10000000u
#define PL_LOW          0x00400000u                     /* And a bitstream, which waits here for the PL */
#define PL_ROOM         0x00800000u
#define BOARD_IP        0xC0A84D02u                     /* 192.168.77.2 */
static const u8 board_mac[6] = { 0x02, 0x47, 0x52, 0x4B, 0x00, 0x02 };

/* ---- The board, or the PC in its place ---- */
#ifndef HOST
#define REG(a)          (*(volatile u32 *)(a))
#define GEM(o)          REG(0xE000B000u + (o))
#define DDR(a)          ((u8 *)(a))
enum { RINGS = 512, SENDS = 8, ROOM = 2048 };
#define RX_BUFFER(i)    ((u8 *)(0x00200000u + (i) * ROOM))      /* In the DDR below the console's, cached */
static volatile u32 rx_ring[RINGS][2] __attribute__((section(".port"), aligned(8)));
static volatile u32 tx_ring[SENDS][2] __attribute__((section(".port"), aligned(8)));
static u32 tx_room[SENDS][384] __attribute__((section(".port"), aligned(32)));
static void dsb(void) { __asm__ volatile("dsb" ::: "memory"); }
static void forget(const u8 *p, u32 n) { u32 a = (u32)p & ~31u, e = (u32)p + n; for (; a < e; a += 32) __asm__ volatile("mcr p15, 0, %0, c7, c6, 1" :: "r"(a) : "memory"); dsb(); }
static void write_back(const u8 *p, u32 n) { u32 a = (u32)p & ~31u, e = (u32)p + n; for (; a < e; a += 32) __asm__ volatile("mcr p15, 0, %0, c7, c14, 1" :: "r"(a) : "memory"); dsb(); }
static u32 now(void) { return REG(0xF8F00200); }        /* The global timer, half the CPU's clock: 333 MHz, around in 12.9 s */
#define MS              333333u
static void wait_ms(u32 n) { while (n--) { u32 t = now(); while (now() - t < MS) { } } }
#ifndef PL_MODEL
static u32 pl_read(u32 a) { return REG(a); }
static void pl_write(u32 a, u32 v) { REG(a) = v; }
#else
#define SEEN            ((volatile u32 *)0x00300000u)
static u32 crc_more(u32 c, const u8 *p, u32 n);
#include "ps7_net_pl_model.h"
#endif
static void console_reset(int on)
{
    REG(0xF8000008) = 0xDF0D; pl_write(0xF8000240, on ? 1 : 0); REG(0xF8000004) = 0x767B;  /* FPGA_RST_CTRL: FCLK_RESET0_N */
    dsb(); wait_ms(1);                                  /* What it had asked of the DDR comes back meanwhile */
}
#else
static u8 *ddr, *pl_ddr;
static int held;
#define DDR(a)          ((a) < LOW ? pl_ddr + ((a) - PL_LOW) : ddr + ((a) - LOW))
#define MS              100u
static u32 now(void) { static u32 t; return t++; }
static void dsb(void) { }
static u32 slcr[2], SEEN[4];
#define REG(a)          slcr[(a) >> 3 & 1]
static u32 crc_more(u32 c, const u8 *p, u32 n);
#include "ps7_net_pl_model.h"
static void write_back(const u8 *p, u32 n) { (void)p; (void)n; }
static const u8 *forgot; static u32 forgot_bytes;
static void forget(const u8 *p, u32 n) { forgot = p; forgot_bytes = n; }
static void console_reset(int on) { held = on; pl_write(0xF8000240, on ? 1 : 0); }
#endif

static struct { u32 link, frames, bad_sum, refused, no_room, rx_lost, restarts, no_sum; } counts;

/* ---- Small things ---- */
static u32 crc_of[8][256];
static void crc_begin(void)
{
    u32 i, k, c;
    for (i = 0; i < 256; i++) { for (c = i, k = 0; k < 8; k++) c = c >> 1 ^ (c & 1 ? 0xEDB88320u : 0); crc_of[0][i] = c; }
    for (i = 0; i < 256; i++) for (k = 1; k < 8; k++) crc_of[k][i] = crc_of[k - 1][i] >> 8 ^ crc_of[0][crc_of[k - 1][i] & 255];
}
/* p is at a multiple of 4; c is the one's complement of the CRC-32 so far */
static u32 crc_more(u32 c, const u8 *p, u32 n)
{
    for (; n >= 8; n -= 8, p += 8) {
        u32 a = *(const u32 *)(const void *)p ^ c, b = *(const u32 *)(const void *)(p + 4);
        c = crc_of[7][a & 255] ^ crc_of[6][a >> 8 & 255] ^ crc_of[5][a >> 16 & 255] ^ crc_of[4][a >> 24] ^ crc_of[3][b & 255] ^ crc_of[2][b >> 8 & 255] ^ crc_of[1][b >> 16 & 255] ^ crc_of[0][b >> 24];
    }
    while (n--) c = c >> 8 ^ crc_of[0][(c ^ *p++) & 255];
    return c;
}
static void copy(u8 *to, const u8 *from, u32 n)         /* Both at a multiple of 4 */
{
#ifndef HOST
    for (; n >= 32; n -= 32) __asm__ volatile("pld [%1, #64]\n ldmia %1!, {r3-r10}\n stmia %0!, {r3-r10}" : "+r"(to), "+r"(from) :: "r3", "r4", "r5", "r6", "r7", "r8", "r9", "r10", "memory");
#endif
    for (; n >= 4; n -= 4, to += 4, from += 4) *(u32 *)(void *)to = *(const u32 *)(const void *)from;
    while (n--) *to++ = *from++;
}
static u32 get16(const u8 *p) { return (u32)p[0] << 8 | p[1]; }
static u32 get32(const u8 *p) { return get16(p) << 16 | get16(p + 2); }
static void put16(u8 *p, u32 v) { p[0] = (u8)(v >> 8); p[1] = (u8)v; }
static void put32(u8 *p, u32 v) { put16(p, v >> 16); put16(p + 2, v); }
/* The Internet's sum, of 16-bit words as the memory has them: a multiple of 2, n bytes, onto s */
static u32 sum(u32 s, const u8 *p, u32 n)
{
    u64 t = s;
    if (((u64)(unsigned long)p & 2) && n >= 2) { t += *(const u16 *)(const void *)p; p += 2; n -= 2; }
    for (; n >= 4; n -= 4, p += 4) t += *(const u32 *)(const void *)p;
    if (n >= 2) { t += *(const u16 *)(const void *)p; p += 2; n -= 2; }
    if (n) t += *p;
    while (t >> 16) t = (t & 0xFFFF) + (t >> 16);
    return (u32)t;
}

/* ---- Sending ---- */
static u32 out_words[384];                              /* The frame from its third byte on, so that the IP header is at a multiple of 4 */
#define OUT             ((u8 *)out_words + 2)
static void frame_out(u32 n);
/* n bytes behind the Ethernet header are ready but for the IP header, back to where in came from */
static void ip_out(const u8 *in, u32 protocol, u32 n)
{
    u8 *ip = OUT + 14; u32 i;
    for (i = 0; i < 6; i++) { OUT[i] = in[6 + i]; OUT[6 + i] = board_mac[i]; }
    put16(OUT + 12, 0x0800);
    put32(ip, 0x45000000 | n); put32(ip + 4, 0x00004000); put32(ip + 8, 0x40000000 | protocol << 16); put32(ip + 12, BOARD_IP);
    for (i = 0; i < 4; i++) ip[16 + i] = in[26 + i];
    *(u16 *)(void *)(ip + 10) = (u16)~sum(0, ip, 20);
    frame_out(14 + n);
}
static u32 *answer_words(void) { return (u32 *)(void *)(OUT + 14 + 28); }
static void answer(const u8 *in, u32 kind, u32 session, u32 word, u32 words)     /* words: how many there are behind the head */
{
    u8 *udp = OUT + 34; u32 n = 8 + 16 + 4 * words, s; u32 *h = answer_words();
    h[0] = MAGIC; h[1] = kind | ANSWER; h[2] = session; h[3] = word;
    put16(udp, PORT); udp[2] = in[34]; udp[3] = in[35]; put16(udp + 4, n); put16(udp + 6, 0);
    put32(OUT + 26, BOARD_IP); for (s = 0; s < 4; s++) OUT[30 + s] = in[26 + s];
    s = sum(0, OUT + 26, 8 + n);
    { u8 pseudo[4] __attribute__((aligned(4))) = { 0, 17, (u8)(n >> 8), (u8)n }; s = sum(s, pseudo, 4); }
    s = ~s & 0xFFFF; *(u16 *)(void *)(udp + 6) = (u16)(s ? s : 0xFFFF);
    ip_out(in, 17, 20 + n);
}

/* ---- A file on its way ---- */
enum { NONE, FILLS, CHECKS, CHECKED, FAILED, IN_PL, NOT_IN_PL };
static struct { u32 state, session, at, size, crc, chunks, base, done, sum; } job;
static u32 have[(SIZE / CHUNK + 32) / 32];
static u32 card;                                        /* Started over JTAG: 0, from an SD card: 1, from one without a game: 2 */
static u32 last_run, ran, unsafe;                       /* unsafe: what is in the DDR is only a part, or damaged */
static struct { u32 state, stage, ints, status, time; } last_pl;      /* state: 0 as it was at the start, 1 from here, 2 empty */

static u32 begin(u32 session, const u32 *w)
{
    u32 i;
    if (job.state != NONE && job.session == session && job.at == w[0] && job.size == w[1] && job.crc == w[2]) return GOOD;     /* Asked again */
    if (w[0] == PL_LOW) { if (!w[1] || w[1] > PL_ROOM || (w[1] & 3)) return BAD_RANGE; }       /* The console goes on meanwhile */
    else if (w[0] < LOW || w[0] - LOW >= SIZE || (w[0] & 31) || !w[1] || w[1] > SIZE - (w[0] - LOW)) return BAD_RANGE;
    else { unsafe = 1; console_reset(1); }
    job.session = session; job.at = w[0]; job.size = w[1]; job.crc = w[2]; job.chunks = (w[1] + CHUNK - 1) / CHUNK; job.base = job.done = 0;
    for (i = 0; i < sizeof have / 4; i++) have[i] = 0;
    job.state = FILLS; return GOOD;
}
static u32 data(u32 session, u32 chunk, const u8 *from, u32 n)
{
    u32 at, size;
    if (job.state == NONE || job.session != session) return NO_SESSION;
    if (chunk >= job.chunks) return BAD_RANGE;
    at = chunk * CHUNK; size = job.size - at < CHUNK ? job.size - at : CHUNK;
    if (n != size) return BAD_RANGE;
    if (job.state != FILLS || (have[chunk >> 5] >> (chunk & 31) & 1)) return GOOD;      /* Here already */
    copy(DDR(job.at + at), from, n); write_back(DDR(job.at + at), n);
    have[chunk >> 5] |= 1u << (chunk & 31);
    while (job.base < job.chunks && (have[job.base >> 5] >> (job.base & 31) & 1)) job.base++;
    return GOOD;
}
static u32 check(u32 session)
{
    if (job.state == NONE || job.session != session) return NO_SESSION;
    if (job.state == FILLS) { if (job.base < job.chunks) return NOT_ALL; job.sum = ~0u; job.state = CHECKS; }
    return job.state == CHECKS ? WORKS : job.state == FAILED ? DAMAGED : GOOD;
}
/* A piece of the check, as the DDR has it: the cache has forgotten what was written */
static void check_more(void)
{
    u32 n = job.size - job.done;
    if (job.state != CHECKS) return;
    if (n > 65536) n = 65536;
    job.sum = crc_more(job.sum, DDR(job.at + job.done), n); job.done += n;
    if (job.done < job.size) return;
    job.state = ~job.sum == job.crc ? CHECKED : FAILED; if (job.state == CHECKED && job.at != PL_LOW) unsafe = 0;
}
/* The bitstream into the PL through the PCAP, in the order of AMD's first-stage boot loader. 0, or the step at which it stopped */
enum { DEVCFG = 0xF8007000u, CTRL = DEVCFG, INT_STS = DEVCFG + 0xC, STATUS = DEVCFG + 0x14, PROG_B = 1u << 30, INIT = 1u << 4, DONE = 1u << 2, DMA_DONE = 1u << 13 | 1u << 12, ERRORS = 0x00F4C840 };
static int pl_wait(u32 a, u32 mask, u32 want, u32 ms) { u32 t = now(); while ((pl_read(a) & mask) != want) if (now() - t > ms * MS || (a == INT_STS && (pl_read(a) & ERRORS))) return 0; return 1; }
static u32 pl_load(void)
{
    u32 ctrl;
    pl_write(DEVCFG + 0x34, 0x757BDF0D);                /* Unlocked, if it wasn't */
    if (!(pl_read(DEVCFG + 0x80) & 1u << 8)) return 1;  /* The PL has no power */
    REG(0xF8000008) = 0xDF0D; pl_write(0xF8000240, 15); pl_write(0xF8000900, 10); REG(0xF8000004) = 0x767B; dsb();     /* All of its resets; nothing comes from the PL */
    ctrl = (pl_read(CTRL) | 3u << 26 | PROG_B) & ~(1u << 25 | 7u << 9);                  /* The PCAP, a word each clock, no decryption */
    pl_write(CTRL, ctrl); pl_write(CTRL, ctrl & ~PROG_B); if (!pl_wait(STATUS, INIT, 0, 100)) return 2;       /* Empty it */
    pl_write(CTRL, ctrl); if (!pl_wait(STATUS, INIT, INIT, 100)) return 3;
    pl_write(INT_STS, ~0u); pl_write(DEVCFG + 0x80, pl_read(DEVCFG + 0x80) & ~(1u << 4));       /* No loop back */
    pl_write(DEVCFG + 0x18, PL_LOW | 1); pl_write(DEVCFG + 0x1C, ~0u); pl_write(DEVCFG + 0x20, job.size / 4); pl_write(DEVCFG + 0x24, 0);
    if (!pl_wait(INT_STS, DMA_DONE, DMA_DONE, 500)) return 4;
    if (!pl_wait(INT_STS, DONE, DONE, 100)) return 5;
    if (pl_read(INT_STS) & ERRORS) return 6;
    REG(0xF8000008) = 0xDF0D; pl_write(0xF8000900, 15); REG(0xF8000004) = 0x767B; dsb();        /* The console stays in reset until RUN */
    return 0;
}
static u32 pl_in(u32 session)
{
    const u32 *w = (const u32 *)(const void *)DDR(PL_LOW); u32 i, t;
    if (job.state == NONE || job.session != session) return NO_SESSION;
    if (job.at != PL_LOW) return BAD_RANGE;
    if (job.state == IN_PL) return GOOD;                /* Asked again */
    if (job.state == NOT_IN_PL) return PL_FAILED;
    if (job.state != CHECKED) return NOT_CHECKED;
    for (i = 0; i < 256 && i + 1 < job.size / 4 && w[i] != 0x30018001; i++) { }          /* It writes the part's number, which must be this one's */
    if (i == 256 || i + 1 >= job.size / 4 || ((w[i + 1] ^ pl_read(0xF8000530)) & 0x0FFFFFFF)) return WRONG_PART;
    console_reset(1); t = now(); last_pl.stage = pl_load(); last_pl.time = (now() - t) / (MS / 100);
    last_pl.ints = pl_read(INT_STS); last_pl.status = pl_read(STATUS);
    if (last_pl.stage != 1) last_pl.state = last_pl.stage ? 2 : 1;
    job.state = last_pl.stage ? NOT_IN_PL : IN_PL; return last_pl.stage ? PL_FAILED : GOOD;
}
static u32 run(u32 number)
{
    if (ran && number == last_run) return GOOD;         /* Asked again */
    if (unsafe) return NOT_CHECKED;
    if (last_pl.state == 2) return PL_EMPTY;
    console_reset(1); console_reset(0); ran = 1; last_run = number; return GOOD;
}

/* ---- Frames from the PC. in is at 2 after a multiple of 32, so the IP header is at a multiple of 4 and DATA's data at one of 32 ---- */
static void arp_in(const u8 *in, u32 n)
{
    u32 i;
    if (n < 42 || get32(in + 14) != 0x00010800 || get32(in + 18) != 0x06040001 || get32(in + 38) != BOARD_IP) return;
    for (i = 0; i < 6; i++) { OUT[i] = OUT[32 + i] = in[22 + i]; OUT[6 + i] = OUT[22 + i] = board_mac[i]; }
    put16(OUT + 12, 0x0806); put32(OUT + 14, 0x00010800); put32(OUT + 18, 0x06040002); put32(OUT + 28, BOARD_IP);
    for (i = 0; i < 4; i++) OUT[38 + i] = in[28 + i];
    frame_out(42);
}
static void udp_in(const u8 *in, u32 n)                 /* n: of the UDP part, 8 or more */
{
    const u8 *udp = in + 34; const head_t *h = (const head_t *)(const void *)(udp + 8); const u32 *w = (const u32 *)(const void *)(h + 1); u32 *a = answer_words() + 4, r, i;
    u8 pseudo[4] __attribute__((aligned(4))) = { 0, 17, udp[4], udp[5] };
    if (get16(udp + 2) != PORT || get16(udp + 4) < 24 || get16(udp + 4) > n) return;
    n = get16(udp + 4);
    if (!(udp[6] | udp[7])) { counts.no_sum++; return; }        /* One in 65,536 comes so from WSL through Windows; the PC's next try has another sum */
    if (sum(sum(0, pseudo, 4), in + 26, 8 + n) != 0xFFFF) { counts.bad_sum++; return; }
    n -= 24;
    if (h->magic != MAGIC) return;
    switch (h->kind) {
    case HELLO:
        a[0] = VERSION; a[1] = WINDOW; a[2] = CHUNK; a[3] = LOW; a[4] = SIZE; a[5] = job.state; a[6] = unsafe;
        a[7] = counts.link; a[8] = counts.frames; a[9] = counts.bad_sum; a[10] = counts.refused; a[11] = counts.no_room; a[12] = counts.rx_lost; a[13] = counts.restarts; a[14] = counts.no_sum;
        a[15] = PL_LOW; a[16] = PL_ROOM; a[17] = last_pl.state; a[18] = READ;       /* The last kind that it knows */
        a[19] = card;
        answer(in, HELLO, h->session, GOOD, 20); break;
    case BEGIN:
        if (n != 12) return;
        r = begin(h->session, w); counts.refused += r != GOOD; answer(in, BEGIN, h->session, r, 0); break;
    case DATA:                                          /* The chunk's number, with bit 31 for an answer; the word comes back in it */
        if (n < 4) return;
        r = data(h->session, w[0] & 0x7FFFFFFF, (const u8 *)(w + 1), n - 4); counts.refused += r != GOOD;
        if (r == GOOD && !(w[0] >> 31)) return;
        a[0] = r; a[1] = job.base;
        for (i = 0; i < WINDOW / 32; i++) {             /* Which of those from base on are here */
            u32 k = (job.base >> 5) + i, s = job.base & 31, all = sizeof have / 4;
            a[2 + i] = (k < all ? have[k] >> s : 0) | (s && k + 1 < all ? have[k + 1] << (32 - s) : 0);
        }
        answer(in, DATA, h->session, h->word, 2 + WINDOW / 32); break;
    case CHECK:
        if (n) return;
        r = check(h->session); counts.refused += r > WORKS; a[0] = job.done; a[1] = ~job.sum; answer(in, CHECK, h->session, r, 2); break;
    case RUN:
        if (n) return;
        r = run(h->session); counts.refused += r != GOOD; answer(in, RUN, h->session, r, 0); break;
    case PL:                                            /* Up to 0.8 s without another answer */
        if (n) return;
        r = pl_in(h->session); counts.refused += r != GOOD; a[0] = last_pl.stage; a[1] = last_pl.ints; a[2] = last_pl.status; a[3] = last_pl.time; answer(in, PL, h->session, r, 4); break;
    case READ:                                          /* What the DDR has now, not the cache; the console goes on. The word comes back in the answer */
        if (n != 8) return;
        r = w[0] < LOW || w[0] - LOW >= SIZE || (w[0] & 3) || !w[1] || (w[1] & 3) || w[1] > CHUNK || w[1] > SIZE - (w[0] - LOW) ? BAD_RANGE : GOOD; counts.refused += r != GOOD;
        a[0] = r; a[1] = w[0]; i = r == GOOD ? w[1] : 0;
        if (i) { forget(DDR(w[0]), i); copy((u8 *)(a + 2), DDR(w[0]), i); }
        answer(in, READ, h->session, h->word, 2 + i / 4); break;
    }
}
static void frame_in(const u8 *in, u32 n)
{
    u32 size, i;
    counts.frames++;
    if (n < 14) return;
    if (get16(in + 12) == 0x0806) { arp_in(in, n); return; }
    if (get16(in + 12) != 0x0800 || n < 42) return;
    size = get16(in + 16);                              /* No options, no fragments, for this board alone */
    if (in[14] != 0x45 || size < 28 || size > n - 14 || (get16(in + 20) & 0x3FFF) || get32(in + 30) != BOARD_IP || (in[6] & 1)) return;
    if (sum(0, in + 14, 20) != 0xFFFF) { counts.bad_sum++; return; }
    if (in[23] == 17) { udp_in(in, size - 20); return; }
    if (in[23] == 1 && in[34] == 8 && !in[35] && 14 + size <= sizeof out_words - 4) {      /* A ping */
        if (sum(0, in + 34, size - 20) != 0xFFFF) { counts.bad_sum++; return; }
        for (i = 34; i < 14 + size; i++) OUT[i] = in[i];
        put32(OUT + 34, 0); *(u16 *)(void *)(OUT + 36) = (u16)~sum(0, OUT + 34, size - 20);
        ip_out(in, 1, size);
    }
}

#ifndef HOST
/* ---- The port: GEM0, and the ZedBoard's Marvell 88E1518 behind it ---- */
extern volatile struct { u32 state, link, frames; } status;     /* At 32, for xsdb */
static u32 rx_at, tx_at, phy = 32;

static void frame_out(u32 n)
{
    u32 t = now();
    while (!(tx_ring[tx_at][1] >> 31)) if (now() - t > MS) { counts.no_room++; return; }     /* The PC asks again */
    if (n < 60) { for (; n < 60; n++) OUT[n] = 0; }
    { u32 i; for (i = 0; i < (n + 5) / 4; i++) tx_room[tx_at][i] = i + 1 < 384 ? (out_words[i] >> 16 | out_words[i + 1] << 16) : out_words[i] >> 16; }
    dsb();
    tx_ring[tx_at][1] = (tx_at == SENDS - 1 ? 1u << 30 : 0) | 1u << 15 | n;
    dsb(); GEM(0) |= 1u << 9;
    tx_at = (tx_at + 1) % SENDS;
}
static void mdio_wait(void) { u32 t = now(); while (!(GEM(8) & 4) && now() - t < MS) { } }
static u32 phy_read(u32 p, u32 r) { mdio_wait(); GEM(0x34) = 0x60020000 | p << 23 | r << 18; mdio_wait(); return GEM(0x34) & 0xFFFF; }
static void phy_write(u32 p, u32 r, u32 v) { mdio_wait(); GEM(0x34) = 0x50020000 | p << 23 | r << 18 | v; mdio_wait(); }
static void rx_begin(void)                              /* With the receiver off */
{
    u32 i;
    for (i = 0; i < RINGS; i++) { forget(RX_BUFFER(i), ROOM); rx_ring[i][1] = 0; rx_ring[i][0] = (u32)RX_BUFFER(i) | (i == RINGS - 1 ? 2 : 0); }
    dsb(); GEM(0x18) = (u32)rx_ring; rx_at = 0;
}
static void tx_begin(void)                              /* With the sender off */
{
    u32 i;
    for (i = 0; i < SENDS; i++) { tx_ring[i][0] = (u32)tx_room[i]; tx_ring[i][1] = 1u << 31 | (i == SENDS - 1 ? 1u << 30 : 0); }
    dsb(); GEM(0x1C) = (u32)tx_ring; tx_at = 0;
}
static void port_begin(void)
{
    GEM(0) = 0; GEM(0) = 1u << 5; GEM(0x2C) = ~0u; GEM(0x14) = ~0u; GEM(0x20) = ~0u;       /* Off, the counts at 0, no interrupts */
    tx_begin(); rx_begin();
    GEM(4) = 4u << 18 | 1u << 17 | 2u << 14 | 1u << 8 | 2;             /* MDC at 1/64, no FCS, 2 bytes before a frame, 1,536 bytes, full duplex */
    GEM(0x10) = (ROOM / 64) << 16 | 7u << 8 | 16;                      /* The port's own memory in full, bursts of 16 */
    GEM(0x88) = board_mac[0] | (u32)board_mac[1] << 8 | (u32)board_mac[2] << 16 | (u32)board_mac[3] << 24; GEM(0x8C) = board_mac[4] | (u32)board_mac[5] << 8;
    GEM(0) = 1u << 4;
}
static void phy_begin(void)
{
    u32 t;
    for (phy = 0; phy < 32; phy++) if (phy_read(phy, 2) == 0x0141) break;
    if (phy == 32) return;
    phy_write(phy, 22, 2); phy_write(phy, 21, phy_read(phy, 21) | 3u << 4);     /* RGMII: both clocks late by the PHY */
    phy_write(phy, 22, 0);
    phy_write(phy, 4, phy_read(phy, 4) | 0x01E1); phy_write(phy, 9, phy_read(phy, 9) | 1u << 9);
    phy_write(phy, 0, 0x9140);                          /* A reset, and the two sides agree anew */
    for (t = 0; t < 500 && (phy_read(phy, 0) >> 15); t++) wait_ms(1);
}
/* The link's speed in Mbit/s, 0 without one; the port and its clock follow it */
static void link_look(void)
{
    static const u16 speeds[4] = { 10, 100, 1000, 0 }; u32 s, speed;
    if (phy == 32) { phy_begin(); return; }
    s = phy_read(phy, 17); speed = (s & 0xC00) == 0xC00 && s != 0xFFFF ? speeds[s >> 14] : 0;
    if (speed == counts.link) return;
    GEM(0) &= ~(3u << 2);
    if (speed) {
        GEM(4) = (GEM(4) & ~0x403u) | (speed == 1000 ? 0x400 : speed == 100 ? 1 : 0) | (s >> 12 & 2);
        REG(0xF8000008) = 0xDF0D; REG(0xF8000140) = (REG(0xF8000140) & ~0x03F03F00u) | (speed == 1000 ? 1u : speed == 100 ? 5u : 50u) << 20 | 8u << 8; REG(0xF8000004) = 0x767B;
        tx_begin(); rx_begin(); GEM(0) |= 3u << 2;
    }
    counts.link = status.link = speed;
}
void ps7_net(void)
{
    u32 looked, heard; volatile u32 *from = (volatile u32 *)0x2FFF0;       /* ps7_net_card.S */
    card = *from - 0x43415244u < 2 ? *from - 0x43415244u + 1 : 0; *from = 0; unsafe = card == 2;
    crc_begin(); REG(0xF8F00208) |= 1; port_begin(); phy_begin(); looked = heard = now();
    for (;;) {
        u32 s = rx_ring[rx_at][0], n;
        if (s & 1) {
            n = rx_ring[rx_at][1];
            if ((n & 0xC000) == 0xC000) { forget(RX_BUFFER(rx_at), (n & 0x1FFF) + 2); frame_in(RX_BUFFER(rx_at) + 2, n & 0x1FFF); }
            rx_ring[rx_at][0] = s & ~1u; rx_at = (rx_at + 1) % RINGS; heard = now(); status.frames = counts.frames;
            continue;
        }
        check_more();
        if (now() - looked > 100 * MS) { looked = now(); link_look(); }
        if (now() - heard > 1000 * MS && counts.link) {  /* Zynq's receiver can stand still after too much at once: once more from the start */
            GEM(0) &= ~(1u << 2); counts.rx_lost += GEM(0x1A0) + GEM(0x1A4); rx_begin(); GEM(0x20) = ~0u; GEM(0) |= 1u << 2; counts.restarts++; heard = now();
        }
    }
}
#else
/* ---- The PC's test: build/host <rounds> <first random number> ---- */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static u32 sent, sent_bytes, answered_word;
static void frame_out(u32 n)
{
    const u8 *o = OUT; u8 p[4] __attribute__((aligned(4))) = { 0, 17, o[38], o[39] };
    sent++; sent_bytes = n;
    if (n < 42 || n > 1514) { printf("FAIL: an answer of %u bytes\n", n); exit(1); }
    if (get16(o + 12) != 0x0800) return;
    if (get16(o + 16) != n - 14 || sum(0, o + 14, 20) != 0xFFFF || (o[23] == 17 && sum(sum(0, p, 4), o + 26, n - 26) != 0xFFFF) || (o[23] == 1 && sum(0, o + 34, n - 34) != 0xFFFF)) { puts("FAIL: an answer with a wrong sum or length"); exit(1); }
    if (o[23] == 17) answered_word = answer_words()[3];
    if (o[23] == 17 && answer_words()[1] == (DATA | ANSWER) && answer_words()[4] == GOOD) {
        const u32 *a = answer_words() + 5; u32 i, k;
        for (i = 0; i < WINDOW; i++) { k = a[0] + i; if ((a[1 + i / 32] >> (i & 31) & 1) != (k < job.chunks ? have[k >> 5] >> (k & 31) & 1 : 0)) { puts("FAIL: the answer says wrongly what is here"); exit(1); } }
    }
}
static u32 seed;
static u32 any(u32 n);
static u32 frame_make(u8 *f, u32 kind, u32 session, u32 word, const u8 *more, u32 n);
static void must(int yes, const char *what) { if (!yes) { printf("FAIL: %s\n", what); exit(1); } }
/* A bitstream: made up, whole or hurt, for this part or another, with the port's faults. The console must not notice before it is known to be good */
static u32 bitstreams[2];
static void reads(u8 *f)
{
    u32 k, n, w[2], good, bytes, was = (u32)held;
    for (k = 0; k < 20; k++) {
        w[1] = any(8) ? 4 * (1 + any(CHUNK / 4)) : any(2 * CHUNK); w[0] = LOW + (any(4) ? any(60000) & ~3u : SIZE - w[1]) + (any(8) ? 0 : any(4));
        if (!any(8)) w[0] = any(2) ? LOW - 4 * (1 + any(400)) : LOW + SIZE - 4 * any(400);
        good = w[0] >= LOW && (u64)w[0] + w[1] <= (u64)LOW + SIZE && !(w[0] & 3) && !(w[1] & 3) && w[1] && w[1] <= CHUNK; forgot = 0; sent_bytes = 0; bytes = 14 + 20 + 8 + 16 + 8 + (good ? w[1] : 0);
        n = frame_make(f, READ, 5, 77 + k, (u8 *)w, 8); frame_in(f, n);
        must(sent_bytes == bytes && answered_word == 77 + k && answer_words()[4] == (good ? GOOD : BAD_RANGE) && answer_words()[5] == w[0], "the answer to a read");
        must(!good || (!memcmp(answer_words() + 6, DDR(w[0]), w[1]) && forgot == DDR(w[0]) && forgot_bytes == w[1]), "what was read"); must(good || !forgot, "a wrong read touched the DDR");
    }
    must((u32)held == was, "a read and the reset");
}
static void bitstream(u8 *f, u32 session, u32 was)
{
    static u32 b[20000], frame[CHUNK / 4 + 1]; u32 words = 12 + any(19000), i, w[3], k, n, fault = any(2) ? NO_FAULT : any(FAULTS), other = !any(5), cut = !any(5), hurt = !any(5), good, before[3] = { SEEN[0], last_pl.state, (u32)held };
    for (i = 0; i < words; i++) b[i] = any(0x7FFFFFFF);
    b[2] = 0xAA995566; b[5] = 0x30018001; b[6] = other ? 0x0372C093 : 0x03727093; b[words - 2] = 0x30008001; b[words - 1] = cut ? 7 : 13;
    w[0] = PL_LOW; w[1] = words * 4; w[2] = ~crc_more(~0u, (u8 *)b, w[1]) ^ hurt; pl.fault = fault;
    n = frame_make(f, BEGIN, session, 0, (u8 *)w, 12); frame_in(f, n); must(answered_word == GOOD, "begin of a bitstream");
    n = frame_make(f, PL, session, 0, f, 0); frame_in(f, n); must(answered_word == NOT_CHECKED, "a bitstream that isn't here yet");
    for (k = job.chunks; k--; ) { u32 m = w[1] - k * CHUNK < CHUNK ? w[1] - k * CHUNK : CHUNK; frame[0] = k; memcpy(frame + 1, (u8 *)b + k * CHUNK, m); n = frame_make(f, DATA, session, 0, (u8 *)frame, 4 + m); frame_in(f, n); }
    n = frame_make(f, CHECK, session, 0, f, 0); frame_in(f, n); while (job.state == CHECKS) check_more(); frame_in(f, n); must(answered_word == (hurt ? DAMAGED : GOOD), "the check of a bitstream");
    must(held == (int)before[2] && unsafe == was, "the console has noticed");
    good = !hurt && !other && !cut && !fault; n = frame_make(f, PL, session, 0, f, 0); frame_in(f, n);
    must(answered_word == (hurt ? NOT_CHECKED : other ? WRONG_PART : good ? GOOD : PL_FAILED), "the answer to a bitstream");
    { static const u8 steps[FAULTS] = { 0, 2, 3, 4, 4, 5, 1 }; must(hurt || other || last_pl.stage == (fault ? steps[fault] : cut ? 5u : 0u), "the step at which it stopped"); }
    must(SEEN[0] == before[0] + good && (!good || (SEEN[2] == words && SEEN[3] == w[2])), "what came to the PL");
    must(last_pl.state == (hurt || other || fault == NO_POWER ? before[1] : good ? 1 : 2), "the PL's state");
    must(hurt || other ? held == (int)before[2] : held, "the reset"); must(hurt || other || fault == NO_POWER || pl.shifters == (good ? 15 : 10), "the level shifters");
    k = answered_word; frame_in(f, n); must(answered_word == k && SEEN[0] == before[0] + good, "asked twice");
    n = frame_make(f, RUN, ~session, 0, f, 0); frame_in(f, n); k = was ? NOT_CHECKED : last_pl.state == 2 ? PL_EMPTY : GOOD; must(answered_word == k && held == (k != GOOD), "run after a bitstream");
    bitstreams[!good]++;
}
static u32 any(u32 n) { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed % n; }
static u32 frame_make(u8 *f, u32 kind, u32 session, u32 word, const u8 *more, u32 n)
{
    u8 *u = f + 34; head_t h = { MAGIC, kind, session, word }; u32 s, size = 24 + n; u8 p[4] __attribute__((aligned(4))) = { 0, 17, (u8)(size >> 8), (u8)size };
    memset(f, 0, 42); memcpy(f, board_mac, 6); f[6] = 2; put16(f + 12, 0x0800); put32(f + 14, 0x45000000 | (20 + size)); put32(f + 22, 0x40110000); put32(f + 26, 0xC0A84D01); put32(f + 30, BOARD_IP);
    s = ~sum(0, f + 14, 20); memcpy(f + 24, &s, 2); put16(u, 4000); put16(u + 2, PORT); put16(u + 4, size);
    memcpy(u + 8, &h, 16); memcpy(u + 24, more, n); s = ~sum(sum(0, p, 4), f + 26, 8 + size) & 0xFFFF; if (!s) s = 0xFFFF; memcpy(u + 6, &s, 2);
    return 34 + size;
}
int main(int c, char **v)
{
    u32 rounds = c > 1 ? (u32)atoi(v[1]) : 1000, r, files = 0, damaged = 0; u8 *buffer = aligned_alloc(32, 2048), *f = buffer + 2, *want = calloc(SIZE, 1), more[1500];
    seed = c > 2 ? (u32)atoi(v[2]) : 1; crc_begin();
    ddr = calloc(SIZE, 1); pl_ddr = calloc(PL_ROOM, 1);
    if (crc_more(~0u, (const u8 *)"123456789\0\0", 9) != ~0xCBF43926u) { puts("FAIL: the CRC"); return 1; }
    for (r = 0; r < rounds; r++) {
        /* A file in any order, with chunks lost, twice, and damaged frames in between, at either end or anywhere */
        u32 size = any(4) ? 1 + any(60000) : 1 + any(CHUNK * 3), place = any(3), at = place == 0 ? 0 : place == 1 ? (SIZE - size) & ~31u : any(SIZE - size) & ~31u, w[3], i, chunks = (size + CHUNK - 1) / CHUNK, hurt = !any(4), n;
        u8 *file = want + at; for (i = 0; i < size; i++) file[i] = (u8)any(256);
        w[0] = LOW + at; w[1] = size; w[2] = ~crc_more(~0u, file, size) ^ (hurt ? 1u << any(32) : 0);
        n = frame_make(f, BEGIN, r + 1, 0, (u8 *)w, 12); frame_in(f, n); if (answered_word != GOOD || !held) { puts("FAIL: begin"); return 1; }
        while (job.base < chunks) {
            u32 k = any(chunks), m = size - k * CHUNK < CHUNK ? size - k * CHUNK : CHUNK, word = k | (any(3) ? 0 : 1u << 31), bit;
            memcpy(more, &word, 4); memcpy(more + 4, file + k * CHUNK, m); n = frame_make(f, DATA, r + 1, 0, more, 4 + m);
            bit = any(n * 8);
            switch (any(8)) {
            case 0: f[bit / 8] ^= (u8)(1 << bit % 8); break;                                    /* One bit: never taken as data, or as right */
            case 1: n = any(n); break;                                                          /* Cut off */
            case 2: put16(f + (any(2) ? 16 : 38), any(65536)); break;                           /* Another length */
            case 3: n = frame_make(f, any(8), any(2) ? r + 1 : any(99), any(99), more, any(1400)); break;     /* Right sums, but anything in it */
            case 4: for (i = 0; i < 40; i++) f[any(n)] = (u8)any(256); break;
            }
            { u8 *tight = aligned_alloc(32, (n + 2 + 31) & ~31u); memcpy(tight + 2, f, n);      /* So that reading past its end is found */
#ifdef __SANITIZE_ADDRESS__
              extern void __asan_poison_memory_region(void const volatile *, unsigned long); extern void __asan_unpoison_memory_region(void const volatile *, unsigned long);
              __asan_poison_memory_region(tight + 2 + n, ((n + 2 + 31) & ~31u) - n - 2); frame_in(tight + 2, n); __asan_unpoison_memory_region(tight, (n + 2 + 31) & ~31u);
#else
              frame_in(tight + 2, n);
#endif
              free(tight); }
            if (job.session != r + 1) { puts("FAIL: a stray frame began another file"); return 1; }
        }
        n = frame_make(f, CHECK, r + 1, 0, more, 0); frame_in(f, n); while (job.state == CHECKS) check_more(); frame_in(f, n);
        if (answered_word != (hurt ? DAMAGED : GOOD)) { printf("FAIL: round %u, the check says %u\n", r, answered_word); return 1; }
        n = frame_make(f, RUN, r + 1, 0, more, 0); frame_in(f, n);
        if (answered_word != (hurt ? NOT_CHECKED : last_pl.state == 2 ? PL_EMPTY : GOOD) || held != (answered_word != GOOD)) { puts("FAIL: run"); return 1; }
        if (r % 256 == 255 && memcmp(ddr, want, SIZE)) { puts("FAIL: the DDR differs"); return 1; }
        files++; damaged += hurt;
        reads(f); if (!any(4)) bitstream(f, 0x40000000 + r, hurt);
    }
    if (memcmp(ddr, want, SIZE)) { puts("FAIL: the DDR differs"); return 1; }
    printf("PASS: %u files, %u of them with a wrong CRC, which were refused; %u bitstreams taken, %u not; %u answers\n", files, damaged, bitstreams[0], bitstreams[1], sent); return 0;
}
#endif
