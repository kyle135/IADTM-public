# Sega Saturn

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Board-independent Sega Saturn core (NTSC), top module `ss`: two SH-2s (the new
[`hit_sh2`](../../cpu/hit_sh2/README.md)), the SCU and its DSP, VDP1, VDP2, the SCSP with
[`mot_68000`](../../cpu/mot_68000/README.md) as its 68EC000, a high-level SMPC, and a CD
block reading discs from an SD card. Its memories leave `ss` on ports, so the board
chooses where they live; on the ZedBoard they are in the PS DDR.

**How it works:** [doc/SS_HARDWARE.md](doc/SS_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/SS_GATES.md](doc/SS_GATES.md) defines each gate in full.
**Scope:** [doc/SS_SCOPE.md](doc/SS_SCOPE.md) holds the block inventory, decisions,
memory plan, fit budget and risks.

## Status

| | |
| --- | --- |
| **Maturity** | Gates 1 and 2 done: the SH-2 runs the whole instruction set with the manual's cycle counts, and its on-chip modules and cache. Gate 3 has one item open. The ZedBoard runs both SH-2s on the C-bus with the memories in the PS DDR (the dual test, 2026-12-16), and the user's US BIOS starts on it (2026-12-17), with its picture (Gates 5 and 6), a USB controller as the pad (Gate 9) and its sound (Gate 7) |
| **Works** | `hit_sh2` (318 of 318 programs match the reference interpreter); master and slave on the C-bus; the SMPC's commands; the register files of the SCU, VDP1, VDP2 and SCSP with VDP2's display timing; the SCU's interrupt controller, registers, timers, DMA and DSP; VDP2's VRAM, colour RAM and scroll planes; VDP1's drawing and the sprite layer; the sound CPU and the SCSP (its DSP in simulation only, off by default); the pads through INTBACK; a no-disc CD block; the C-bus memories, sound RAM and VDP1 memory in the DDR |
| **Missing** | The rest of VDP2 (Gate 8: the exclusive monitor modes; its windows, shadows, special functions, mosaic, vertical cell scroll, extended colour calculation, RBG0 and RBG1, high resolution, interlace and VDP1's rotated framebuffer pass in simulation, not yet on a board), the port pins (Gate 9; backup RAM on the SD card passes in simulation, not yet on a board), and discs (Gate 10); the no-disc CD block checked against Sega's documents (Gate 3) |
| **Boards** | QMTECH XC7K325T ([`iadtm_fpga/xilinx/qmtech_xc7k325t/ss`](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/README.md)) since 2026-12-27, simulated so far; before it the ZedBoard ([record](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md)) |
| **Biggest risk** | The fit: the estimate is 63,800-84,800 LUTs against the XC7Z020's 53,200 (the CD block, 10,200-11,200 of them, waits for the XC7K325T's 203,800). The image with Gate 7 already takes 49,457 LUTs and 99.6% of the slices, and VDP2's VRAM takes 128 of its 140 block RAM tiles ([fit checkpoints](doc/SS_SCOPE.md#fit-checkpoints)) |
| **Open issues** | `FEAT-082` |

## Quick Start

Needs Verilator 5.052 and, for the SH-2 programs, the `sh-elf` toolchain
(`/NAS/tools/sh-elf`; `SH_CROSS=` points elsewhere). From this directory:

```bash
make sim                          # top_lint, sh2_trace, then the unit benches
make sh2_trace                    # hit_sh2 against sw/tools/sh2_ref.py (318 programs)
make ss_dual                      # master and slave on the C-bus, the slave started by the SMPC
make bios_check BIOS=<path>       # the user's BIOS on the whole top (read in place, never copied)
```

