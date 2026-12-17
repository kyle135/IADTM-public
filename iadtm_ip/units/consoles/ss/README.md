# Sega Saturn (SS)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Sega Saturn core, top module `ss`, NTSC: two SH-2s (new `hit_sh2`), the SCU and its DSP,
VDP1, VDP2, the SCSP with [`mot_68000`](../../cpu/mot_68000/README.md) as its 68EC000, a
high-level SMPC, and a CD block reading the disc from an SD card. Target: the ZedBoard,
with the memories in the PS DDR, as the PS1 and TurboDuo do.

**How it works:** [doc/SS_HARDWARE.md](doc/SS_HARDWARE.md) describes the RTL block by
block. **Scope and gates:** [doc/SS_GATES.md](doc/SS_GATES.md) holds the block inventory,
what is reused, the memory plan, the fit budget, the risks, the decisions and each gate.

## Quick Start

Needs Verilator 5.052. From this directory:

```bash
make sim            # top_lint, sh2_trace, then the three benches
make top_lint       # Verilator -Wall over the whole design
make ss_dual        # Gate 3: master and slave SH-2 on the C-bus, the slave started by the SMPC
make ss_smpc        # Gate 3: the SMPC's commands from the master, on the whole top
make ss_devregs     # Gate 3: the device registers and the CD block from the master, on the whole top
make bios_check BIOS=<path>  # Gate 3: the user's BIOS on the whole top (read in place, never copied)
make sh2_trace      # Gates 1-2: hit_sh2 against sw/tools/sh2_ref.py (318 programs)
make sh2_trace_ce   # Gate 2: the same with idle clocks between the SH-2's i_ce pulses
make sh2_timing     # Gate 1: the same programs' cycle counts against the pipeline model
make sh2_yaul       # Gate 1: a Yaul-built C program (needs libyaul: sw/yaul/README.md)
make sh2_fit        # Gate 1: hit_sh2 alone in Vivado, out of context, on the XC7Z020
make sh2_pair_fit   # Gate 2: master and slave hit_sh2, fit checkpoint 1
make sh2_board_sim  # Gate 2: the ZedBoard smoke test's system, one round in Verilator
make sh2_board_bit  # Gate 2: its bitstream (Vivado; written only if timing is met)
make sh2_board_program  # Gate 2: load it over JTAG (LED meanings: syn/ss_sh2_zedboard.sv)
make verilator_all  # ss_map_tb, ss_cbus_tb, ss_tb
```

SH-2 programs build with `/NAS/tools/sh-elf/bin/sh-elf-gcc -m2` (`sh2_trace` needs it
for its directed programs; `SH_CROSS=` points elsewhere).

## Status

| | |
| --- | --- |
| **Maturity** | Gate 1 done (2026-12-13): the SH-2 core executes the whole instruction set with the manual's cycle counts, and runs a Yaul-built program. Gate 2 done (2026-12-14): the interrupt controller, division unit, FRT, WDT, BSC registers, stubs, cache and DMAC; fit checkpoint 1 (two SH-2s: 21,591 LUTs); a ZedBoard smoke test (one SH-2 at 57.23 MHz passes eight directed programs, 2026-12-14). Gate 3 in progress ([plan](doc/SS_GATE3.md)): step 1 done, the master and slave share the C-bus and the SMPC starts and stops the slave (`make ss_dual`); step 2 done, the SMPC's commands, RTC and SMEM (`ss_smpc_tb`, `make ss_smpc`); step 3 done, register files for the SCU, VDP1, VDP2 and the SCSP, the VDP2's display timing, and a no-disc CD block (`ss_cdblock_tb`, `make ss_devregs`); step 4 done, the C-bus memories in the PS DDR (`ss_ddr`, `ss_ddr_tb`, `make ss_dual` on a DDR model at the board's measured latency) and the ZedBoard build ([`iadtm_fpga/xilinx/zedboard_xc7z020/ss`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/ss/README.md)), whose dual test passes on the board; step 5 done in simulation, the US BIOS reaches its menu loop (`make bios_check`): the CD block's signature held until read, B-bus paths to sound RAM and VDP1 memory (`ss_b16`), which live in the same DDR as the C-bus memories (`ss_ddr_arb`, `ss_ddr_arb_tb`), and the SCU's interrupts for the sources that exist, pulled forward from Gate 4 (`ss_scu_tb`). Structure, address decode and C-bus arbiter from Gate 0; the pictures, sound, DMA, timers and the rest of the interrupts still to come |
| **Works** | `hit_sh2` (318 of 318 programs match the reference interpreter, SH-2 and SH-1 builds), the master booting from a test BIOS on the top, `ss_map` (235,513 addresses checked), `ss_cbus` (9,000 random cycles), MINIT/SINIT |
| **Missing** | The address map against the SCU manual (Gate 0); everything from Gate 3 on (in progress: [plan](doc/SS_GATE3.md)) |
| **Boards** | ZedBoard (D1, confirmed after fit checkpoint 1; one SH-2 runs on it: the Gate 2 smoke test). The whole console's board build is [`iadtm_fpga/xilinx/zedboard_xc7z020/ss`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/ss/README.md) |
| **Open issues** | `FEAT-082` |

## Biggest risk

Whether it fits. The estimate is 48,000-76,000 LUTs against the XC7Z020's 53,200, and
VDP2's VRAM alone takes 128 of the 140 block RAM tiles. The core is synthesised for the
ZedBoard after Gates 2, 6 and 8, and the board decision is revisited each time (see
[fit checkpoints](doc/SS_GATES.md#fit-checkpoints)).

## Gates

| Gate | Goal | Status |
| --- | --- | --- |
| 0 | Structural sketch and toolchain | Done but one item: the map against the SCU manual |
| 1 | SH-2 instruction correctness | Done: instructions, branches, exceptions and interrupts match the reference; the manual's cycle counts; a Yaul-built program |
| 2 | SH-2 on-chip modules and cache | Done (2026-12-14): INTC, DIVU, FRT, WDT, BSC, stubs, cache, DMAC; fit checkpoint 1; the ZedBoard smoke test |
| 3 | Two CPUs on the bus; the BIOS starts | Steps 1-5 done ([plan](doc/SS_GATE3.md)): the C-bus, the SMPC's commands, the device registers, the DDR (dual test on the ZedBoard), and the US BIOS to its menu loop in simulation. The slave's start waits for a disc boot |
| 4 | SCU: interrupts, DMA, timers, DSP | Not started; the interrupts of the sources that exist came with Gate 3 step 5 |
| 5 | VDP2 first pixel | Not started |
| 6 | VDP1 and the sprite layer: the BIOS logo | Not started |
| 7 | SCSP and the sound CPU: the BIOS chime | Not started |
| 8 | VDP2 complete | Not started |
| 9 | SMPC peripherals, RTC, backup RAM | Not started; the RTC and SMEM came with Gate 3 step 2 |
| 10 | CD block, disc on an SD card | Not started |
| 11 | Board image: the BIOS and a homebrew disc | Not started |
| 12 | Commercial discs and the cartridge port | Not started |
| 13 | Timing accuracy | Not started |

## References

- [`doc/SS_HARDWARE.md`](doc/SS_HARDWARE.md): how the RTL works
- [`doc/SS_GATES.md`](doc/SS_GATES.md): scope, decisions and gates
- Sega Saturn hardware manuals: SCU, VDP1, VDP2, SCSP, SMPC, CD block
- Hitachi SH7604 hardware manual; SH-1/SH-2 programming manual
- Mednafen (`ss`) and Yabause, for behaviour only; Yaul (libyaul) for homebrew test programs
