/* Author: Kyle D. Gilsdorf
   For the tests only: the Zynq's device configuration port and the PL behind it, as far as ps7_net.c uses them. Written from AMD's
   devcfg driver and first-stage boot loader; QEMU's Zynq doesn't have this port. It takes a bitstream only if everything around it is
   as it must be: the level shifters, the resets, PROG_B and INIT, the modes, and the stream itself up to its end.
   What it has seen is at SEEN: how many bitstreams were taken, how many were not, the last one's words and CRC-32. */
enum { NO_FAULT, INIT_STAYS, INIT_NEVER, DMA_ERROR, DMA_NEVER, DONE_NEVER, NO_POWER, FAULTS };
static struct { u32 ctrl, ints, status, source, words, polls, goal, shifters, resets, fault; } pl = { .ctrl = 0x42000E00, .status = 0x10, .shifters = 15 };
static void pl_take(void)
{
    const u32 *w = (const u32 *)(const void *)DDR(pl.source & ~3u); u32 i, synced = 0, id = 0, ended = 0, good;
    good = pl.shifters == 10 && pl.resets == 15 && (pl.status & 0x10) && (pl.ctrl & 0x4E000E00) == 0x4C000000 && (pl.source & 3) == 1 && !(pl.ints & 0x3004);
    for (i = 0; i < pl.words; i++) {
        if (w[i] == 0xAA995566) synced = 1;
        if (synced && i && w[i - 1] == 0x30018001) id = w[i] == 0x03727093;
        if (id && i && w[i - 1] == 0x30008001 && w[i] == 13) ended = 1;
    }
    if (pl.fault == DMA_ERROR) { pl.ints |= 1u << 20; return; }
    if (pl.fault == DMA_NEVER) return;
    pl.ints |= 0x3000; SEEN[2] = pl.words; SEEN[3] = ~crc_more(~0u, (const u8 *)w, pl.words * 4);
    if (good && ended && pl.fault != DONE_NEVER) { pl.ints |= 4; SEEN[0]++; } else { pl.status &= ~0x10u; SEEN[1]++; }
}
static u32 pl_read(u32 a)
{
    if (pl.goal != (pl.status >> 4 & 1) && ++pl.polls > 5 && !(pl.goal ? pl.fault == INIT_NEVER : pl.fault == INIT_STAYS)) pl.status ^= 0x10;
    switch (a) {
    case 0xF8000530: return 0x23727093;
    case 0xF8007000: return pl.ctrl;
    case 0xF800700C: return pl.ints;
    case 0xF8007014: return pl.status;
    case 0xF8007080: return pl.fault == NO_POWER ? 0x30000010 : 0x30000110;
    }
    return 0;
}
static void pl_write(u32 a, u32 v)
{
    static u32 loop = 1;
    switch (a) {
    case 0xF8000240: pl.resets = v; break;
    case 0xF8000900: pl.shifters = v; break;
    case 0xF8007000: if ((pl.ctrl ^ v) >> 30 & 1) { pl.goal = v >> 30 & 1; pl.polls = 0; if (pl.fault == INIT_STAYS) pl.status |= 0x10; } pl.ctrl = v; break;
    case 0xF800700C: pl.ints &= ~v; break;
    case 0xF8007018: pl.source = v; break;
    case 0xF8007020: pl.words = v; break;
    case 0xF8007024: if (!v && !loop) pl_take(); break;
    case 0xF8007080: loop = v >> 4 & 1; break;
    }
#ifndef HOST
    if (a < 0xF8007000) REG(a) = v;
#endif
}
