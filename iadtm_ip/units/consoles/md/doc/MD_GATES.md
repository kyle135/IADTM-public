# Mega Drive / Genesis — Gate Definitions

The Mega Drive core (`FEAT-047`) is built in Gates 0-10, NTSC first, for the ZedBoard.
Each gate names its scope, the checks that prove it, and what must be true for it to
close. Gates 3 and 4 could run in parallel after Gate 2, and Gate 8 can start after
Gate 3. See the [hardware description](MD_HARDWARE.md) for the blocks.

All benches run from this unit with `make verilator_all` (twenty today).

| Gate | Scope | Size | Status |
| --- | --- | --- | --- |
| [0](#gate-0-prerequisites) | `mot_68000` clock enable | M | Done |
| [1](#gate-1-skeleton) | Skeleton, clocks, 68000 memory map | S | Done |
| [2](#gate-2-io-pads-interrupts) | I/O, pads, interrupts | S | Done |
| [3](#gate-3-z80-subsystem) | Z80 subsystem without sound | M | Done |
| [4](#gate-4-vdp-ports-memories-timing) | VDP ports, memories, raster timing | M | Done |
| [5](#gate-5-planes) | Planes, window, scroll, video output | L | Done |
| [6](#gate-6-sprites) | Sprites, priority, shadow/highlight | L | Done |
| [7](#gate-7-dma) | VDP DMA and access-slot timing | L | Done |
| [8](#gate-8-sound) | YM2612 and PSG | M | Done |
| [9](#gate-9-cartridge-and-compatibility) | Cartridge SRAM and compatibility | M | Done |
| [10](#gate-10-zedboard) | ZedBoard image | L | Done |

Sizes are rough judgements relative to each other, not time estimates. Each closed gate's
benches were also checked by breaking the RTL on purpose and confirming a check fails.

---

## Gate 0: Prerequisites

**Scope.** A clock-enable input on `mot_68000`, so it runs at MCLK/7 inside the
53.69 MHz domain, with the enable tied high giving exactly the old behaviour.

**Checks.** In `mot_68000`: `make regression` with the enable tied high, and
`make ce_check` (part of `regression`), which reruns the software suite and the 1,606
Gate 13 cycle cases with the enable at /7 (3 and 4 clocks apart). The `ng` benches still
pass. Vivado meets 53.693 MHz on the XC7Z020 with a 3-cycle multicycle constraint.

**Closes when** every bus-state count matches with the enable tied high and pulsing.

## Gate 1: Skeleton

**Scope.** `md`, `md_clkgen` and `md_cpu_map`, with work RAM and a behavioural ROM model.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_clkgen_tb` | Every enable's spacing and alignment over 2,100 master clocks, and a reset mid-run |
| `md_cpu_map_tb` | 4,481 bus cycles timed as the 68000's: every 64 KiB page, both sides of 36 region edges, mirrors, ready delays of 0-9 bus states per region, interrupt acknowledge; each against a reference decoder |
| `md_tb` | `sw/md_gate1.s` on the whole board: work RAM by byte, word and long word, mirrors, every region, unmapped space, a ready-delay sweep; every bus cycle checked, and `/AS` width against the wait count |

**Closes when** a self-written ROM reaches its pass PC, reads and writes work RAM by byte
and word, and every region is checked for decode, mirroring and `/DTACK` timing.

## Gate 2: I/O, Pads, Interrupts

**Scope.** The version register, the controller data and control registers, the 3- and
6-button pads (with the TH counter and timeout), the TH interrupt, and the interrupt
encoder.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_io_tb` | Every register, byte-lane writes, data reads mixing outputs and pins, the 3-button pad for every button, the 6-button sequence, restart and timeout, empty ports, the TH interrupt |
| `md_irq_tb` | Every flag and enable combination, latched flags, each acknowledge clearing only its level, 20,000 random clocks against a model |
| `md_gate2_tb` | `sw/md_gate2.s`: the version, 20 button sets on a 3-button pad, 12 full 6-button sequences with the real timeout, empty ports, and interrupts in the order 6, 6, 4, 4, 6, 2 |

**Closes when** each register passes directed tests and a ROM reads both pad types.

**Open questions:** pads answer TH at once (a real pad takes about a microsecond); serial
registers are storage only.

## Gate 3: Z80 Subsystem

**Scope.** `md_zbus`: Z80 RAM, BUSREQ and RESET from the 68000, the bank register, the
window into 68000 space with bus arbitration, and the YM2612 register file with working
timers.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_ym2612_tb` | Timers A and B at several periods (first flag within one count, later periods exact), enables, flag resets, status at all four addresses |
| `md_gate3_tb` | `sw/md_gate3.s` loads `sw/md_gate3_z80.asm` and drives it through a mailbox: the control registers, Z80 RAM from the 68000, the window for 17 banks against the 68000's own reads, Z80 writes to work RAM and the PSG, both timers, a round trip, a Z80 reset mid-run; every window access checked as exactly one 68000 cycle, and the stall measured |

The Z80 program is assembled by `sw/z80asm.py`, a small two-pass assembler for the subset
used.

**Closes when** a 68000-Z80 round trip works, the Z80 reads 68000 ROM through every tested
bank, and the 68000's stall is measured.

**Open questions:** the window reaches everything (some targets lock up on the console);
Z80 RAM is dual-port; the YM2612 is never busy; BUSREQ's other status bits read 0.

## Gate 4: VDP Ports, Memories, Timing

**Scope.** The VDP's ports, command protocol, FIFO and prefetch, VRAM, CRAM and VSRAM,
the 24 registers, H32/H40 line timing with access slots, the H-interrupt counter, the
V-interrupt (to the 68000 and the Z80) and the HV counter.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_vdp_tb` | Every register, the command protocol, VRAM (each increment, odd addresses, wrap, byte writes, all 64 KiB against a model), CRAM, VSRAM, the read wait, FIFO pops per line, every pixel's width, 3,420-clock lines, 896,040-clock frames, blanking edges, slot counts, interrupt positions, H-interrupts for several register 10 values, the HV counter and latch, interlace, the display bit and backdrop changed in mid-line and in the blank before a line, the PSG port |
| `md_gate4_tb` | `sw/md_gate4.s` and `sw/md_gate4_z80.asm`: the memories through the ports, FIFO full then empty, V- and H-interrupts per frame, the Z80's interrupts, the Z80 reading the VDP through the window, the PSG from both CPUs; lines, frames, acknowledges and 4,457 HV reads measured at `md`'s pins |

**Closes when** each register and memory passes directed tests, and line, frame and
interrupt timing are measured in master clocks for H32 and H40.

**Open questions:** Gate 7 moved the slots and corrected the blanked
counts; interlace
fields stay 262 lines; some reads return 0 where the console returns the FIFO's next word;
Mode 4, PAL, 128 KiB VRAM and the debug register are not built.

## Gate 5: Planes

**Scope.** Planes A and B, the window, every scroll mode, tile priority, the backdrop, and
RGB with syncs.

**Checks.** `sw/md_gate5_gen.py` makes five test screens from a seeded generator (random
tiles, name entries with every priority, palette and flip, scroll tables, VSRAM) and draws
each with its own reference, which shares no code with the RTL. The screens cover H32 and
H40, every plane size, full, per-cell and per-line horizontal scroll, 2-cell vertical
scroll, the left column blank, left and right windows (with the window bug), prohibited
settings, and a raster split from an H-interrupt. `md_gate5_tb` captures `md`'s RGB for
each and compares every pixel (57,344 in H32, 71,680 in H40): all five match. It also
checks that every pixel shown was drawn for its own line.

**Closes when** self-written ROMs draw test screens in H32 and H40 that match the model
pixel for pixel.

**Open questions:** registers and VSRAM are taken once per line, not as each column is
fetched; prohibited settings follow Genesis Plus GX; interlace mode 2 tiles, the
palette-select bit and the border colour are not built.

## Gate 6: Sprites

**Scope.** The sprite list walk, per-line and per-frame limits, masking, collision and
overflow, priority against the planes, and shadow/highlight.

**Checks.** `sw/md_gate6_gen.py` makes five screens and draws them with its own reference:
50 sprites of every size, flip, palette and priority off every edge; 18 sprites on one
line in H32 with the pixel limit, the cut sprite and the X = 0 mask; shadow/highlight in
H40 and H32; a SAT moved after it was written, a link loop and the worst-case line.
`md_gate6_tb` compares all five frames (they match), checks that each line was drawn before
it showed, and that status reads see each sprite flag set and clear.

**Closes when** directed frames for each feature, including over-limit lines, match the
model.

**Open questions:** no test tells an 80-entry walk from 81; the list for line t is built
during line t - 1; overflow counts sprites only; interlace mode 2 sprites are not built.

## Gate 7: DMA

**Scope.** 68000-to-VDP DMA holding the 68000 off the bus, VRAM fill and VRAM copy, with
FIFO and DMA rates set by the access slots in active and blanked lines.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_vdp_dma_tb` | Transfers to VRAM, CRAM and VSRAM (every increment, odd addresses, the 128 KiB source wrap, length 0, slow memory), fills and copies against the bench's own model of every memory and the SAT cache; the busy bit; M1 clear; units per line in H32 and H40, active and blanked; 59 random transfers, 60 fills and 60 copies ending at the slot their length calls for |
| `md_vdp_tb` | Also: every slot's master-clock position against Genesis Plus GX's tables |
| `md_cpu_map_tb` | Also: DMA reads of every 64 KiB page |
| `md_gate7_tb` | `sw/md_gate7.s` and `sw/md_gate7_z80.asm`: transfers read back by the 68000 (with a slow cartridge in tests 1-3), fill, copy, a register write straight after a DMA command, 24 transfers on active lines against a Z80 reading the cartridge, and Gate 6's five screens uploaded by DMA, which match the same frames; no 68000 cycle between the command and the transfer; the stall measured at the slots |

**Closes when** transfers check word for word, and transfer lengths and 68000 stall times
match the slot model.

**Open questions:** the rules and rates are Genesis Plus GX's, not measured on a console;
the refresh slot outside the display width is placed by spacing; a register write does not
stop a running fill or copy; a copy with CD4 clear ends instead of locking up; DMA from
the Z80 and I/O ranges reads work RAM.

## Gate 8: Sound

**Scope.** `md_ym2612` with its FM in `md_fm`, built from `ng_fm` (six channels, the
channel 6 DAC, the output stage), and the PSG, mixed to one signed stereo output.
`sms_psg` was planned for the PSG, but its noise cannot follow tone 3 and its output is one
PWM bit, so `md_psg` is new.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_fm_tb` | About 28,000 port writes over 74,800 samples, compared on both sides and both timer flags at every sample: every algorithm and feedback level, envelopes, SSG-EG, LFO, channel 3's modes, CSM from the real timer A, the DAC, the 9-bit limits, the address register, random traffic |
| `md_ym2612_tb` | Also: the busy bit's length, and data through the wrong port |
| `md_psg_tb` | All 16 volumes, tone periods (0 and 1 included), byte and latch forms, both noises at every rate against the bench's own shift register, the restart on a noise write |
| `md_snd_mix_tb` | The PSG average, the limits, 2,000 random samples |
| `md_gate8_tb` | `sw/md_gate8.s` and the Z80 driver `sw/md_gate8_z80.asm`: silence, a PSG tone, timer-paced DAC samples, an FM tone and all three at once at `md`'s output; the PSG through a YM2612 reset; every sample of the run against the bench's own mix |

`make fm_ref_check YMFM=<dir>` plays the script on ymfm's `ym2612`, timers and status
included, for three seeds (223,763 samples): `md_fm_gen.py`'s model and `md_ym2612` both
equal it in every sample.

**Closed when** directed tests passed and the FM matched ymfm's YM2612 engine sample for
sample.

**Open questions:** ymfm limits a channel to -257..256, one step wider at each end than the
9-bit DAC that Nuked-OPN2 models; the core follows ymfm. The reference player corrects two
ymfm shortcuts (see `sw/md_fm_ref.cpp`): when it samples the key state, and that channel 6
stops while the DAC plays. The PSG's rules and its level against the FM are Genesis Plus
GX's, and nothing here was compared with a console.

## Gate 9: Cartridge and Compatibility

**Scope.** `md_cart` with SRAM and its `$A130F1` enable; then public homebrew and test
ROMs; then user-supplied images.

**Checks.**

| Bench | Checks |
| --- | --- |
| `md_cart_tb` | 21 headers (odd, even and 16-bit RAM, EEPROMs, bad and missing ones); the map, lanes and `$A130F1` against a model; ROM latencies; the save port and its dirty flag; NBA Jam TE's EEPROM over I2C (page writes, ACK polling, the three kinds of read, another device code) |
| `md_gate9_tb` | `sw/md_gate9.s` and `sw/md_gate9_z80.asm`: a cartridge that saves over its ROM, from the 68000 and the Z80, is reset and finds the save |

| Comparison with MAME 0.285 | Checks |
| --- | --- |
| `make mame_check ROM=` | Plays an image on `md` and on MAME with the same presses; each frame must appear in MAME's recording within 120 frames, and each second's sound must match in third-octave levels (3 dB, median) |
| `make timing_check` | Work done in four frames under 14 loads (CPU, DMA, FIFO, Z80 window) |

Twenty-two titles were run; the [README](../README.md#compatibility) lists each with its
differences. They found one bug: the display bit was taken at the V step, so a display turned
on from an H-interrupt came a line late. It and the backdrop register now act at once, and
`md_vdp_tb` checks both.

**Closed when** Sonic 3 matched MAME over a 2,699-frame script (2,698 frames equal, one
half updated; sound 1.4 dB; the save identical), and every title was recorded with its known
failures. MAME is GPL-2.0+ and is only run as a separate program.

**Open questions:**
- One commercial game was tested, for 45 seconds.
- MAME is not a console. It gives DMA and FIFO waits almost no time, so the core's DMA timing
  is checked only against the documented slots.
- The Gate 5-7 test ROMs differ from MAME in corner cases: prohibited plane sizes, H scroll
  mode 1, two-cell V scroll with fine H scroll, and sprite masking. Gates 6 and 7 stop early
  in MAME on their own checks. Which is right needs a console.
- `mot_68000` runs short loops 2-4% slow (its Gate 14).

## Gate 10: ZedBoard

**Scope.** `iadtm_fpga/xilinx/zedboard_xc7z020/md`: cartridge ROM in the PS DDR, written
there by xsdb with `make program` and read through a 64 KB cache, VGA through a line
doubler, ADAU1761 audio, and pads on the buttons, switches and USB controllers. The
ZedBoard is the project's sign-off board for functionality. Block RAM need is about
52 of the 140 RAMB36: 36 for `md` and 16 for the battery RAM.

**Closes when** timing closes at 53.69 MHz and a ROM runs on the board.

**Closed** 2026-12-16. Timing: WNS +1.020 ns, with the 68000's registers on a 3/2 multicycle and
the Z80's on 2/1. On the board the demo cartridge's bars, tone, pad (USB controller and the
board's buttons and switches) and SW5 volume work, and Streets of Rage 3 loads from the SD
card and plays with its music. The first build never ran the 68000: Vivado synthesised the
pulled-up `/HALT` net as a constant 0 (`mot_68000` README, `/HALT Input`).
