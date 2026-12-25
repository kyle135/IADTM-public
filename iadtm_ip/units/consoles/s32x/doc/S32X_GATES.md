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
| [5](#gate-5-mixing-and-pwm) | Priority mixing; PWM | Every PRI and through-bit case matches; PWM samples match a model | Closed 2026-12-19 |
| [6](#gate-6-the-whole-console-in-simulation) | Whole console in simulation | Our demo, the 240p Test Suite's 32X port and homebrew run | Closed 2026-12-19 |
| [7](#gate-7-the-zedboard-image) | ZedBoard image | Timing met; the demo runs on the board | Closed 2026-12-20: the demo passes its board test, and `After Burner Complete` plays |
| [8](#gate-8-commercial-games) | Commercial games | Games from the SD card, each recorded in a compatibility table | Open: four games tried; all four play on the board, from the DDR; none from the SD card yet |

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

## Gate 5: Mixing and PWM

**Built.** `s32x` now gives out one picture and one sound.

| Module | What it is |
| --- | --- |
| `s32x_mix` | One picture from the Mega Drive's and the 32X's, dot by dot, 5 bits a colour |
| `s32x_pwm` | With Gate 2's registers and timer: the two FIFOs, the sides (LMD, RMD), the request to the SH-2s' DMA channel 1, and the height of each pulse |
| `s32x_snd` | The PWM averaged over each of the Mega Drive's samples (53.27 kHz) and added to it |

**The picture.** Where the Mega Drive shows its backdrop, the 32X's dot is seen. Elsewhere the
32X is in front if PRI and the dot's through bit differ, and behind if they are the same. A
blank 32X shows nothing. The output is 3 master clocks behind `md`'s.

**The sound.** A cycle is the register less 1, in SH-2 clocks. At each one's end both FIFOs give
their next width; an empty one leaves the last. Every TM cycles come the interrupt and, with
RTP, one DMA request.

**Where the facts come from.** The manual (3.2 to 3.4, 4.2 and 5.3). These are not in it, or it
can be read in two ways:

| Choice | Reason |
| --- | --- |
| LMD says where the left FIFO goes and RMD where the right one goes: 1 its own side, 2 the other | MAME. PicoDrive reads the settings that exchange one side only (LMD, RMD = 2, 0; 0, 2; 2, 1; 1, 2) in another way |
| Both FIFOs to one side, or the value 3: the manual forbids them. 3 is off, and with both on one side only the right one is heard | Our choice |
| A full FIFO drops its oldest width when another is written | PicoDrive and MAME |
| The mono register reads FULL or EMPTY only when both FIFOs are | MAME |
| An even byte waits, and its odd byte writes the width; the waiting bits serve once | PicoDrive. The manual has word writes only |
| Widths written by both sides in one clock both go in, the Mega Drive's second | Our choice |
| A side is silent, not at its lowest level, until its FIFO has given a width | Our choice: no click when the sound starts |
| The PWM's full swing is 4.2 of the YM2612's six channels | Between PicoDrive (4) and MAME (4.8 at the longest cycle; it does not scale the width by the cycle, so at 1,047 clocks it has 1.2). To be compared with hardware |
| The sum is cut off at 16 bits, not scaled down | The Mega Drive's level stays as it is without a 32X |
| A 4-bit Mega Drive colour repeats its top bit as the fifth | White is white, and a 4-bit output gets what it had |
| Where the 32X shows a picture a line has 320 dots, also when the Mega Drive draws 256 | The 32X's dots do not change. A dot takes the Mega Drive pixel at its last clock |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_gate5_tb` | The gate's own: `sw/s32x_gate5.s` and `sw/s32x_gate5_sh2.c` draw two planes and a sprite under direct colour and packed pixels, with PRI changed in mid-picture, at 320 and 256 pixels, with either machine's picture off. The bench makes both pictures from their formulas and compares every pixel. 200 pairs of widths are played by an SH-2, by its DMA channel 1 and by the 68000 in words, bytes and mono: order, time, side and height of each, and every sound sample with a PSG tone beside it. Since 2026-12-20 (the SCI) test 10 has the two SH-2s trade bytes over their serial link: asynchronous by polling and by interrupts, clocked by DMA at both ends; each checks what it got, and the bench counts the frames on both TxD lines and SCK's 512 rising edges |
| `s32x_sci_tb` | The SCI (`hit_sh2_sci`) alone: two wired as on the 32X. Reset values; 16 asynchronous formats at three rates against a decoder in the bench, with frame times; parity, framing and overrun errors; the multiprocessor bit; clocked full duplex, continuous, with SCK's period; receive-only clocking; the clock output and an external 16x clock; the flags' read-then-write-0 rule. Run with the clock enable every clock and every third. Eight faults put into the module are each caught |
| `s32x_gate5w_tb` | The same with a cartridge that takes 1 to 24 clocks and a DDR of varying latency |
| `s32x_mix_tb` | 200,000 random clocks: all 16 cases of dot, backdrop, PRI and through bit, the colours and the timing |
| `s32x_pwm_tb` | The PWM and the sound sum against a model with queues, 1.5 million clocks at random: flags in every clock, height, interrupt, DMA request, samples and their limits; single bytes; a 440 Hz sine |

47 faults put into the RTL one at a time are each caught. Two were not at first; `s32x_pwm_tb`
has a directed test for each.

**The fit** was tried again: [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

**Left for later gates**

- With the Mega Drive at 256 pixels PicoDrive's notes put the 32X's picture 3.25 pixels off on
  a real console. Ours has no such offset. To be compared with hardware.
- The level of the PWM beside the Mega Drive's sound, and the console's output filter.
- The ZedBoard's VGA port has 4 bits a colour, so the 32X's fifth is lost there: Gate 7.

## Gate 6: The Whole Console in Simulation

**Built.** A player, a demo cartridge and a comparison with MAME. The runs found one fault in the
RTL, in the reset button's sound.

| File | What it is |
| --- | --- |
| `hvl/s32x_play_top.sv`, `sw/s32x_play.cpp` | The player: `s32x` with `md_cart` and the DDR model at the ZedBoard's usual latency. It runs a cartridge image with buttons pressed at given frames, and records pictures, sound and each SH-2's progress. About 0.5 frames a second |
| `sw/s32x_demo.s`, `s32x_demo_sh2.c` | Our demo: each SH-2 draws half of a texture that turns and zooms, with Mega Drive text in front of it and the through bit in front of that; music in three voices on the PWM; the pad steers it |
| `sw/s32x_fetch_roms.py`, `s32x_roms.tsv` | Fetch the programs below from their authors' releases, by SHA-256. None is in the repository |
| `sw/s32x_mame_roms.py`, `s32x_mame_dump.lua`, `s32x_mame_cmp.py` | MAME 0.242 with our boot ROMs and the same buttons; each of our pictures is looked up among its, pixel for pixel |

**What ran.** No DDR error and no halt of the 68000 in any run.

| Program | Frames | What it did, and against MAME |
| --- | --- | --- |
| Our demo | 320 | 18 to 25 pictures a second; the pad and the music work. The 42 pictures before the first button match MAME's in both SH-2s' halves, but for the counters. The music has the same notes at the same strengths |
| 240p Test Suite 1.0 | 26 runs, 10,508 in all | The menu, all 14 test patterns, 10 video tests, the sound test and the controller test. Every still picture matches, but for the controller test's line about pad 2, which MAME has and the player does not. Fade steps, whose palette changes in mid-picture, and the moving tests follow the clock and match only in part |
| `Anarch` 1.0 | 720 and 640 | Title, story and a 3D level, in which the pad walks and turns. The pictures match up to the level, and so does its first view, but for white dots left of the story's text, of which ours had shown more. Walking was looked at, not compared: MAME draws 2.5 times as fast |
| `Noudar` 0.1.0 | 420 and 380 | Title and story match. In the 3D level the pad walks, turns and strikes; nothing to compare it with (below) |
| `GameTap` 1.1.1 | 200 | The intro: 183 frames match. The other 17 are steps of a zoom that follows the clock, and MAME skips them |

**The reset button**, in our demo and the 240p suite: both start again. The demo had to learn
it: a program restarts its SH-2s itself when VRES comes, and its 68000 side must not read the
cartridge at `$000000`, which is then the vector ROM.

**The fault, fixed.** While the button is held the Mega Drive gives no sound samples, and
`s32x_snd` added up the PWM until its sum overflowed: one wild sample, a click, at every reset.
It now stops after one sample's 1,008 clocks. `s32x_pwm_tb` stops the samples 30 times in its
random part; the old module fails it.

**MAME as a reference**

- MAME's `$A15100` reads without ADEN and RES. The 240p suite, Anarch and Noudar read it, set
  FM and write it back, which turns MAME's 32X off: a black screen. The manual has both bits
  readable (3.2.1). `s32x_mame_dump.lua` gives MAME the bits back, and all four programs run.
- MAME's SH-2s never wait for memory. Ours take the manual's times, so they are behind and
  draw fewer pictures. Pictures are therefore compared by content, not by frame number.
- In `Noudar`'s level MAME's slave SH-2 stays in its sound mixer and never answers the master,
  so MAME's picture stops there. Ours goes on.
- MAME's picture can change buffers in mid-picture; ours changes in V blank, as the manual says.
- MAME does not say what a console does. The times are still to be compared with hardware.

**Seen and not faults**

- Our master boot ROM adds up the cartridge to the end its header gives, as the manual's flow
  chart has it: 4 MB take 76 frames (1.3 seconds) before the program starts.
- The 240p suite's menu copies its whole picture byte by byte at every redraw: 72 KB at 17
  SH-2 clocks a byte, 5 frames. A button pressed for 3 frames can fall between two looks at
  the pad. MAME, without waits, never misses one.
- Anarch starts with 43,775 PWM samples of a ramp (2 seconds) before its title.

**A correction to Gates 4 and 5.** `make questa_all` failed `s32x_pwm_tb` and `s32x_vdp_tb`: Questa
2021.1 with `+acc`, the default here, gives wrong values for a size cast of `$urandom_range`.
Both benches pass without it, and the Makefile now leaves it out. All sixteen benches pass
with `make questa_all` and in Verilator, on the source with `mot_68000` rev 1.40.

**The fit** was tried again: [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

**Left for later gates**

- A commercial game; the 6-button pad and a second pad on this console.
- The level of the PWM beside the Mega Drive's sound.
- `s32x_play_top` keeps a bank write (`/TIME`) that comes in the same clock as a write to the
  cartridge. The board's top must do the same: Gate 7.

## Gate 7: The ZedBoard Image

**Passed** on the board on 2026-12-20: the demo passes the board test, and `After Burner Complete` plays.

**Built** in [`zedboard_xc7z020/s32x`](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md): the
Mega Drive's image with `s32x` in `md`'s place.

| Question left for this gate | Answer |
| --- | --- |
| The SDRAM and the cartridge on one DDR port, or two | Two: the SDRAM has `S_AXI_HP1`, so it does not wait for the cartridge's line fills. The PS wrapper is the PS1's |
| A mapper's register write in the same clock as a cartridge write | The board's core keeps it until a clock without one |
| Five bits a colour on a 4-bit port | The lowest is dropped. The Mega Drive's colours are exact that way, and dithering would spoil them |
| The reset button | SW5 up and BTNR. BTNC is power off and on |

**The build** (Vivado 2024.2, default directives): 45,213 LUTs (85%), 97% of the slices, 133 of 140 block RAM
tiles; setup slack +0.094 ns, hold +0.037 ns at 53.69 MHz, no failing path and none without a constraint
(2026-12-20, with the Mega Drive's TAS change; the first build, on 2026-12-19, had +0.122 ns).

**Checks.** `make sim_check` there, five runs in Verilator: the demo from the DDR and from an SD card; BTNC in the
middle of an SDRAM burst; the reset button; no cartridge. In each run with a picture, the VGA picture is compared
dot for dot with the console's, and both DDR ports are watched for faults.

**On the board** (2026-12-20, setup slack +0.094 ns): the demo passes the board test. Its picture turns and
zooms, the music plays, the pad steers it, and SW5's volume and both resets work. `make read` gives 59.9 frames a
second and both SH-2s in the SDRAM, with no DDR error, on four loads. `After Burner Complete` plays from the DDR: the
title screen, the music and the game. Two of `make read`'s status bits are wrong. One says the 68000 has halted, while
it runs ([`BUG-092`](https://github.com/kyle135/IADTM-public/issues/267)), fixed the same day: `md` takes it from
`mot_68000`'s new `o_halted` (rev 1.41), and the rebuilt image (+0.412 ns) reads 0 on the board. The other is an SD card error from the
PS1's card that was in JA, not yet looked into.

**Before the board:** the [board test](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md#board-test)
(picture, music, pad, both resets), and `make read`, which shows the SH-2s' program counters and the error bits over
JTAG. The DDR's latency under both ports' load is not measured.

## Gate 8: Commercial Games

**Open.** The games are loaded into the DDR over JTAG (`make program ROM=...`) or run in the ZedBoard image's
bench (`s32x_zed_core_tb`, `+every=N` for pictures, `+comm` to log the communication words). None has been loaded
from the SD card yet: the card in JA is another console's. Since the 7.05 bitstream (2026-12-24, with `BUG-101`'s fix) the loader reads that card without an error and skips it as another console's image; a card with a 32X image is still to be tried. Card images are in
`roms/sd/s32x/`; the ROMs are never committed.

| Game | Where | What runs | Fixes it needed | Open |
| --- | --- | --- | --- | --- |
| After Burner Complete | Board, DDR (2026-12-20) | Title, music, the game | None | From the SD card |
| Knuckles' Chaotix | Board, DDR (2026-12-22) | Title, the HUD, rings and characters, play | The DREQ FIFO in flip-flops (6.47): Vivado dropped its RAM in the whole design | From the SD card; the fades against a console |
| NBA Jam Tournament Edition | Board, DDR (2026-12-23, bitstream 6.93; save 2026-12-24, 7.05); simulation, 900 frames | Title, music, the game (the user played it on the board); the save works: initials and a record entered, BTNC (power-on reset), and the same initials brought the record back; on 2026-12-25, with `mot_68000` rev 1.46, it played but the save seemed lost (cause unknown, to be tried again); in simulation the SEGA logo and both licence screens, and it reads its EEPROM at boot (524 line writes from md in 450 frames) | Its serial EEPROM in `md_cart` (6.92) | From the SD card, with its save written back to the card (built 2026-12-25 in simulation, `zedboard_sd_save`; not yet on the board) |
| Star Wars Arcade | Board, DDR (2026-12-23, bitstream 6.93); simulation, 900 frames | Title, music, the game (the user played it on the board); in simulation the 3D SEGA logo, the LucasArts logo, the copyright screen and the attract screen by frame 840 | `hit_sh2`'s WDT clears OVF on a write of 0 (6.93, VERIFY Q): its slave's ITI handler never reads WTCSR | From the SD card |

The simulation runs have no pad, so they stop at the attract screens; the bench checks every dot against the
console's own picture and both DDR ports for faults, and both games passed those checks.

