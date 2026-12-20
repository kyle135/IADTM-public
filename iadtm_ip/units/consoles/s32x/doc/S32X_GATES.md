# Sega 32X: Gate Definitions

The 32X (`FEAT-095`) is built in Gates 0-8 for the ZedBoard. Each gate names its scope and
what must be true for it to close. What the machine contains, the decisions (D1-D7) and the
memory plan are in [S32X_SCOPE.md](S32X_SCOPE.md).

| Gate | Scope | Closes when | Status |
| --- | --- | --- | --- |
| [0](#gate-0-toolchain-manual-fit) | The SH-2 toolchain, Sega's manual, the fit trial | The SH-2 trace suite passes with the new toolchain, and the trial says go or no-go | Closed 2026-12-19: go |
| [1](#gate-1-the-mega-drives-side) | `md`'s expansion port: decode, the vector ROM, the cartridge windows, DMA and Z80 access, colour and transparency out | A bench covers every new region from all three masters; the 20 Mega Drive benches still pass | Closed 2026-12-19 |
| 2 | `s32x`: both SH-2s, the bus, SDRAM, system registers, communication, interrupts, our boot ROMs | A self-written cartridge starts both SH-2s through the documented handshake and takes every interrupt | Closed 2026-12-19 |
| [3](#gate-3-the-shared-cartridge-and-the-fifo) | The shared cartridge: SH-2 priority, banks, RV; the FIFO and DMA channel 0 | Both CPUs read the ROM under contention without an error; a FIFO transfer of each length arrives whole | Closed 2026-12-19 |
| [4](#gate-4-the-vdp) | The VDP: three modes, line table, shift, palette, fill, swap | Test screens match a reference renderer pixel for pixel | Closed 2026-12-19 |
| 5 | Priority mixing; PWM | Every PRI and through-bit case matches; PWM samples match a model | Next |
| 6 | Whole console in simulation | Our demo, the 240p Test Suite's 32X port and homebrew run | |
| 7 | ZedBoard image | Timing met; the demo runs on the board | |
| 8 | Commercial games | Games from the SD card, each recorded in a compatibility table | |

"Closed" means that the gate passed its own
checks, not that the part is finished.

## Gate 0: Toolchain, Manual, Fit

The `sh-elf` toolchain was rebuilt (binutils 2.44, GCC 15.3.0, newlib 4.5.0). With it
`sh2_trace` and `sh2_trace_ce` pass 318 of 318 and `sh2_timing` 264 of 264. The trial says
go, with little room: [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

## Gate 1: The Mega Drive's Side

**Built.** `md` has an expansion port
([its ports](../../md/doc/MD_HARDWARE.md#the-expansion-port)) that takes `$800000-$9FFFFF`
and `$A15100-$A153FF` from all three masters, and `o_bd`, which marks the pixels where the
backdrop shows. `s32x_md_map` sits between `md` and the cartridge:

| 68000 address | ADEN = 0 | ADEN = 1 |
| --- | --- | --- |
| `$000000-$0000FF` | Cartridge | Vector ROM |
| `$000100-$3FFFFF` | Cartridge | RV = 1: cartridge; RV = 0: nothing |
| `$840000` / `$860000` | Nothing | Frame buffer / overwrite image |
| `$880000-$8FFFFF` | Nothing | RV = 0: the cartridge's first 512 KB; RV = 1: nothing |
| `$900000-$9FFFFF` | Nothing | RV = 0: one of four 1 MB banks; RV = 1: nothing |
| `$A130EC` | "MARS" | "MARS" |
| `$A15100-$A1517F` | System registers | System registers |
| `$A15180` / `$A15200` | Nothing | VDP registers / palette |

The registers, palette and frame buffer are only select, address and data lines here; Gates
2 and 4 put hardware on them. FM, which decides whose they are, comes with them.

**Where the facts come from.** The map, the jump table at `$880200` and RV's effect are in
Sega's manual (3.1 and 4.2), checked against the text of the Internet Archive's scan. These
are not in it:

| Choice | Reason |
| --- | --- |
| "Nothing" reads `$FFFF` | What `md` gives unmapped space. The manual does not say |
| The H-interrupt's vector (`$70-$73`) is also RAM | MAME and PicoDrive both have it. A program needs it while RV hides the jump table. Reset restores the ROM's value |
| Vector 0 reads 0 | A 68000 reset then starts its stack at the top of work RAM |
| The VDP registers and palette need ADEN | As in MAME |
| `$A130F1-$A130FF` reach the cartridge whatever RV is | The manual asks programs to set RV first; it does not say what happens otherwise |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_md_map_tb` | 7,268 accesses: every page and edge under all 16 settings of ADEN, RV and the bank, every vector, each ready input, against a reference map |
| `s32x_gate1_tb` | `md` with the adapter and `sw/s32x_gate1.s`, run twice: without waits, then with random ones. Every bus cycle and DMA word is compared with the reference map; each region is read by the 68000, the Z80 and the VDP's DMA, and written by both CPUs where it can be. Code runs from both windows, and the V- and H-interrupts arrive through the vector ROM |
| `md_cpu_map_tb` (in `md`) | The port's two ranges with each enable on and off, 0 to 9 states of wait for reads and writes |
| `md_gate5_tb` to `md_gate7_tb` (in `md`) | `o_bd` at every pixel of the reference screens |

The VDP's DMA does not read `$A130EC`: it reads work RAM from that range, as on `md`
without the adapter. Fourteen faults put into the RTL one at a time were each caught.

**Left for later gates**

- The manual's wait states (the cartridge 0-5, the frame buffer 2-4, the palette up to a
  line) come with the hardware behind the port. The port itself adds none.
- A cartridge write never waits; Gate 3's shared cartridge keeps it until it can be done.

## Gate 2: The SH-2s

**Built.** [`s32x`](../hdl/s32x.sv) is the console's top: `md`, the two SH-2s and what joins
them. A cartridge starts it as on the real machine, so its 68000 sets ADEN and RES, and our boot
ROMs copy the SH-2s' program to SDRAM and report "M_OK" and "S_OK".

| Module | What it is |
| --- | --- |
| `s32x_sh2` | Two `hit_sh2` on 3 of every 7 master clocks, the SH-2 address map, the boot ROMs |
| `s32x_bus` | Their common bus. It gives a line fill's four longwords on four SH-2 clocks in a row, which `ss_cbus` cannot: that costs about 3 clocks a longword, and the SDRAM has 12 for the line |
| `s32x_sdram` | The SDRAM in the DDR: an AXI master and a write buffer of 4 × 8 bytes that joins writes |
| `s32x_sys`, `s32x_pwm` | The registers of both sides and the interrupts; of the PWM, the registers and the timer |
| `s32x_raster` | H and V blank for the interrupts, locked to the Mega Drive's picture |
| `s32x_cart` | One cartridge for both sides, a word at a time |
| `sw/boot` | Our master and slave boot ROMs; `make boot_rom` builds them into `hdl/s32x_boot_rom.svh` |

`i_rom_wr` loads the user's dumps of the three boot ROMs over ours. The frame buffers, the
VDP registers and the palette read ones until Gate 4; the DREQ registers only keep their
values until Gate 3.

**Times.** No cycle is faster than the manual's, and each kind reaches it. In SH-2 clocks:

| Cycle | Manual | Measured, shortest |
| --- | --- | --- |
| Boot ROM, register: a word | 3 | 3 |
| Cartridge: a word | 8 to 17 | 8 |
| SDRAM: a line or a word, read | 12 | 12 |
| SDRAM: a word / a longword, written | 2 / 4 | 2 / 4 |

With the DDR model at the board's usual latency (the first beat after 14 master clocks, writes
answered after 8) a line still takes 12 clocks if no write to it is waiting. With the cycles
crowded into eight lines, so that reads often wait for a write just made, one SH-2 gets a
line in 13.8 clocks on average (31 at worst), a longword in 12.2, and writes at the manual's
speed. With latencies of 14 to 27 clocks, the board's worst, the gate's program averages 15
clocks a read.

**Where the facts come from.** Registers, interrupts, the boot flow and the times are from
Sega's manual (3.2, 3.3, 4 and 7). These are not in it, or it can be read in two ways:

| Choice | Reason |
| --- | --- |
| REN (`$A15100` bit 7) always reads 1 | MAME and PicoDrive |
| The SH-2s' FIFO flags read "empty", not full | Nothing fills it before Gates 3 and 4 |
| V, H, PWM and VRES are kept if their mask is 1 when they happen; masking later does not remove them | The manual's 3.2.2, note 1. CMD is the level of INTM or INTS behind its mask |
| RES = 0 also clears the masks and the kept interrupts | Our choice: a restarted SH-2 has no use for them |
| With HEN = 0 the H counter stands still in V blank | Our reading; the manual says only that HEN chooses whether there are H interrupts there |
| A PWM cycle is the register less 1; 0 counts as 4096 and 1 stops the timer | The manual's example: 1047 gives 22 kHz |
| V blank changes 224 master clocks after its H blank starts | Our choice; the two must not come at once. To be compared with hardware |
| Two routines in the vector ROM, at `$C0` (a byte write with RV set) and `$D4` (the eight bank registers) | The manual does not mention them. The places and uses are PicoDrive's, the code is ours |
| The master's check sum in communication word 8 is the Mega Drive header's | Our guess; the manual says only that the ROM computes one |
| When both SH-2s ask for the bus, the one that did not have it last gets it | The manual does not say |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_gate2_tb` | The gate's own: `sw/s32x_gate2.s` and `sw/s32x_gate2_sh2.c`, a 68000 and an SH-2 program, with our boot ROMs. Two starts through the handshake, with the SDRAM compared word for word; communication in words and bytes; each interrupt taken by both SH-2s, counted over a frame, masked, and all four waiting at once; the reset button (VRES); RV holding the SH-2s' cartridge reads; both SH-2s writing and reading each other's SDRAM; the times above |
| `s32x_gate2w_tb` | The same with a cartridge that takes 1 to 24 clocks, a DDR of varying latency, and the three boot ROMs loaded through the port |
| `s32x_sys_tb` | The registers and interrupts against a model written from the manual, 400,000 clocks at random; the manual's H count and PWM examples |
| `s32x_sdram_tb` | Both SH-2s at random against a model of the DDR, requests cut off by a reset, error responses and a DDR that never answers |
| `s32x_cart_tb` | Both sides at random and without a pause: data, every write once, RV, and no more than one cycle of waiting for the Mega Drive |
| `make boot_rom_check` | The committed boot ROMs are what `sw/boot` builds |

51 faults put into the RTL one at a time are each caught. Six were not at first; `s32x_cart_tb`
and parts of the other benches were added for them.

**D4 and the fit** are settled in [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

**Left for later gates**

- The SH-2 clock enable has an uneven beat (2, 2 and 3 master clocks). A program cannot see
  it, but an external event is seen up to 3 master clocks late.
- `hit_sh2` has no FTOA pin. The manual's workaround for lost interrupts writes TOCR to
  toggle it; those writes are accepted and do nothing, and our interrupts are not lost.
- Not in our boot ROMs: the check for Sega's initial program, the 32X CD path, the BSC
  settings (our bus does not use them), and the standby register at `H'4002`.

## Gate 3: The Shared Cartridge and the FIFO

**Built.**

| Module | What it is |
| --- | --- |
| `s32x_dreq` | The DREQ registers and the FIFO from the 68000 to the SH-2s' DMA channel 0: two blocks of four words |
| `s32x_cart` | The arbiter for one cartridge. When both sides start at the same time the SH-2 goes first; with both asking all the time they take turns. The Mega Drive's word is kept until its bus cycle ends, so a long cycle does not hold the cartridge |
| `s32x_sh2` | A word that came late no longer shortens the one after it: each takes the manual's clocks from the end of the one before |

**A fault in `hit_sh2`, fixed.** The test stopped on the first transfer that met a CPU running
from its cache. After each cycle-steal unit the CPU has the next turn. If it was not asking,
the DMAC started its access, and a CPU request during that access still took the bus away. The
turn now ends when the DMAC's access starts. The Saturn uses the same core. The trace suite's
318 programs had not found it; `dmac.S` has a case that fails on the old arbiter, and `hit_sh2`
checks in simulation that its outputs hold during a bus cycle.

**Times**, with a cartridge that answers at once and both sides asking:

| Access | Manual | Measured |
| --- | --- | --- |
| An SH-2's word | 8 to 17 SH-2 clocks | 8 |
| The Mega Drive's wait | 0 to 5 clocks of the 68000 | 0 (the word is there within 7 master clocks; `md` takes it after 8) |

This is faster than the console can be under load: our cartridge port is free again long
before a real ROM would be. A slow memory behind the port adds its own time: with 1 to 24
clocks a word an SH-2's word took up to 24 clocks and the Mega Drive's 51 master clocks. The
ZedBoard's DDR comes at Gate 7.

**Where the facts come from.** The manual (3.2 to 3.4) and its Supplement 1, "About FIFO": the
two blocks, FULL, DREQ0 for each word, 68S that clears itself, the length that counts down, the
DMA settings, and who waits for the cartridge. These are not in them:

| Choice | Reason |
| --- | --- |
| A write to the FIFO while it is full, or with 68S = 0, goes nowhere and is not counted | The manual calls the first undefined |
| Writing 68S = 0 empties the FIFO | The manual calls it a forced end; MAME and PicoDrive clear it |
| Reading an empty FIFO gives the last word again; the 68000 reads `$A15112` as 0 | Our choice |
| Either SH-2 can read the FIFO, and DREQ0 goes to both | The manual does not say which SH-2 has it |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_gate3_tb` | The gate's own: `sw/s32x_gate3.s` and `sw/s32x_gate3_sh2.c` with a 4 MB cartridge. The FIFO by hand; transfers of 4 to 4,096 words to each SH-2; one cut short; 65,536 words while both SH-2s read the ROM. All four banks and the fixed window read by the 68000, the VDP's DMA and the Z80, alone and while both SH-2s read at random through the cache and around it; RV switched with a DMA from `$000000` up each time. Every word the SH-2s read from the cartridge and the FIFO is compared, and the times above |
| `s32x_gate3w_tb` | The same with a cartridge that takes 1 to 24 clocks and a DDR of varying latency |
| `s32x_sys_tb` | Now with the FIFO in its model: DREQ0, FULL, the length and 68S at random |
| `s32x_cart_tb` | Now also that the SH-2 wins a tie, and that a Mega Drive read keeps its word while the SH-2 uses the cartridge |

28 faults put into the RTL one at a time are each caught, and so are Gate 2's 20 in the
registers and the cartridge arbiter. One was missed at first, because the bench took its times
from the counter under test; it now counts for itself.

**Left for later gates**

- DMA channel 0 takes rising edges of DREQ0, as the manual says to set it, and `hit_sh2` sees
  an edge only while the channel is enabled. So a program that fills the FIFO first and
  enables the channel afterwards waits for ever. PicoDrive starts the transfer in that case.
  To be compared with hardware, or with the first game that does it.
- The SH-2 side's FULL and EMPTY (`H'4006`) are the frame buffer's write FIFO: Gate 4.
- The fit trial was not run again at this gate.

## Gate 4: The VDP

**Built.**

| Module | What it is |
| --- | --- |
| `s32x_vdp` | The registers, the palette, the fill, the swap, the SH-2s' write FIFO, and one port to the hidden buffer that FM gives to the 68000's side or the SH-2s' |
| `s32x_fb` | One frame buffer: 128 KB of block RAM that can write single bytes. There are two |
| `s32x_line` | The picture: it reads the shown buffer and the palette just ahead of each dot, so it needs no line buffer |

`s32x` gives the 32X's picture out by itself (`o_mars_on`, `o_mars_pri`, `o_mars_dot`). Gate 5
mixes it with the Mega Drive's.

**Times.** A word, without a fill and with PEN high:

| Access | Manual | Measured, shortest |
| --- | --- | --- |
| SH-2: frame buffer read | 5 to 12 waits | 5 |
| SH-2: frame buffer write | 1 to 3 waits | 1; 3 when the FIFO is full |
| SH-2: palette, VDP registers | 5 waits or more; 5 | 5; 5 |
| 68000: frame buffer read / write | 2 to 4 waits / 0 | 2 / 0 |
| 68000: palette read / write | 2 / 3 waits or more | 2 / 3 |
| 68000: VDP register read / write | 2 / 0 waits | 2 / 0 |
| Fill | 7 + 3 clocks a word | The same |

In the picture a palette access in modes 1 and 3 waits for the next H blank, as on the console.

**Where the facts come from.** The manual (3.2 to 3.4 and 4.4) and its Supplement 1 (the write
FIFO). These are not in them, or can be read in two ways:

| Choice | Reason |
| --- | --- |
| No shift on a line whose address ends in `$FF` | Sega's 32X Technical Bulletin 14, as the 32XDK wiki reports it |
| The shift works in packed pixel mode only | The manual explains it for that mode, and PicoDrive does the same. MAME shifts every mode |
| The side without FM reads `$FFFF` at once and its writes are ignored | The manual says so in 3.2, but in 3.4 that such an access waits. A wait could hang the machine; MAME and PicoDrive ignore it |
| Single bytes can be written to the palette | The manual allows words only; MAME and PicoDrive take bytes |
| A fill leaves its address register on the word after the last one, in the same 256 words | MAME and PicoDrive |
| A fill's clocks are the SH-2s' | The manual says "cycles" |
| FEN is also high for the first 40 SH-2 clocks of each H blank, and accesses go on | The manual gives the refresh; our block RAM has none to do |
| FS read back is the buffer on show, so it changes when the swap happens | The manual |
| Addresses wrap at the end of the buffer | Our choice |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_gate4_tb` | The gate's own: `sw/s32x_gate4.s` and `sw/s32x_gate4_sh2.c` draw seven screens: packed pixel through the SH-2's DMA; the shift, with a line at `$FF`; direct colour by both SH-2s; run length by the 68000; fills with sprites through the overwrite image and by bytes; three modes on one screen; blank. The bench makes the same screens from their formulas, without reading the buffers or the palette, and compares every dot of every frame on show, also while the next screen is drawn. FM from both sides, and the times above |
| `s32x_gate4w_tb` | The same with a cartridge that takes 1 to 24 clocks and a DDR of varying latency |
| `s32x_vdp_tb` | The VDP alone against a model and a reference renderer written from the manual: ten frames at random with modes changed between lines, 121,000 reads and 181,000 writes by either side while the other side is refused, every word of both buffers at the end; fill, swap, PEN and FIFO clock by clock |

49 faults put into the RTL one at a time are each caught.

**The fit** was tried again: [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

**Left for later gates**

- Real time: the frame buffer's reads always take the manual's shortest time. The console is
  slower when the refresh or the picture is in the way.
- The frame buffer's second image for the SH-2s at `H'24040000`, which the 32XDK wiki reports
  and the manual does not mention, reads ones.
- 240 lines (PAL) can be written and does nothing (D6).
