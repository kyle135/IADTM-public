# Saturn Gate 13: timing accuracy

The gate is described in [SS_GATES.md](SS_GATES.md#gate-13). It closes only after measurements on a real Saturn, and the user's
doesn't power on (2026-12-19). What the manuals give a figure for is done first, in simulation.

Sources: Hitachi's SH7604 Hardware Manual, ADE-602-085C (HM); Sega's SCU manual (ST-97), Dual CPU guide (ST-202) and technical
bulletins.

| Part | Figure | State |
| --- | --- | --- |
| SH-2 instructions | The programming manual's pipeline | `make sh2_timing`, since Gate 1 |
| Division unit: a division, an overflow | 39 clocks, 6 (HM 10.3) | Done. An overflow took 39 before |
| Division unit: a read right after a write | 1 clock more (HM 10.4.1) | Done |
| Cache: a hit, an associative purge | 1 clock (HM 8.4.1), 2 (HM 8.4.7) | Done. A purge took 1 before |
| A read in the cache-through area or of an on-chip register | 1 clock more before it starts on the internal bus (HM 7.11.2) | Open: of use only once WRAM-H's own times are right |
| The write buffer: a write lets the CPU go on before it has ended | HM 7.11.2 | Done. Before, the SH-2 waited for each write |
| WRAM-H, a line fill and single cycles | The SDRAM cycles of HM 7.5 with the BIOS's settings | Open |
| WRAM-L, the BIOS, the A- and B-bus, the SCU's DMA | Neither ST-97 nor ST-202 gives one | Needs a real Saturn |
| VDP1's drawing, the SCSP and the 68000 | Not looked up yet | Open |

| Command | Result |
| --- | --- |
| `ss_divu_tb` (in `make verilator_all`) | 200,000 divisions against one in 128 bits, results and clocks, 90,000 of them overflows, many within 1 of the limits. All 10 planted faults are caught |
| `make sh2_trace_wbuf` | All 319 programs give the reference's traces with the write buffer, also with idle clocks. The bench checks that the writes reach memory in order, each once, and that no read overtakes one. All 5 planted faults are caught |
| `ss_sh2cache_tb` (likewise) | 200,000 accesses one right after another: the clocks and bus cycles of hits, misses, writes and purges. Four of 5 planted faults are caught; the fifth concerns the array areas, which only `cache.S` uses |

The write buffer holds one write, the CPU's or the DMAC's. The next external access waits until that write is done; an on-chip access or a
cache hit does not. With it the US BIOS is at frame 80 where it was at frame 130 without. Only the Saturn has it on (`hit_sh2`'s `WBUF`); the
32X's SH-2s have the same buffer in hardware, but it is not turned on there yet.

On an overflow the HM says that the registers hold "the result after 6 cycles of operation". It doesn't say what that is, so they
keep the dividend as before (VERIFY D in [HIT_SH2_GATE2.md](../../../cpu/hit_sh2/doc/HIT_SH2_GATE2.md)).
