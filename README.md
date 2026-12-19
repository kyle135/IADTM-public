# IADTM — It's All Digital To Me

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](ISSUES.md).

IADTM is a library of synthesizable SystemVerilog IP and the FPGA and ASIC projects built
from it. It holds CPU cores (MIPS32, 6502, 65C816, Z80, 68000, HuC6280, SPC700),
complete game consoles built on them (NES, SNES, Master System, Mega Drive, TurboGrafx-16,
Neo Geo, PlayStation), bus fabric (AXI, AXI-Stream, AHB, APB, Avalon, Wishbone),
peripherals, memories, fixed- and floating-point math, DSP, display and crypto units, each
with its own testbench and README.

## Layout

| Directory | What it holds |
| --- | --- |
| [`iadtm_ip/`](iadtm_ip/README.md) | The IP library: one directory per unit under `units/<category>/<unit>/`, each with `hdl/`, `hvl/` (testbenches), `inc/` (filelists), a `Makefile` and a `README.md`. The [IP index](iadtm_ip/README.md) lists every unit and its status. |
| [`iadtm_fpga/`](iadtm_fpga/README.md) | Board projects: top levels, constraints and builds for the ZedBoard, ML505, Basys 2 and Cyclone IV boards, plus KiCad carrier boards. |
| [`iadtm_asic/`](iadtm_asic/README.md) | `IADTM_1000`, a SKY130 SoC roadmap and its synthesis top. |
| [`ISSUES.md`](ISSUES.md) | Every open bug, feature, verification and hardware item. |
| [`CHANGELOG.md`](CHANGELOG.md) | What changed, newest first. |

## Running a unit's tests

Each unit builds from its own directory through the shared `iadtm_ip/inc/tools.mk`:

```bash
cd iadtm_ip/units/fifo/fifo_asynchronous
make verilator_all    # Verilator (the default; 5.052 is the reference version)
make xilinx_all       # Vivado xsim
make questa_all       # Questa
```

A run passes when the bench prints a pass line and no failure line; `tools.mk` checks the
log, not only the exit code. Board projects have their own Makefiles under `iadtm_fpga/`;
each board README gives its toolchain (ISE 14.7, Vivado or Quartus) and build steps.

## Where work goes: `main`, the first draft

`origin/main` is the first draft of this project and its only branch. One person edits it, and
everything is there, so that is where to look for the current state.

- It only moves forward: start from the latest `main` (`git pull --rebase`), push tested work
  straight to it, and fix mistakes with a new commit, never by rewriting what was pushed.
- Don't push any other branch, and don't leave work on one machine only.
- Nothing here is considered complete yet. "Closed" and "complete" in the READMEs,
  [ISSUES.md](ISSUES.md) and [CHANGELOG.md](CHANGELOG.md) mean that a step passed its own checks,
  not that the design is finished.

## Continuous integration

GitHub Actions run on every push that touches the units concerned: `iadtm_ip_sanity`
(shell scripts, line endings, unit layout, Markdown links), and Verilator gates for
fixed-point and floating-point math, `mos_6502`, `zil_z80` and the NES. The workflows are
in [`.github/workflows/`](.github/workflows/).

## Status words

The IP index and the unit and board READMEs use these status words: **Simulation Verified** (its benches pass),
**Timing Closed** (it meets timing in a vendor flow), **Hardware Verified** (it ran on a
board) and "not yet simulated" for a change no simulator has run yet; the matching
`VER-` item in [ISSUES.md](ISSUES.md) says what to run.

## Licence

IADTM's own hardware descriptions, testbenches, scripts and documentation are licensed
under the CERN Open Hardware Licence Version 2 - Permissive (`CERN-OHL-P-2.0`); the full
text is in [`LICENSE`](LICENSE). Source files carry
`SPDX-License-Identifier: CERN-OHL-P-2.0` in their header; a file written for IADTM
without a notice of its own is under the same licence. (Until 2026-12-08 the headers said
Creative Commons Attribution 4.0.)

Third-party code keeps its own licence: the `mcl68` and `vasm` tools and the NCSU 68000 assembler/simulator notes under
`iadtm_ip/units/cpu/mot_68000/sw`, and the UVM library under
`iadtm_ip/doc/Languages/UVM` (Apache 2.0).
