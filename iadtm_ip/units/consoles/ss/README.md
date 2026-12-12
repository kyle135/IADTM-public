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
make sim            # top_lint, then the three benches
make top_lint       # Verilator -Wall over the whole design
make verilator_all  # ss_map_tb, ss_cbus_tb, ss_tb
```

SH-2 programs build with `/NAS/tools/sh-elf/bin/sh-elf-gcc -m2`.

## Status

| | |
| --- | --- |
| **Maturity** | Gate 0 (2026-12-11): structure, address decode, C-bus arbiter; every other block a port list |
| **Works** | `ss_map` (235,513 addresses checked), `ss_cbus` (9,000 random cycles), MINIT/SINIT; the whole top lints and elaborates with `mot_68000` |
| **Missing** | The address map against the SCU manual (Gate 0); everything from Gate 1 on |
| **Boards** | ZedBoard planned; the QMTECH EP4CGX150 if the ZedBoard can't hold it |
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
| 1 | SH-2 instruction correctness | Not started |
| 2 | SH-2 on-chip modules and cache | Not started |
| 3 | Two CPUs on the bus; the BIOS starts | Not started |
| 4 | SCU: interrupts, DMA, timers, DSP | Not started |
| 5 | VDP2 first pixel | Not started |
| 6 | VDP1 and the sprite layer: the BIOS logo | Not started |
| 7 | SCSP and the sound CPU: the BIOS chime | Not started |
| 8 | VDP2 complete | Not started |
| 9 | SMPC peripherals, RTC, backup RAM | Not started |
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
