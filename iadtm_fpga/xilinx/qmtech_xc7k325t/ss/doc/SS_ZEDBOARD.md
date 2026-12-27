# Sega Saturn on the ZedBoard

> **A record, not instructions.** The Saturn moved to the
> [QMTECH XC7K325T board](../README.md) on 2026-12-27, and its ZedBoard build was removed. This is
> its ZedBoard README as it stood then: what was built, measured and tested there. The last commit
> that builds it is `7d7967b1`: check that out in a separate clone and run `make bit` in
> `iadtm_fpga/xilinx/zedboard_xc7z020/ss` there. Files
> named here without a link are in that commit.

The [Saturn core](../../../../../iadtm_ip/units/consoles/ss/README.md) on the ZedBoard, from its Gate 3 step 4
([SS_GATE3.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE3.md)). The ZedBoard is the Saturn's board up to
Gate 9 (decision D1); the discs come on the [XC7K325T](../../README.md) (D4). The C-bus memories (BIOS, WRAM-L, WRAM-H, backup RAM) are in the Zynq PS's DDR, reached through S_AXI_HP0; the
processing system is used for nothing but its DDR. Both SH-2s, the SCU, SMPC, VDP1, VDP2, SCSP (its registers and the
68000) and the CD block's register face run; there is no picture, sound, pad or disc yet (Gates 5-10).
Since then: the picture (Gates 5-6) and the pads (Gate 9: USB controllers in JC; on the board 2026-12-23).

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-16): the dual test passes on the ZedBoard with the caches on and off (`make read`: SDONE 2, both status words right, no DDR error, `i_ce_sys` at 26.85 MHz). On 2026-12-17, with sound RAM and VDP1 memory in the DDR, the dual test passed again, and the US BIOS 1.01a (`make program SS_BIOS=...`) ran past the point the simulation reaches: the master is in the BIOS's per-frame loop in WRAM-H (H'0604_0068, waiting on a V-blank count at H'0602_0240 that goes up by 60 a second), with no DDR error, and sound RAM holds the 68000 driver the BIOS loads. There is no picture yet. On 2026-12-19, with Gate 4's whole SCU, `scu.S` (`SS_TEST=scu`: DMA, timers, the DSP) and the dual test pass, and the US BIOS runs to the same frame loop (59.8 V-blanks a second, no DDR error). Later that day, with VDP2's memories and scroll planes (Gate 5 steps 2-4), all of these passed again, and so did `devregs.S` (`SS_TEST=devregs`), which reads VDP2's memories back; VDP2's picture was not connected to the VGA port then. That evening, with the VGA output: the four pictures of `SS_TEST=vdp2` and the US BIOS's language screen have the reference model's CRC-32s, and the dual test and `scu.S` pass; on 2026-12-20, after 11.5 hours of the BIOS (2.5 million frames, the same CRC-32, no DDR error), webcam photos show the language screen steady and complete on the VGA monitor. On 2026-12-22, with Gate 6's VDP1: the four pictures of `SS_TEST=vdp1` have the models' CRC-32s, the dual test (caches on and off) and `scu.S` pass, and the US BIOS's language screen, now with VDP1's pulsing highlight, cycles through 25 frames every 96, three of them checked against the models ([SS_GATE6.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE6.md#step-7-the-whole-console-and-the-board)); no DDR error. On 2026-12-25, with Gate 7 step 6 (the SCSP and the 68000 playing, sound RAM on HP2, the codec), the image meets timing, and on 2026-12-26 on the board the user heard the test tones (`SS_TEST=tone`: the scale, A4 panned centre, right, left, the chord) and the US BIOS's menu sounds with each button press (the BIOS's driver runs on the 68000 from sound RAM in the DDR), and after a power-cycle the BIOS's start-up chime. Timing met. `make sim_check` runs `ss_zed_core` in Verilator with the modelled DDR: the dual test (`sw/cpu/dual.S`: both SH-2s, SSHON, MINIT and SINIT, the caches on) passes from the DDR in both clock modes and with DDR jitter, and each clock enable keeps its rate. `make bit` writes the bitstream |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program`; sh-elf GCC for the test program |
| Top level | `hdl/ss_zedboard_top.sv` (MMCM, PS7, LEDs, EMIO) around `hdl/ss_zed_core.sv` (`ss`, `ss_ddr_arb`, `ss_ddr`, the clock enables) and the shared [`../hdl/zedboard_ps7_hp0.sv`](../../../zedboard_xc7z020/hdl/zedboard_ps7_hp0.sv) |
| Constraints | `syn/ss_zedboard.xdc`: two-clock paths inside each SH-2 (D7) |
| Clocks | One MMCM, VCO 100 MHz x 11.375 = 1,137.5 MHz, / 19.875 = 57.2327 MHz, the only fabric clock. Clock enables from phase accumulators: the system clock every other clock in the 352 mode (28.616 MHz for 28.6364) and at 26.8465 MHz in the 320 mode, never on two clocks in a row; the dot clock every fourth of those; the SCSP at 22.5792 MHz, the 68000 at half that, the SMPC at 4 MHz |
| Resources | 49,457 LUTs (93 %), 19,458 registers (18 %), 135.5 of 140 block RAM tiles (97 %), 26 DSP slices, 13,246 of 13,300 slices (99.6 %) (2026-12-25, with Gate 7 step 6: the SCSP, the 68000, `ss_smem_axi` and the codec). Before Gate 7: 29,187 LUTs (55 %), 11,264 registers (11 %), 131 of 140 block RAM tiles (94 %), 13 DSP slices, 71 % of the slices (2026-12-19, with Gate 5 step 5 and the VGA output). Before those: 28,021 LUTs (53 %), 10,643 registers (10 %), 130.5 of 140 block RAM tiles (93 %), 13 DSP slices, 67 % of the slices (2026-12-19, with VDP2's memories and scroll planes). With its memories alone: 26,787 LUTs, 9,552 registers. Before them: 26,595 LUTs (50 %), 9,090 registers (9 %), 1.5 block RAM tiles, 12 DSP slices, 65 % of the slices (2026-12-19, with Gate 4's whole SCU). Before Gate 4: 22,749 LUTs (43 %), 7,998 registers (8 %), 2 block RAM tiles (2026-12-16, with sound RAM and VDP1 in the DDR) |
| Timing | Met at 57.23 MHz (2026-12-25, with Gate 7 step 6): setup slack +0.183 ns, hold +0.024 ns. Getting there: the first build didn't place; then -11.7 ns (an SH-2 to `ss_smem_axi`'s tags in one clock: its request is now registered), -4.0 ns (the slot engine's phase step: now over two of its steps) and -4.1 ns (the SH-2s into that register: a two-clock path, added to the XDC's device list) ([SS_GATE7.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE7.md#step-6-the-board)). Before: met at 57.23 MHz (2026-12-21, with Gate 6's VDP1 and the SW6 scanlines): setup slack +0.239 ns, hold +0.024 ns; 33,837 LUTs, 133 of 140 block RAM tiles. The first build missed by 7.8 ns, the CPU's access to VDP1's memory in one clock through the C-bus, VDP1's arbiter and `ss_v1_axi`; `ss_vdp1` now registers it ([SS_GATE6.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE6.md#step-7-the-whole-console-and-the-board)). Before: met at 57.23 MHz (2026-12-19, with Gate 5 step 5 and the VGA output, built with `mot_68000` rev 1.39): setup slack +0.991 ns, hold +0.046 ns; worst path from the slave SH-2 into `ss_cbus`. Before those (with VDP2's memories and scroll planes): setup slack +0.662 ns, hold +0.026 ns; worst path from the SCU DSP's address to `ss_ddr`'s read data. With VDP2's memories alone: +0.371 / +0.033 ns. Before them (with Gate 4's whole SCU): setup slack +0.369 ns, hold +0.056 ns. Worst path, in a build a netlist change earlier (+0.288 ns): inside the slave SH-2 (two clocks); then the SCU DMA's request to `ss_ddr` (one clock, +0.36 ns). The SH-2s' resets now have two clocks to the devices, as `ss_cbus` takes the bus away first ([what changed](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE4.md#step-7-the-board)). Before Gate 4 (2026-12-16, with sound RAM and VDP1 in the DDR and the vector fetch registered): setup slack +0.162 ns, hold +0.036 ns (before them +0.052 / +0.032), with the flow's harder directives (`XILINX_IMPL_EXPLORE=1`; the router alone ends just short, the post-route optimisation closes it). The margin is thin. Worst path: the master's reset staging into `ss_cbus`'s line-fill count (one clock). Two-clock paths (D7, amended): inside each SH-2; into the SH-2s from the registers that stage their inputs on `i_ce_sys` (`ss_cbus`'s answer, the resets, NMI, FTI, IRL, the vector); and from the SH-2s to the devices, `ss_ddr_arb`, `ss_ddr` and `ss_cbus`'s read data (the grant is registered, so a device acts two clocks after an SH-2's outputs change). Getting there: -15.264 ns (the XDC's `foreach` was not accepted, so no two-clock paths), -8.624 (the SMPC's SYSRES straight into the SH-2s), -6.918 (a cell search that matched nothing), -1.910 (`o_req` taking the SH-2's request directly), -1.172 (`hit_sh2`'s MAC, now accumulating a clock later), then met |

## Build and run

```sh
make bit                       # Synthesis, place and route, bitstream (only if timing is met)
make program                   # ps7_init, the dual test into the DDR as the BIOS, the bitstream: xsdb over J17 ("PROG")
make program SS_BIOS=<bios>    # The same with a BIOS image (512 KB, as dumped)
make read                      # The PCs, the status, i_ce_sys's rate, the dual test's result
make sim                       # Verilator: ss_zed_core with a modelled DDR running the dual test
make sim_check                 # sim, then in the 352 mode, with DDR jitter, and the probe's and the VGA doubler's benches
make vga_sim                   # The VGA line doubler's bench alone
make sim SS_TEST=pad           # pad.S with two modelled USB controllers (Saturn Gate 9)
make program SS_TEST=pad       # pad.S as the BIOS: a box for each button of each pad on the VGA port
make read SS_TEST=pad          # The two pads' INTBACK bytes and the buttons held, by name
```

`make program` runs the shared [`../tcl/ps7_program.tcl`](../../../zedboard_xc7z020/tcl/ps7_program.tcl) with xsdb and the ZedBoard
`ps7_init.tcl` that Vivado ships: it sets up the PS and its DDR, writes the images into the DDR with the Cortex-A9
stopped, then loads the bitstream and releases the PL. Run it again after each power cycle. The boot-mode jumpers
should select JTAG, or the ZedBoard's own SD slot should hold no bootable card.

Without `SS_BIOS` the "BIOS" is the dual test, and WRAM-H starts with its CFG word set (`SS_CACHE=1`, the caches on;
`SS_CACHE=0` off). BIOS images are never stored in the repository.

### The DDR

| Address | Size | Holds |
| --- | --- | --- |
| H'0200_0000 | 512 KB | BIOS (writes dropped) |
| H'0210_0000 | 1 MB | WRAM-L |
| H'0220_0000 | 1 MB | WRAM-H; the dual test's result words at H'0220_0114 (SDONE, STAT_M, STAT_S) |
| H'0230_0000 | 64 KB | Backup RAM (odd bytes) |
| H'0240_0000 | 512 KB | Sound RAM (on S_AXI_HP2 since Gate 7 step 6) |
| H'0250_0000 | 1 MB | VDP1: VRAM (512 KB), then framebuffers 0 and 1 (256 KB each) |

Each byte keeps its Saturn address (big-endian), so a dump loads as it is; the A9 sees the longwords byte-swapped.
`ss_ddr` (one AXI transaction at a time, S_AXI_HP0) has the C-bus memories (through `ss_ddr_arb`). VDP1 has S_AXI_HP1
to itself through `ss_v1_axi` (Gate 6 step 2; on the board since Gate 6 step 7, 2026-12-22), and sound RAM has S_AXI_HP2
through `ss_smem_axi` and its 8 KB cache (Gate 7 step 6: the slots, the 68000 and the DSP need about 1.5 million
accesses a second, too many at the DDR's 14 to 27 clocks each; see
[SS_HARDWARE.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_HARDWARE.md#ss_smem_axi-sound-ram-on-the-zedboard)).

### Sound

The SCSP plays through the ADAU1761 codec, on the line out and headphone jacks, at 44.093 kHz: the SCSP's sample is
exactly 1,298 fabric clocks, the codec's frame, so no sample is dropped or repeated (`adau1761_out` on the fabric clock;
MCLK is half of it, 28.62 MHz, and the codec's PLL makes its 1024 x fs from that). With **SW5 up**, BTNU and BTND set
the volume, 3 dB a step (`zedboard_volume`, as on the other consoles), and the LEDs show it as a bar. The DSP is off
(Gate 7 decision 1). On the board (2026-12-26) the test tones, the US BIOS's menu sounds and its start-up chime play.

```sh
make program SS_TEST=tone      # Test tones: a C major scale, A4 in the middle, right, left, a chord; round and round
make sim SS_TEST=tone          # The same image in the simulated board core: a tone at the codec's input (zed_tone)
```

### What the board shows

| LED | Meaning |
| --- | --- |
| LD0 | The DDR answered with an error or not at all (sticky) |
| LD1 | The PS has released the fabric and the MMCM has locked |
| LD2 | The master SH-2 has left the reset vector (PC past the first 1 KB) |
| LD3 | The slave SH-2 has run (its PC has changed) |
| LD4 | 352-dot mode (CKCHG352) |
| LD5 | The codec is set up (it answered every write) |
| LD6 | A USB controller in JC is ready (Gate 9) |
| LD7 | Blinks: the clock runs |

The VGA port shows VDP2's picture, each line twice ([`hdl/ss_vga_doubler.sv`](../hdl/ss_vga_doubler.sv)): 31.45 kHz,
about 60 Hz, 4 bits a colour. The frames that go into the doubler are right on the board by their CRC-32s, and the monitor
shows the US BIOS's language screen (webcam photos, 2026-12-20).

SW6 up darkens the second showing of each line for an interlaced look
([`zedboard_scanlines`](../../../zedboard_xc7z020/hdl/zedboard_scanlines.sv), as on every ZedBoard console), and BTNU / BTND step the amount up
and down (16 levels, none to black, level 8 (47% brightness) after configuration), with the LEDs as a bar instead of the
table above. Added 2026-12-21: simulated only, no bitstream built with it yet.

`make read` also prints the number and the CRC-32 of VDP2's last whole frame (its R, G, B bytes, 8 bits a colour).
After `make program SS_TEST=vdp2`, `make read SS_TEST=vdp2` compares the test's four pictures with the
reference model's.

BTNC is the console's reset button. `make read` ([`sw/ss_read.tcl`](../sw/ss_read.tcl)) reads the PCs and the status
through the PS GPIO's EMIO pins, and the dual test's words from the DDR.

### The pads

Two USB controllers, through the iCESugar USB host Pmod in JC, as on the other ZedBoard consoles
([`zedboard_usb_pad`](../../../zedboard_xc7z020/hdl/zedboard_usb_pad.sv)), are the Saturn's standard pads on ports 1 and 2. A single
controller is player 1 in either socket; with two, the top socket is player 1. The SNES-style layout maps the Saturn's six face buttons as the Mega Drive versions do
([SS_GATE9.md](../../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE9.md#decisions), decision 1):

| USB controller | Saturn |
| --- | --- |
| D-pad, Start | D-pad, Start |
| Y, B, A | A, B, C |
| L, X, R | X, Y, Z |
| Select held with L / R | L / R |

`pad.S` (`SS_TEST=pad`) sends INTBACK every frame and draws a row of boxes for each port (white = held, grey = not;
the last box is green while a pad is there); `make read SS_TEST=pad` prints the bytes and names the buttons held.

## The HP0 latency probe

A separate bitstream measures the DDR's latency through HP0 at the Saturn's clock, so that the simulation's DDR model
([`ss_axi_ddr_model.sv`](../../../../../iadtm_ip/units/consoles/ss/hvl/ss_axi_ddr_model.sv)) can use the board's numbers.

```sh
make probe_bit                 # hdl/ss_hp0_zedboard.sv with hdl/ss_hp0_probe.sv
make probe_program             # ps7_init and the bitstream
make probe_read [PROBE_RUNS=10] # Runs it and prints each latency's min, max and mean (sw/ss_hp0_probe.tcl)
make probe_bit PROBE_HP=1      # The same on S_AXI_HP1, VDP1's port (and probe_program, probe_read)
make probe_sim                 # Its bench on the DDR model (also in sim_check)
```

Its results go into `SS_DDR_RLAT` (`rd1`), `SS_DDR_RGAP` (`gap`) and `SS_DDR_WLAT` (`wr`), here and in the core's
Makefile. Measured on the board on 2026-12-16 (20 runs of 256 transactions each, no errors), in fabric clocks:

| Latency | Min | Max | Mean | Set to |
| --- | --- | --- | --- | --- |
| `rd1`: a read's address handshake to its beat | 13 | 27 | 14.15 (247 ns) | `SS_DDR_RLAT` 14 |
| `rd2`: a burst's address handshake to its first beat | 13 | 27 | 14.03 | |
| `gap`: a burst's first beat to its second | 0 | 0 | 0 | `SS_DDR_RGAP` 1 |
| `wr`: a write's later handshake to its response | 8 | 8 | 8 (140 ns) | `SS_DDR_WLAT` 8 |
| `arw`, `aww`: VALID to the address handshake | 0 | 0 | 0 | |

**S_AXI_HP1**, VDP1's port, measured the same way on 2026-12-20 (two readings of 20 runs, no errors, HP0 idle), gave the
same numbers in every row.

The DDR sends a burst's beats on consecutive clocks; the model's fastest is one clock apart (RGAP 1), one
clock slower per line fill. The rare 27-clock reads (refresh, presumably) are covered by a run at
`SS_DDR_RLAT=27 SS_DDR_JITTER=4`, which passes (26,040 clocks against 22,044 at 14).

## Files

| Path | Purpose |
| --- | --- |
| `hdl/ss_zed_core.sv` | `ss`, `ss_ddr_arb`, `ss_ddr`, `ss_smem_axi` and the clock enables |
| `hdl/ss_zedboard_top.sv` | MMCM, PS7, LEDs, BTNC, VGA, the codec and SW5 volume, EMIO read-back |
| [`hdl/ss_vga_doubler.sv`](../hdl/ss_vga_doubler.sv), [`hvl/ss_vga_doubler_tb.sv`](../hvl/ss_vga_doubler_tb.sv) | The VGA line doubler and its bench |
| `hdl/ss_zedboard_ps7.sv` | The PS7 with HP0, HP1, HP2 and the EMIO GPIO |
| [`hdl/ss_hp0_probe.sv`](../hdl/ss_hp0_probe.sv), `hdl/ss_hp0_zedboard.sv` | The HP0 latency probe and its top |
| `hvl/ss_zed_core_tb.sv` | The core with the modelled DDR: the dual test, the pads (`+TEST=pad`), the AXI protocol (HP0 and HP2), the clock enables' rates |
| [`hvl/ss_hp0_probe_tb.sv`](../hvl/ss_hp0_probe_tb.sv) | The probe on the DDR model |
| `syn/ss_zedboard.xdc`, `syn/ss_hp0_zedboard.xdc` | Constraints |
| [`sw/ss_read.tcl`](../sw/ss_read.tcl), `sw/ss_hp0_probe.tcl` | xsdb read-back |
| [`../../../../iadtm_ip/units/consoles/ss/sw/cpu/pad.S`](../../../../../iadtm_ip/units/consoles/ss/sw/cpu/pad.S) | The pad test program (Gate 9 step 3) |