The board image builds and runs from
[`iadtm_fpga/xilinx/qmtech_xc7k325t/ss`](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/README.md).

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) and `ss_defs.svh` |
| `hvl/` | Unit benches, the SH-2 trace bench and monitor, the whole-top benches (`ss_tb`, `ss_dual_tb`, `ss_devregs_tb`, `ss_smpc_sys_tb`, `ss_bios_tb`) and an AXI DDR model |
| `sw/cpu/` | SH-2 test programs of our own (`*.S`, with `sh2_test.inc`), each checking its own answers |
| `sw/tools/` | `sh2_ref.py` (reference interpreter), `sh2_timing.py` (pipeline timing model), `sh2_random.py` (random programs), `run_sh2_trace.py`, `scu_dsp_ref.py` and `scu_dsp_asm.py` (the SCU DSP's reference model and assembler), `run_scu_dsp_trace.py`, ROM image tools |
| `syn/` | Out-of-context fit runs and the Gate 2 one-SH-2 ZedBoard smoke test |
| `doc/` | Hardware description, gates, scope, and the Gate 3 plan ([SS_GATE3.md](doc/SS_GATE3.md)) |

## Modules

| Module | Role |
| --- | --- |
| `ss` | Top level: the two SH-2s, the buses, every device, the memory ports |
| `hit_sh2` (`cpu/hit_sh2`) | SH-2 (SH7604) with its cache, INTC, DIVU, FRT, WDT, BSC and DMAC |
| `ss_cbus` | C-bus arbiter: the SCU's DMA, the master and the slave onto one device port |
| `ss_map` | SH-2 address decode, mirrors folded |
| `ss_scu`, `ss_scu_dsp` | SCU: the A- and B-bus bridge, interrupt controller, DMA and timers; its DSP (program and data RAMs, D0 DMA, end interrupt) |
| `ss_vdp1`, `ss_vdp2` | Sprite and polygon processor; background processor and video timing |
| `ss_vdp1_cmd`, `ss_vdp1_erase` | VDP1's walk through the command table; its framebuffer erase |
| `ss_vdp1_draw`, `ss_vdp1_line`, `ss_vdp1_plot` | VDP1's drawing: a command's corners and edges, the dots of a line, clipping and the framebuffer writes |
| `ss_vdp1_tex`, `ss_vdp1_pick` | VDP1's sprite patterns: cache, end codes and colours; which dot of the pattern each drawn one takes |
| `ss_vdp1_ramp` | VDP1's Gouraud shades, stepped down a quad's edges and along each line |
| `ss_vdp1_disp` | VDP1's framebuffer on display, fetched a line ahead into a line buffer for VDP2's sprite layer, or turned by VDP2's rotation parameters |
| `ss_vdp1_fbram` | A copy of VDP1's framebuffers in block RAM, for the rotated framebuffer |
| `ss_vdp1_mem`, `ss_v1_axi` | VDP1's memory port, shared by its parts and the CPU; its AXI3 master onto the DDR |
| `ss_vdp2_scroll` | VDP2's picture: the scroll planes' fetch by the VRAM cycle patterns, the sprite layer, priority, colours |
| `ss_vdp2_rot` | VDP2's rotated planes RBG0 and RBG1, before each line: the rotation parameter tables and the line's products |
| `ss_vdp2_rdot` | One rotated plane's dots: coefficient, coordinates, pattern name, character |
| `ss_vdp2_pkg` | What VDP2's planes share: a plane's settings, a pattern name's fields, a dot |
| `ss_vdp2_mem` | VDP2's VRAM and colour RAM in block RAM, with the CPU's access slots |
| `ss_scsp` | Sound: the SCSP and `mot_68000` as the 68EC000 |
| `ss_smpc` | System manager at the level of its command interface (decision D3) |
| `ss_cdblock` | CD block host interface; our firmware on the board's `ss_qk7_cdcpu` answers the commands (`FIRMWARE = 1`, since Gate 10 step 5), else a drive without a disc in RTL |
| `ss_regfile` | A device's register area as memory, for the devices not yet built |
| `ss_b16` | A 32-bit B-bus cycle onto a 16-bit memory (sound RAM) |
| `ss_ddr`, `ss_ddr_arb` | The C-bus memories in an external DDR over one AXI3 port (and sound RAM, for a board without `ss_smem_axi`) |
| `ss_backup` | Backup RAM: 32 KB in block RAM on the C-bus memory port, with a second port for the board to keep it on the SD card (Gate 9) |
| `ss_smem_axi` | Sound RAM in an external DDR over an AXI3 port of its own, behind an 8 KB two-way cache (the ZedBoard's S_AXI_HP2, Gate 7 step 6) |

## Memory Map and Clocking

| SH-2 address | Function |
| --- | --- |
| `0x0000_0000` | BIOS ROM (512 KB) |
| `0x0010_0000` | SMPC registers |
| `0x0018_0000` | Backup RAM (32 KB, odd bytes) |
| `0x0020_0000` | WRAM-L (1 MB) |
| `0x0100_0000` / `0x0180_0000` | MINIT / SINIT |
| `0x0200_0000`-`0x04FF_FFFF` | A-bus CS0/CS1: cartridge |
| `0x0580_0000` | A-bus CS2: CD block |
| `0x05A0_0000` / `0x05B0_0000` | Sound RAM / SCSP registers |
| `0x05C0_0000` / `0x05C8_0000` / `0x05D0_0000` | VDP1 VRAM / framebuffer / registers |
| `0x05E0_0000` / `0x05F0_0000` / `0x05F8_0000` | VDP2 VRAM / colour RAM / registers |
| `0x05FE_0000` | SCU registers |
| `0x0600_0000` | WRAM-H (1 MB) |

The full map, with the cache-through, purge and array areas, is in
[SS_SCOPE.md](doc/SS_SCOPE.md#sh-2-address-map-master-and-slave-cached-area); it follows
Sega's SCU manual, with no mirrors (Gate 0). The system clock is 26.8465 MHz in the
320-wide modes and 28.6364 MHz in the 352-wide modes (the SMPC's CKCHG320/352 switch
them); the SCSP runs at 22.5792 MHz and the 68EC000 at half that. In the core, one fabric
clock of at least twice the SH-2 clock drives everything, with clock enables marking each
part's clocks (decision D7).

## Verification

| Command | What it checks |
| --- | --- |
| `make top_lint` | Verilator `-Wall` over the whole design |
| `make sh2_trace`, `make sh2_trace_ce` | `hit_sh2` against `sh2_ref.py`, trace for trace (318 programs; the second with idle clocks between `i_ce` pulses) |
| `make sh2_timing` | The same programs' cycle counts against `sh2_timing.py` |
| `make verilator_all` | Unit benches: `ss_map_tb` (235,513 addresses), `ss_cbus_tb`, `ss_tb`, `ss_smpc_tb`, `ss_cdblock_tb`, `ss_ddr_tb`, `ss_ddr_arb_tb`, `ss_smem_axi_tb`, `ss_backup_tb`, `ss_b16_tb`, `ss_scu_tb`, `ss_scu_timer_tb`, `ss_scu_dma_tb`, `ss_vdp2_mem_tb` |
| `make ss_dual`, `make ss_smpc`, `make ss_devregs` | Gate 3 programs on the whole top |
| `make scu_dma` | Gate 4: the SCU's DMA from the master (`sw/cpu/scu.S`) on the whole top |
| `make scu_dsp_ref` | Gate 4: the SCU DSP's reference model and assembler (`sw/tools/scu_dsp_ref.py`, `scu_dsp_asm.py`) against the manual's samples and directed checks |
| `make scu_dsp_trace` | Gate 4: the SCU DSP in RTL (`hvl/ss_scu_dsp_tb.sv`) against `scu_dsp_ref.py`, directed and random programs, after every instruction, twice (with and without idle clocks and wait states) |
| `make vdp2_ref` | Gate 5: VDP2's reference model (`sw/tools/vdp2_ref.py`) against pictures worked out by hand from the manual |
| `make vdp1_ref` | Gate 6: VDP1's reference model (`sw/tools/vdp1_ref.py`) against the manual's figures and command lists worked out by hand |
| `make vdp1_scenes` | Gate 6: `ss_vdp1` on its DDR port (`hvl/ss_vdp1_tb.sv`): 300 random command tables, 60 erases and 149 drawings against `vdp1_ref.py`, and the frame control, at three memory speeds |
| `make disc_test` | Gate 10 step 1: `sw/tools/ss_disc_image.py` (a CUE/BIN into an image for the SD card) on our own generated test disc and hand-made CUE sheets, 519 checks; `DISC_REAL=<images>` adds real discs' sectors |
| `make cdblock_test` | Gate 10 step 3: the CD block's logic in C (`sw/cdblock/cdb.c`) on the host against our model `sw/tools/cdb_ref.py`, called directly and through CR1-CR4: 508 checks by hand and 2,000 random command sequences, file commands included (`CDB_RUNS=`, `CDB_SEED=`) |
| `make vdp2_scenes` | Gate 5: whole frames of `ss_vdp2` (`hvl/ss_vdp2_tb.sv`) against `vdp2_ref.py`, dot for dot: 1,101 hand-made and 120 random states; `VDP2_STATE=<file>` adds a saved one |
| `make vdp2_frames` | Gate 5: four pictures that `sw/cpu/vdp2.S` sets up on the whole top, against `vdp2_ref.py` |
| `make vdp2b_frames` | Gate 8: six more pictures (`sw/cpu/vdp2b.S`): windows and mosaic, special functions and cell scroll, RBG0, RBG0 with RBG1, 640 dots interlaced, 704 dots |
| `make vdp1_frames` | Gate 6: four pictures that VDP1 draws for `sw/cpu/vdp1.S` on the whole top, against `vdp1_ref.py` and `vdp2_ref.py` |
| `make vdp1b_frames` | Gate 8: four more pictures (`sw/cpu/vdp1b.S`): shadows, the rotated framebuffer in 16 and 8 bits, 704 dots |
| `make snd_cpu` | Gate 7: the 68000 runs its own test from sound RAM (`sw/snd/snd_test.s`), loaded and started by the master (`sw/cpu/snd.S`), SNDOFF and SNDON again, sound RAM at once and with latency |
| `make scsp_samples` | Gate 7 steps 3-5: the 32 slots, the LFO, FM, noise, the mixer and the DSP (our test programs from `sw/tools/scsp_dsp_prog.py`) played by `sw/snd/snd_pcm.s`, every output sample against our model `sw/tools/scsp_ref.py`, and the DSP's sound RAM reads, writes and buffers; sound RAM at once, with latency, and as on the ZedBoard (through `ss_smem_axi` to a DDR model at the board's latency, a sample every 1,298 clocks; every read checked) |
| `make scsp_tone` | Gate 7 step 6: the board's test tones (`sw/snd/snd_tone.s`) as on the ZedBoard: the scale's eight notes, every sample against our model and each note's pitch (`sw/tools/scsp_tone_check.py`) |
| `make snd_irq` | Gate 7 step 2: the SCSP's timers (each request timed by the bench), interrupts to the 68000 and the SCU, and DMA both ways and with GA, from `sw/snd/snd_irq.s` and `sw/cpu/snd_irq.S`, sound RAM at once and with latency |
| `make bios_check BIOS=<path>` | The user's BIOS on the whole top, to its menu loop; then its picture after V-blank 200 (`SS_BIOS_VB`) against `vdp2_ref.py`, and VDP1's framebuffer for it as drawn by `vdp1_ref.py` from the BIOS's writes |
| `make sh2_fit`, `make sh2_pair_fit` | One and two `hit_sh2` in Vivado, out of context, on the XC7Z020 |
| `make sh2_board_sim`, `make sh2_board_bit`, `make sh2_board_program` | The Gate 2 smoke test: one `hit_sh2` on the ZedBoard |

Every check is judged by Sega's and Hitachi's manuals and our own reference models and
programs; see [what counts as evidence](doc/SS_GATES.md#evidence).

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| QMTECH XC7K325T | [`iadtm_fpga/xilinx/qmtech_xc7k325t/ss`](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/README.md) | Simulation Verified (moved here 2026-12-27): the whole image, the SD card, the memory port and DVI included; not run on the board yet |
| ZedBoard, until 2026-12-27 | [its record](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md) | Hardware Verified for Gate 3's dual test (2026-12-16); the US BIOS starts on it (2026-12-17) and shows its language screen on the VGA port (2026-12-20). USB controllers are the pads (2026-12-23), and the test tones and the BIOS's sounds play on the line out (2026-12-26). No disc yet |

## Gates

Full definitions, checks and exit criteria: [doc/SS_GATES.md](doc/SS_GATES.md).

| Gate | Scope | Status |
| --- | --- | --- |
| 0 | Structure and toolchain | Closed |
| 1 | SH-2 instruction set | Done (2026-12-13) |
| 2 | SH-2 on-chip modules and cache | Done (2026-12-14) |
| 3 | Two CPUs, the memories, and the BIOS start | One item open: the no-disc CD block from Sega's documents |
| 4 | SCU: interrupts, DMA, timers, DSP | Steps 1-6 of 7 done ([SS_GATE4.md](doc/SS_GATE4.md)); step 7's ZedBoard checks pass, its console probe is deferred (the user's Saturn does not power on) |
| 5 | VDP2 scroll planes | The checks of all 7 steps pass ([SS_GATE5.md](doc/SS_GATE5.md)) |
| 6 | VDP1 and the sprite layer | Steps 1 to 7 of 7: the reference model; registers, frames and the command walk; lines and polygons; sprites; colour calculation; VDP2's sprite layer, in simulation; step 7: the whole console, in simulation and on the ZedBoard (2026-12-22): VDP1's four test pictures and the US BIOS's language screen with VDP1's highlight have the models' CRC-32s ([SS_GATE6.md](doc/SS_GATE6.md)) |
| 7 | SCSP and the sound CPU | All 6 steps are built ([SS_GATE7.md](doc/SS_GATE7.md)). In simulation every sample, the DSP's included, equals our model's. The board image meets timing (2026-12-25) at 93% of the LUTs and 99.6% of the slices, and on the ZedBoard (2026-12-26) the user heard the test tones, the US BIOS's menu sounds and its start-up chime. Left: the DSP on the board (off by default, since its instruction layout is ours) and the BIOS sound compared with our model sample for sample |
| 8 | VDP2 complete | Not started |
| 9 | SMPC peripherals and backup RAM | The pad part, ahead of Gates 7 and 8: steps 1 and 2 of 3 pass in simulation (INTBACK's peripheral data; the BIOS's language screen moved by a pad), and step 3 on the ZedBoard: all 13 buttons from a USB controller, and the US BIOS started from the pad, 2026-12-23 ([SS_GATE9.md](doc/SS_GATE9.md)); backup RAM and the port pins later |
| 10 | CD block and discs from the SD card | Steps 1-6 of 7 pass in simulation, on the XC7K325T board's image (D4): disc images, the sector buffer, the CD block's firmware on `mips32_1` and the console's commands to it, those for files included; next is the disc check, with the BIOS ([SS_GATE10.md](doc/SS_GATE10.md)) |
| 11 | Board image | Not started |
| 12 | Compatibility | Not started |
| 13 | Timing accuracy | Not started |

## References

- [`doc/SS_HARDWARE.md`](doc/SS_HARDWARE.md): how the RTL works
- [`doc/SS_GATES.md`](doc/SS_GATES.md): gate definitions
- [`doc/SS_SCOPE.md`](doc/SS_SCOPE.md): scope, decisions, memory plan, fit budget, risks
- [`doc/SS_GATE3.md`](doc/SS_GATE3.md): the Gate 3 plan and record
- Sega's Saturn manuals: SCU, VDP1, VDP2, SCSP, SMPC, the CD block's host interface
- Hitachi's SH7604 hardware manual and SH-1/SH-2 programming manual
- [Console status](../CATEGORY.md#console-status)
