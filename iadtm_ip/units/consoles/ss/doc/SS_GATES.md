# Sega Saturn — Gate Definitions

The Saturn is brought up as a ladder of gates. Each gate names a piece of behaviour, the
command that checks it, and what must be true for it to close. A gate closes only when
its RTL and its checks are both complete, and a later gate includes the earlier ones.
The sign-off board is the [QMTECH XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/README.md) since
2026-12-27 (D1). Board checks passed before that ran on the ZedBoard and count for their gates; what is
still open runs on the new board, after the console has started there.
A gate that names a board check closes only when that check has passed on the board.

Unit targets run from `iadtm_ip/units/consoles/ss`; board targets from
`iadtm_fpga/xilinx/qmtech_xc7k325t/ss`. [SS_SCOPE.md](SS_SCOPE.md) holds the block
inventory, decisions, memory plan, fit budget and risks, and
[SS_HARDWARE.md](SS_HARDWARE.md) describes the blocks these gates exercise.

| Gate | Scope | Status |
| --- | --- | --- |
| [0](#gate-0-structure-and-toolchain) | Structure and toolchain | Closed |
| [1](#gate-1-sh-2-instruction-set) | SH-2 instruction set | Done (2026-12-13) |
| [2](#gate-2-sh-2-on-chip-modules-and-cache) | SH-2 on-chip modules and cache | Done (2026-12-14) |
| [3](#gate-3-two-cpus-the-memories-and-the-bios-start) | Two CPUs, the memories, and the BIOS start | One item open: the no-disc CD block from Sega's documents |
| [4](#gate-4-scu) | SCU: interrupts, DMA, timers, DSP | Steps 1-6 of 7 done ([SS_GATE4.md](SS_GATE4.md)); step 7's ZedBoard checks pass, its console probe is deferred (the user's Saturn does not power on) |
| [5](#gate-5-vdp2-scroll-planes) | VDP2 scroll planes | The checks of all 7 steps pass, on the board too ([SS_GATE5.md](SS_GATE5.md)); its VERIFY choices need a working Saturn: the reference model; VRAM and colour RAM; the scroll planes' picture in every format, with zoom, line scroll, colour calculation and colour offset |
| [6](#gate-6-vdp1) | VDP1 and the sprite layer | Steps 1 to 7 of 7: the reference model; registers, frames and the command walk; lines and polygons; sprites; colour calculation; VDP2's sprite layer, in simulation; step 7: the whole console, in simulation and on the ZedBoard (2026-12-22): VDP1's four test pictures and the US BIOS's language screen with VDP1's highlight have the models' CRC-32s ([SS_GATE6.md](SS_GATE6.md)) |
| [7](#gate-7-scsp-and-the-sound-cpu) | SCSP and the sound CPU | All 6 steps are built ([SS_GATE7.md](SS_GATE7.md)). In simulation every sample, the DSP's included, equals our model's. The board image meets timing (2026-12-25) at 93% of the LUTs and 99.6% of the slices, and on the ZedBoard (2026-12-26) the user heard the test tones, the US BIOS's menu sounds and its start-up chime. Left: the DSP on the board (off by default, since its instruction layout is ours) and the BIOS sound compared with our model sample for sample |
| [8](#gate-8-vdp2-complete) | VDP2 complete | Not started |
| [9](#gate-9-smpc-peripherals-and-backup-ram) | SMPC peripherals and backup RAM | The pad part, ahead of Gates 7 and 8: all 3 steps pass: INTBACK's peripheral data and the BIOS's language screen moved by a pad, in simulation; on the board (2026-12-23) every Saturn button from a USB controller in JC, and the US BIOS past its language screen at a press ([SS_GATE9.md](SS_GATE9.md)). Backup RAM kept on the SD card passes in simulation (2026-12-27). Left: a second controller and backup RAM on the board, and the port pins (the RTC and SMEM came with Gate 3) |
| [10](#gate-10-cd-block-and-discs-from-the-sd-card) | CD block and discs from the SD card | Steps 1-6 of 7 done in simulation ([SS_GATE10.md](SS_GATE10.md)): disc images, the sector buffer, the CD block's firmware on `mips32_1`, and the console's commands to it, those for files included; the disc check is missing |
| [11](#gate-11-board-image) | Board image | Not started (the board runs the gates' test programs and the BIOS) |
| [12](#gate-12-compatibility) | Compatibility | Not started |
| [13](#gate-13-timing-accuracy) | Timing accuracy | Not started |

---

<a id="evidence"></a>

## What counts as evidence

- **Sources.** Sega's Saturn manuals (SCU, VDP1, VDP2, SCSP, SMPC, the CD block's host
  interface) and Hitachi's SH7604 hardware manual and SH-1/SH-2 programming manual. No
  emulator, SDK or other project's source is read, copied or run, and no third-party
  test suite is used. Where a manual is silent, a test program of our own run on the
  user's console settles the question; the answer is written into `SS_HARDWARE.md` with
  how it was measured.
- **Reference models.** Our own, in `sw/tools/`, each written from the manuals and
  checked on its own (`sh2_ref.py`, `sh2_timing.py`, `scu_dsp_ref.py`, `vdp2_ref.py`,
  `vdp1_ref.py`, `scsp_ref.py`). The RTL is compared against them trace
  for trace, pixel for pixel or sample for sample, never against itself.
- **Programs.** Test programs of our own (`sw/cpu/*.S` and those to come), built with
  the `sh-elf` toolchain without its C library (`-nostdlib`). Each checks its own known
  answers as well as running under a reference.
- **The user's BIOS and discs** are run, never stored: read in place from the user's
  paths (decision D5). A check that needs them says so, and reports what it saw. One exception (the user, 2026-12-27):
  the CD routines in the BIOS were read for the format of the CD block's commands ([`SS_CD_COMMANDS.md`](SS_CD_COMMANDS.md)).
- **Counts.** A gate's check reports a count (programs, frames, samples, addresses)
  and passes only with no failures; known failures are not waived.

---

<a id="gate-0"></a>

## Gate 0: Structure and toolchain

**Scope.** Every block has a real port list and compiles, `ss` decodes the SH-2 address
map, and SH-2 test programs can be built.

**Check.** `make top_lint` (Verilator `-Wall` over the whole design: no errors);
`make verilator_all` runs `ss_map_tb` (236,193 checks against a reference written as plain
ranges from the SCU manual in `hvl/ss_map_ref.svh`, including that the byte after each
window is not the same device). The `sh-elf` toolchain (binutils 2.44, GCC 15.3.0)
builds `-m2` code.

**Closes when** every window of `ss_map` matches the SCU manual's address map, with no mirrors.

**Status.** Closed 2026-12-17. `ss_map` and `ss_map_ref.svh` decode exactly the windows of
the SCU manual's figures 1.3 and 1.5 (ST-97-R5); every shaded address gives no device. The
splits inside the sound and VDP1 regions belong to Gates 7 and 6. Not yet run with the
change: the BIOS boot (`bios_check`) and the ZedBoard timing, which had 0.162 ns of slack.

<a id="gate-1"></a>

## Gate 1: SH-2 instruction set

**Scope.** `hit_sh2` (in `iadtm_ip/units/cpu/hit_sh2`) executes the SH-2 instruction
set as the SH-1/SH-2 programming manual and the SH7604 hardware manual give it:

- Every instruction, including `DIV0S`/`DIV0U`/`DIV1`, `DMULS`/`DMULU`, `MUL.L` and
  `MAC.W`/`MAC.L` with the S bit, and every addressing mode
- Delayed branches and their slots, slot-illegal instructions, PC-relative addressing in
  a slot
- Exceptions: reset vectors, manual reset, address errors, illegal instructions,
  `TRAPA`, `RTE`, a moved VBR; IRL interrupts with SR.I masking (auto and external
  vectors), NMI, `SLEEP` woken by an interrupt
- The pipeline's cycle counts, interlocks included
- The SH-1 build (`SH1 = 1`), for a low-level CD block later

**Check.** `make sh2_trace`: the RTL against the reference interpreter `sw/tools/sh2_ref.py`,
instruction, register-write and store traces, on directed programs (`sw/cpu/*.S`, each
with its own known answers) and constrained-random programs (`sw/tools/sh2_random.py`).
`make sh2_timing`: the same programs' cycle counts against `sw/tools/sh2_timing.py`, a
model of the programming manual's section 7.

**Closes when** every program matches the reference and takes the timing model's states.

**Status.** Done (2026-12-13). 260 of 260 programs matched the reference then (ten
directed, 250 random of 2,000 instructions); today's suite is 318 of 318 (`sh2_trace`)
and 264 of 264 (`sh2_timing`).

<a id="gate-2"></a>

## Gate 2: SH-2 on-chip modules and cache

**Scope.** The SH7604's own modules, which Saturn software uses directly: the INTC,
DIVU, FRT (with input capture for MINIT/SINIT), WDT, BSC registers and refresh timer,
the SBYCR, UBC and SCI stubs, the cache (four ways, both modes, the purge and array
areas, CCR) and the DMAC (both channels, every mode). The plan and its record are in
[`hit_sh2/doc/HIT_SH2_GATE2.md`](../../../cpu/hit_sh2/doc/HIT_SH2_GATE2.md).

**Check.** `make sh2_trace` with the module programs (`intc.S`, `divu.S`, `frt.S`,
`wdt.S`, `bsc.S`, `stubs.S`, `cache.S`, `dmac.S`), each checking answers worked from the
hardware manual, with `sh2_ref.py` modelling each module. `make sh2_trace_ce`: the suite
with idle clocks between `i_ce` pulses (decision D7). `make sh2_pair_fit`: fit checkpoint
1. `make sh2_board_bit`, `make sh2_board_program`: one `hit_sh2` on the ZedBoard running
eight directed programs.

**Closes when** every module program matches, the suite passes under D7's clocking, fit
checkpoint 1 is recorded in [SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints), and the board
smoke test passes.

**Status.** Done (2026-12-14): 318 of 318 in both trace suites; 21,591 LUTs for two
cores at 57.27 MHz; all eight programs pass on the board, round after round.

<a id="gate-3"></a>

## Gate 3: Two CPUs, the memories, and the BIOS start

**Scope.** The master and slave share the C-bus, the C-bus memories live in the PS DDR
behind the caches, the SMPC's commands work, every device answers its registers, and the
user's BIOS starts. The plan and its record, in five steps, are
[`SS_GATE3.md`](SS_GATE3.md).

**Check.**

| Command | What it checks |
| --- | --- |
| `make ss_dual` | Master and slave on the C-bus, MINIT/SINIT, the SMPC starting and stopping the slave; caches on and off; also on the DDR model at the board's measured latency |
| `make verilator_all` (`ss_smpc_tb`, `ss_cdblock_tb`, `ss_ddr_tb`, `ss_ddr_arb_tb`, `ss_b16_tb`, `ss_scu_tb`, `ss_scu_timer_tb`, `ss_scu_dma_tb`) | Each block alone against expectations written in the bench |
| `make ss_smpc` | Every SMPC command's OREG31 and SF from the master, on the whole top |
| `make ss_devregs` | The SCU, VDP1, VDP2 (with its display timing) and SCSP registers, and the no-disc CD block, from the master |
| `make bios_check BIOS=<path>` | The user's BIOS on the whole top: it must reach its first VDP2 register write (`bios_vdp2`) |
| `make cdb_probe`, run on the user's Saturn | The CD block's registers, reset signature, status reports and command answers with no disc ([step 6](SS_GATE3.md#step-6-the-cd-block-measured-on-the-users-saturn)) |
| Board: `make program`, `make read` | The dual test passes on the ZedBoard with the caches on and off |

**Closes when** every check above passes, with the no-disc CD block's answers and its
bench's expectations taken from Sega's documents or from the probe's readings on the
user's Saturn.

**Status.** Every check passes, in simulation and on the board (2026-12-16; on
2026-12-17 the US BIOS ran on the board too). Open: the no-disc CD block's answers
(decision L in `SS_GATE3.md`) were worked out from an SDK's register map and an
emulator's source; they are to be redone from the probe's readings on the user's Saturn
(`sw/cdb_probe`, written 2026-12-17, not yet run), with `ss_cdblock_tb`'s expectations. Two items once listed here belong to later gates: C-bus arbitration with
the SCU's DMA (Gate 4, which builds that DMA) and the slave started by the BIOS (Gate 10:
the BIOS starts it when it boots a disc).

<a id="gate-4"></a>

## Gate 4: SCU

**Scope.** The SCU as Sega's SCU manual gives it:

- The interrupt controller: every source, mask and level, the vectors given to the
  master, the A-bus interrupt acknowledge
- DMA levels 0-2, direct and indirect, every start factor and address-add setting, the
  manual's restrictions (no A-bus writes, no VDP2 reads, WRAM-L), and its arbitration
  with the two SH-2s on the C-bus
- Timers 0 and 1 against VDP2's H and V counts
- The DSP: every instruction, its DMA and its end interrupt

**Check.** `ss_scu_tb` extended to every register and interrupt source; `make scu_dma`:
directed programs of our own for each DMA mode and restriction, checking memory after
each transfer; `make scu_dsp_trace`: DSP programs, directed and
constrained-random, against `sw/tools/scu_dsp_ref.py`, written from the manual, register
for register after every instruction (one instruction a system clock; a DMA's cycles
are the bus's).

**Closes when** every interrupt source, DMA mode and timer setting in the manual has a
directed check that passes, and every DSP program matches the reference bit for bit.

**Plan and status.** [`SS_GATE4.md`](SS_GATE4.md), in seven steps. Done (2026-12-17):
step 1, the interrupt controller and the registers (`ss_scu_tb`); step 2, timers 0 and 1
(`ss_scu_timer_tb`); step 3, DMA in direct mode (`ss_scu_dma_tb`); step 4, indirect mode
and `make scu_dma` (`sw/cpu/scu.S` on the whole top); step 5, the DSP's reference model
and assembler (`make scu_dsp_ref`); step 6, the DSP in RTL (`make scu_dsp_trace`, and
the DSP step of `sw/cpu/scu.S`). The three unit benches run in `make verilator_all`.

<a id="gate-5"></a>

## Gate 5: VDP2 scroll planes

**Scope.** VDP2's display timing for 320/352 × 224/240 with the H/V counters and
HBlank/VBlank to the SCU; colour RAM modes 0-2; NBG0-NBG3 in cell and bitmap modes with
1- and 2-word pattern names and 4/8/16/24-bit colour; scroll and zoom; the VRAM
cycle-pattern registers deciding which fetches happen and when the CPU may use VRAM;
priority; the back screen; line scroll, ordinary colour calculation and colour offset
(the BIOS's picture uses them).

**Check.** `make vdp2_scenes`: the RTL's frames in every mode, compared pixel for pixel with
`sw/tools/vdp2_ref.py` rendering the same VRAM, colour RAM and registers. `make vdp2_frames`: the
same for four pictures that a program of our own (`sw/cpu/vdp2.S`) sets up on the whole console. With the user's
BIOS: `make bios_check` dumps VDP2's state at a fixed frame, and the RTL's frame must
equal `vdp2_ref.py`'s picture of that state.

**Closes when** every listed mode has a test frame that matches, and the BIOS frame
matches.

**Plan.** [`SS_GATE5.md`](SS_GATE5.md), in seven steps; its four decisions are confirmed (2026-12-19).

<a id="gate-6"></a>

## Gate 6: VDP1

**Scope.** The command table walk (jump, call, return, skip, end), system and user
clipping, local coordinates; normal, scaled and distorted sprites, polygons, polylines
and lines in every colour mode; Gouraud shading, replace, shadow, half-luminance,
half-transparency, mesh, end codes, pre-clipping; quads drawn as runs of lines as the
manual describes; framebuffer swap and erase modes, 8- and 16-bit framebuffers, the
draw-end interrupt; and VDP2's sprite layer (sprite data types, per-sprite priority and
colour calculation).

**Check.** `make vdp1_scenes`: the command walk, the erases, the drawing and the line fetch for
VDP2 against `sw/tools/vdp1_ref.py`. `make vdp2_scenes`: the sprite layer against `sw/tools/vdp2_ref.py`.
`make vdp1_frames` (to come): command lists of our own, the RTL's framebuffer
compared word for word with `sw/tools/vdp1_ref.py`; the sprite layer through
`vdp2_ref.py`. With the user's BIOS: its language screen, whose highlight is a VDP1 polygon,
compared with the references' picture of the dumped state.

**Closes when** every command and mode above has a matching test, the BIOS screen
matches, and fit checkpoint 2 is recorded in [SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints).

**Plan.** [`SS_GATE6.md`](SS_GATE6.md), in seven steps; its four decisions are confirmed (2026-12-20).
The rotated framebuffer, high-resolution display, shadows and the sprite window are left to Gate 8.

<a id="gate-7"></a>

## Gate 7: SCSP and the sound CPU

**Scope.** `mot_68000` running from sound RAM, started and stopped by SNDON/SNDOFF; the
32 slots (8/16-bit PCM, loops, envelope, LFO, FM through the slot ring, mix and pan); the
DSP's 128-step program and its ring buffer; timers A/B/C, interrupts to the 68000 and the
SCU, the SCSP's DMA.

**Check.** `make scsp_samples`: sound programs of our own, the RTL's output
compared sample for sample with `sw/tools/scsp_ref.py` over a fixed window; the DSP's
programs likewise. With the user's BIOS: its startup sound, the RTL's samples against
`scsp_ref.py` run on the dumped sound RAM and registers.

**Closes when** every slot, DSP and timer test matches sample for sample, and the BIOS
sound matches.

**Plan.** [`SS_GATE7.md`](SS_GATE7.md), in six steps; its two decisions are confirmed (2026-12-23).

<a id="gate-8"></a>

## Gate 8: VDP2 complete

**Scope.** RBG0 and RBG1 with rotation parameter and coefficient tables (per line and per
pixel) and the over-area modes; vertical cell scroll, mosaic, special priority and special
and extended colour calculation, blur, windows W0/W1 and the sprite window, the line colour
screen, shadow; high resolution (640/704), exclusive modes, interlace.

**Check.** `make vdp2_frames` with a test program for each feature, against
`vdp2_ref.py`.

**Closes when** every feature has a matching test frame, and fit checkpoint 3 is
recorded in [SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints).

**Plan.** [`SS_GATE8.md`](SS_GATE8.md), in seven steps; all of it passes in simulation and fit checkpoint 3
meets timing (2026-12-27), without the exclusive monitor modes. The board run is open.

<a id="gate-9"></a>

## Gate 9: SMPC peripherals and backup RAM

**Scope.** INTBACK with the standard pad on ports 1 and 2 (status and peripheral data,
continue and break); the reset button and NMI; the RTC through INTBACK; backup RAM kept
across power cycles (on the SD card); `zedboard_usb_pad` mapped to the Saturn pad, C and
Z included.

**Check.** `ss_smpc_tb` and `make ss_smpc` extended with INTBACK's peripheral data against
the SMPC manual's formats; on the board, a test program of our own shows each button and
the RTC, and a value written to backup RAM is read back after a power cycle.

**Closes when** each command's data matches the manual's format, and the board checks
pass.

**Plan.** [`SS_GATE9.md`](SS_GATE9.md), the pad part in three steps; its two decisions are confirmed (2026-12-23).
Backup RAM on the SD card passes in simulation (2026-12-27), its board run is open. The port pins are planned when a game
needs them.

<a id="gate-10"></a>

## Gate 10: CD block and discs from the SD card

**Scope.** `sw/ss_disc_image.py`, turning a CUE/BIN into a raw SD image with a TOC
header; the host interface (HIRQ and its mask, CR1-CR4, the data port, SCU DMA from it);
our own CD-block firmware (decision D2), on `mips32_1` in the FPGA (D4, 2026-12-24), for the
documented command set: status, hardware information, TOC, session, initialise, play, seek, subcode, buffers, partitions and
filters, sector data, the file-system commands, and the disc check answered as a genuine
disc; 1× and 2× sector pace; CD audio into the SCSP's EXTS input.

**Check.** `ss_cdblock_tb` extended to every command, with expectations from Sega's CD
block documentation; `make disc_check` (the board's `ss/Makefile`; the files, since step 6): a test disc of our own (a data track
and an audio track) on a modelled SD card, its sectors and audio compared byte for byte
and sample for sample with the image. With the user's BIOS: the disc boots and the BIOS
starts the slave; the BIOS's CD player plays an audio-only image made from a game disc's
CD-DA tracks (D5).

**Closes when** every command has a directed check, the test disc reads and plays
exactly, and the BIOS boots it.

**Plan.** [`SS_GATE10.md`](SS_GATE10.md), proposed 2026-12-27, in seven steps; 1-6 are done in simulation, and of 7 the disc check. The formats of the
commands are in [`SS_CD_COMMANDS.md`](SS_CD_COMMANDS.md) (its decision A).

<a id="gate-11"></a>

## Gate 11: Board image

**Scope.** The XC7K325T image with everything above: the DDR map, video out, sound at 44.1 kHz, the PmodSD, the USB pad, a status
read-out.

**Check.** `make bit` (timing met, no critical warnings; resources recorded in the
board README); on the board: the BIOS's logo and sound, its menu driven from the pad, and
the test disc booting from the SD card.

**Closes when** the board checks pass. The board image is then **Hardware Verified**.

<a id="gate-12"></a>

## Gate 12: Compatibility

**Scope.** The user's discs, listed in the README when the gate starts (the list is
fixed for the gate), and the cartridge port: 1 MB and 4 MB RAM carts in the DDR, and the
backup memory cart.

**Check.** On the board, each listed disc boots to its title screen and accepts the pad;
each cart type is detected by the BIOS and passes a test program of our own.

**Closes when** every listed disc and cart passes, each result recorded in the README's
compatibility table.

**State.** [`SS_GATE12.md`](SS_GATE12.md): the RAM cartridges and the choice of the console's area work in simulation (2027-01-01).

<a id="gate-13"></a>

## Gate 13: Timing accuracy

**Scope.** Bus contention between the two SH-2s, the SCU's DMA and the VDPs at cycle
level; VDP1's drawing time per command; the SH-2's cache-miss and on-chip module timing;
SCSP and 68000 timing.

**Check.** Timing programs of our own whose expected counts come from the manuals' timing
tables, run in simulation and, where a manual gives no figure, measured on the user's
console first (the measurement recorded in `SS_HARDWARE.md`); then the Gate 12 list again.

**Closes when** every timing program's count matches, and no disc on the Gate 12 list
fails for a timing reason.

**State.** [`SS_GATE13.md`](SS_GATE13.md): the SH-2's divider and cache purge have the manual's clocks (2027-01-01).
