# TurboGrafx-16 — Gate Definitions

The TG16 was brought up through Gates A-P, then extended to a TurboDuo in Phases 0-7
(`FEAT-049`), given the Arcade Card in Phases 0-3 and built as a SuperGrafx in Phases 0-4
(`FEAT-050`). A gate closes when its RTL and its checks are both complete. See the
[hardware description](TG16_HARDWARE.md) for the blocks.

The VDC and VCE were rewritten on 2026-12-04 to the real HuC6270 and HuC6260 on one
clock, which replaced the earlier renderer and its benches. The checks below are the
benches that exist now. All run from this unit: `make verilator_all` runs the 20 benches,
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
| [Arcade Card 0-3](#arcade-card-phases-0-3) | The Arcade Card's registers, ports and 2 MB | 0-1 done in simulation; 2 (board) and 3 (games) open |
| [SuperGrafx 0-4](#supergrafx-phases-0-4) | The second VDC, the HuC6202, 32 KB of work RAM | 0-2 done in simulation; 3 runs on the ZedBoard (2026-12-19); 4 (games) open: `1941` and `Daimakaimura` tried, over JTAG |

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

**The board** for the TurboDuo, the Arcade Card and the SuperGrafx is the [XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/tg16/README.md)
since 2026-12-27 (`IMAGE=tg16`, `IMAGE=sgx`). The board results below are the ZedBoard's
([record](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/tg16/doc/TG16_DUO_ZEDBOARD.md)); on the new board everything is still to be run.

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

## Arcade Card Phases 0-3

`FEAT-050` adds the Arcade Card to the TurboDuo (`AC_ENA`; [hardware](TG16_HARDWARE.md#the-arcade-card-tg16_arcade-ac_ena)).
The register table comes from community write-ups (text, not code): the "Otaku no PCE"
crib sheet, as given on ChibiAkumas' HuC6280 page, and Bonknuts' description of the card.
They leave the choices below open. No emulator or other project's code is used. The
user's Arcade Card games settle the choices at phase 3.

| Phase | Scope | Check | Status |
| --- | --- | --- | --- |
| 0 | The registers, the ports' addressing and stepping, the add trigger, shift and rotate, the ID (`tg16_arcade`) | `tg16_arcade` (81 directed checks, 40,000 random cycles against a model written in the bench from the register table) | Done |
| 1 | On the console: `$FF:$1A00-$1AFF` and banks `$40-$43` decoded in `tg16_system`, the 2 MB in block RAM or on the external bus (`o_cart_ac`) | `tg16_arcade_sys` (`sw/tg16_arcade_test.py`: 22 results from the CPU); the other 16 benches unchanged | Done |
| 2 | The ZedBoard TurboDuo build: the 2 MB in the PS DDR at `0x1020_0000` behind the cartridge cache (`AC_ENA` in `tg16_duo_board`) | `make cart_check` (Arcade reads and writes in the mix, resets in traffic); the board build and `make duo_sys_check` with the user's System Card | Simulation done; not built or run on the board |
| 3 | Compatibility | The user's Arcade Card games on the board | Open |

Choices to settle (VERIFY):

- **A. The add trigger (control bits 6:5).** The crib sheet lists the four values only as
  "None/Port0/Port1/Port0+1". Here 01 adds the offset to the base on a write of the
  offset's low byte (`$1Ax5`), 10 on a write of its high byte (`$1Ax6`), and 11 adds
  nothing more. A write to `$1AxA` always adds.
- **B. Bit 2, the signed increment.** Here it sign-extends the 16-bit increment when it is
  added to the 24-bit base. Added to the offset, the increment wraps at 16 bits whether
  it is signed or not.
- **C. Bit 7, the port size.** Listed as byte or word. Here it is stored and does nothing:
  every port access is one byte.
- **D. `$1Ax0` and `$1Ax1`.** Both are the port's data, and each access steps the port.
- **E. Shift and rotate.** A count of 8-15 is -8 to -1, a right shift (zero-filled) or a
  right rotate. `$1AE4` and `$1AE5` read back the last count written.
- **F. The version, `$1AFE`.** It reads `$10`, which no source at hand confirms. `$1AFF`
  reads `$51`.
- **G. Reads of the other registers.** `$1AxA-$1AxF`, `$1A40-$1ADF` and `$1AE6-$1AFD` read
  `$FF`.
- **H. Reset** clears every register. The card's state after a console reset is not given.

## SuperGrafx Phases 0-4

`FEAT-050` builds a SuperGrafx (`SGX_ENA`; [hardware](TG16_HARDWARE.md#the-supergrafx-tg16_vpc-sgx_ena)).
The HuC6202's behaviour comes from Charles MacDonald's "NEC SuperGrafx hardware notes"
(text, no code), which call themselves preliminary. No emulator or other project's code is
used. The user's SuperGrafx HuCards settle the choices below at phase 4.

| Phase | Scope | Check | Status |
| --- | --- | --- | --- |
| 0 | The HuC6202 (`tg16_vpc`): registers, windows, the four regions, the mixing modes, the ST redirect | `tg16_vpc` (17 register checks, 400 random configurations over two lines each against a model in the bench: 545,617 checks; it fails with the mode 01 and 10 orders or the $40 window limit changed) | Done |
| 1 | On the console: the second VDC, the `$0000-$001F` page, 32 KB of work RAM, IRQ1 from either VDC, the PC Engine / SuperGrafx switch (`i_sgx`), the HuC6280's `o_st` | `tg16_sgx_sys` (`sw/tg16_sgx_test.py` on two consoles, one in each mode: 18 + 13 results from the CPU); the other 18 benches and the HuC6280's gates unchanged | Done |
| 2 | A picture through both VDCs and the mixer | `tg16_sgx_sys`: VDC 1's palette-1 screen left of VDC 2's palette-2 screen on every line, window 1 between them; PC Engine mode shows one layer | Done |
| 3 | The ZedBoard: `make bit SGX=1`, the TurboDuo build without its CD unit, the HuCard (up to 1 MB) in the PS DDR, SW4 the mode switch | `make duo_sys_check SGX=1 SYS_ROM=<card>`: the test card from the modelled DDR gives the split picture (red left, green right); the board build | Runs on the board (2026-12-19) |
| 4 | Compatibility | The user's SuperGrafx HuCards on the board | `1941` plays and `Daimakaimura` runs into its first level (2026-12-19, over JTAG) |

Choices to settle (VERIFY):

- **A. Where the windows start.** The notes count from the leftmost pixel of the physical
  screen. Here the count starts at VDC 1's horizontal sync, in dots of the current dot
  clock. With the default timing a width of `$100` covers about three quarters of the
  512-pixel picture.
- **B. Modes 01 and 10.** Mode 01: VDC 1 sprites, VDC 2 sprites, VDC 1 background, VDC 2
  background. Mode 10: VDC 1 background, VDC 2 background, VDC 1 sprites, VDC 2 sprites.
  Modes 00 and 11 put VDC 1 in front. The two were the other way round until 2026-12-19,
  when `1941: Counter Attack`, which sets mode 01 everywhere (`$77` in `$0008` and
  `$0009`), lost the player's plane behind the sea on the ZedBoard. MAME 0.285 shows the
  plane with `$77`, and the same fault with `$BB`. Mode 10 is not yet seen in a game.
- **C. The overscan.** Where no layer is opaque the result is `$100` if a shown VDC is
  outside its display window, and colour 0 otherwise. The notes say a region with both
  VDCs off is colour 0, overscan included, and do not say whether the windows reach into
  the overscan.
- **D. Which VDC's syncs drive the picture.** Here VDC 1's. The two VDCs share clock and
  reset and their timing does not depend on their registers, so they stay in step.
- **E. ST0/ST1/ST2.** Our HuC6280 writes them through MPR0 like any store to `$0000-$0003`.
  `$000E` sends them to VDC 2, and other accesses to the page are unaffected.
- **F. The two VDCs' IRQ1** are one line (either VDC). The notes say a handler reads both
  status registers.

