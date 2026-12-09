# TurboGrafx-16 — Gate Definitions

The TG16 was brought up through Gates A-P, then extended to a TurboDuo in Phases 0-7
(`FEAT-049`). A gate closes when its RTL and its checks are both complete. See the
[hardware description](TG16_HARDWARE.md) for the blocks.

The VDC and VCE were rewritten on 2026-12-04 to the real HuC6270 and HuC6260 on one
clock, which replaced the earlier renderer and its benches. The checks below are the
benches that exist now. All run from this unit: `make verilator_all` runs the 16 benches,
`make verilator_all TOPS=<bench>` one of them.

| Gate | Scope | Status |
| --- | --- | --- |
| [A](#gate-a-reset-and-system) | Reset, ROM, work RAM, timer, I/O, VGA | Done |
| [B](#gate-b-work-ram-mirrors) | Work RAM mirrors | Done |
| [C](#gate-c-hucard-rom) | HuCard ROM and conversion | Done |
| [D](#gate-d-clocking) | Clock, CPU speeds, memory phasing | Done |
| [E](#gate-e-controller) | Pad protocol | Done (two- and six-button; no multitap) |
| [F-I](#gates-f-i-vdc) | VDC registers, timing, DMA, backgrounds, sprites | Done |
| [J](#gate-j-vce) | VCE palette, dot clocks, VGA | Done |
| [K](#gate-k-psg) | PSG | Done |
| [L](#gate-l-bus-behaviour) | Interrupts, open bus, wait states | Done |
| [M](#gate-m-whole-console) | Whole console running a test card | Done |
| [N](#gate-n-hucard-compatibility) | HuCard bank decode | Done |
| [O](#gate-o-trace-parity) | CPU trace parity | Done |
| [P](#gate-p-board) | Running on a board | ZedBoard: Hardware Verified |
| [TurboDuo 0-7](#turboduo-phases-0-7) | CD-ROM² unit and Super System Card | 0-6 done; 6 Hardware Verified on the ZedBoard; 7 open |

---

## Gate A: Reset and System

**Scope.** Reset, the boot ROM, `TAM`, work RAM, the timer, the I/O port and the VGA
output through the whole system.

**Checks.** `tg16_system` (the CPU running `sw/huc6280_system_smoke.hex` through the
decode) and `tg16_fpga_top` (VGA timing).

## Gate B: Work RAM Mirrors

**Scope.** The 8 KB work RAM mirrored over banks `$F8-$FB`, and the boundary at `$FC`.

**Check.** `tg16_wram_mirror`.

## Gate C: HuCard ROM

**Scope.** The HuCard ROM in banks `$00-$7F`, its sizes and mirroring, the reset vector,
and the converter (`sw/tg16_tools/tg16_rom_to_hex.py`).

**Check.** `tg16_cart`.

## Gate D: Clocking

**Scope.** The 21.477 MHz master clock, the CPU at /3 (high speed) and /12 (low speed),
and memories read on the falling edge.

**Check.** `tg16_clocking`: both speed modes and the memory phasing.

## Gate E: Controller

**Scope.** The pad multiplexer: SEL and CLR, every button combination, the six-button
pad's bank switching. (The multitap was in the original gate; it went with the 2026-12-04
rewrite and is now part of `FEAT-050`.)

**Check.** `tg16_controller_port`: 1,767 checks.

## Gates F-I: VDC

**Scope.**

- **F:** registers, the VRAM data port with its steps and read-ahead, status and IRQ1.
- **G:** the raster counter and compare, vertical blank, SATB DMA, VRAM-to-VRAM DMA.
- **H:** backgrounds from the BAT and pattern data, every map size, scrolling.
- **I:** sprites from the SAT: sizes, flips, priority, overflow and sprite 0 collision.

**Check.** `tg16_vdc` (43 checks), including five random frames (map sizes, scroll,
sprite sizes and flips, priority, dot clocks, window sizes and places, some cut at the
picture's edges) compared pixel for pixel with a reference model; `+SEED=<n>` picks them.

## Gate J: VCE

**Scope.** The 512-colour palette and its ports, the three dot clocks, RGB output and
blanking.

**Check.** `tg16_vce` (10 checks); `tg16_fpga_top` for the whole picture path.

## Gate K: PSG

**Scope.** The HuC6280's six channels: wavetables, DDA, stereo balance, noise and the LFO.

**Check.** `tg16_psg`: open-bus reads, the six-channel DDA mix, centred and balanced
stereo, the noise cadence and the LFO.

## Gate L: Bus Behaviour

**Scope.** RDY, NMI, the interrupt vectors, open bus, the VDC/VCE video bus with one write
per access.

**Checks.** `tg16_bus_control`, `tg16_video_bus`; `tg16_external_cart` for the external
cartridge bus.

## Gate M: Whole Console

**Scope.** Every block together, driven by a real program.

**Check.** `tg16_fpga_top` runs `sw/tg16_test_card.hex` (built by
`sw/tg16_test_card.py`): stripes in a red border whose colour follows the direction
buttons. 17 checks of VGA timing, the picture and the pad.

## Gate N: HuCard Compatibility

**Scope.** Source-built HuCards: low and high bank access, the I/O page's priority over
the cartridge, and deterministic conversion.

**Check.** `tg16_hucard_compat`.

## Gate O: Trace Parity

**Scope.** The CPU's first 512 instruction fetches through the system, against a frozen
trace.

**Check.** `tg16_trace_parity` against `hvl/reference/huc6280_system_smoke.trace`.

## Gate P: Board

**Status.** The ZedBoard ([`zedboard_xc7z020/tg16`](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md))
runs `Bonk's Adventure` from block RAM: title screen, level 1-1, every pad input, pause,
reset, and sound through the ADAU1761.

**A commercial HuCard in simulation:** `hvl/tg16_rom_tb.sv` runs a ROM image on the whole
console and saves frames (not in `verilator_all`, since no commercial ROM is stored here).
`Bonk's Adventure` reaches gameplay, and its title music recorded with `+WAV` is in tune.

## TurboDuo Phases 0-7

`FEAT-049` extends the console to a TurboDuo. Each phase has a check, and the Super System
Card BIOS and disc images stay outside the repository.

| Phase | Scope | Check | Status |
| --- | --- | --- | --- |
| 0 | Core gaps CD games hit: sprite 0 collision, the window placed by HSR and VPR, the six-button pad | `tg16_vdc`, `tg16_controller_port` | Done |
| 1 | Memory map and System Card: Super RAM, CD RAM, backup RAM, the CD registers, the signature | `tg16_syscard` (33 checks); the System Card boots to its title screen in `tg16_rom_tb` | Done |
| 2 | The CD interface and drive: SCSI phases, the command set, the sector FIFO, the image format | `tg16_cd`; `Exile` boots through its TOC and IPL in simulation | Done |
| 3 | ADPCM: RAM, ports, DMA, length counter, MSM5205 | `tg16_cd` | Done |
| 4 | CD audio, the fader, the mix | `tg16_cd` (258 checks); `Exile`'s intro music matches its track (correlation 0.986) | Done in simulation |
| 5 | The disc image script | `sw/tg16_cd_image.py` | Done |
| 6 | The ZedBoard build: memories in the PS DDR, the disc from a PmodSD, the codec at 44.1 kHz | `make duo_sys_check` (ZedBoard): `Exile` to its intro with music on modelled DDR and SD | **Hardware Verified** 2026-12-07: `Exile` boots from the SD card with its pictures and CD music |
| 7 | Compatibility | Games on the board | Open |
