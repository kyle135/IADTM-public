# Consoles Unit Category

This directory groups board-independent game console cores (CPU/PPU/VDP/etc.
integration, not a single processor). It is not a standalone HDL unit; each
child console is checked against the repository unit contract independently.

Each console's top-level module is named after the console itself (`nes`,
`sms`, `tg16`, ...) and lives at `<console>/hdl/<console>.sv`. Board-specific
pin-level top wrappers (e.g. `basys2_top.sv`) and synthesis projects live per
target under `iadtm_fpga/<vendor>/.../<board>/<console>/`, and pull these
sources in by path.

## Console Status

Recorded on 2026-11-08 at `c38acf67` from the console and board READMEs,
[`ISSUES.md`](../../../ISSUES.md) and the regression baseline
(`iadtm_ip/tools/regression_baseline.tsv`, run on 2026-11-04). Nothing was rerun
for this summary. Maturity is the highest level on the
[scale in `iadtm_ip/README.md`](../../README.md#unit-maturity-summary) shown for
the current RTL; results for earlier revisions are given separately.

The NES and SMS have run on the ML505, and the SNES and TG16 on the ZedBoard (2026-12-04).

| Console | CPU cores | Maturity of the current RTL | Board image | Open issues |
| --- | --- | --- | --- | --- |
| [NES](nes/README.md) | `mos_6502` | Simulation Verified: Levels A-Q and Gates R-W | ZedBoard: built, not yet run on the board; QMTECH EP4CGX150: no wrapper yet | `HW-026`, `VER-032`, `BUG-064`, `HW-021` |
| [SMS](sms/README.md) | `zil_z80` | Hardware Verified on the ML505 (2026-12-01: test ROMs and Alex Kidd from the ZBT SRAM, DVI/VGA); phases P0-P4 pass in simulation | ML505: runs (no sound) | `FEAT-041` |
| [TG16](tg16/README.md) | `huc_6280` | Hardware Verified on the ZedBoard (2026-12-04: `Bonk's Adventure`, VGA, every pad input; sound 2026-12-05); every bench passes | ZedBoard: runs, HuCards up to 384 KB in block RAM; sound Hardware Verified (2026-12-05) | `FEAT-041` |
| [SNES](snes/README.md) | `ricoh_5a22`, `sony_spc700` | Hardware Verified on the ZedBoard (VGA, pad 1, ROMs up to 128 KB from block RAM or a PmodSD); Timing Closed on the QMTECH EP4CGX150; Gates 10-14 complete | ZedBoard: runs (no audio yet). QMTECH: built and timed, never run | `HW-028` |
| [PS1](ps1/README.md) | `aor3000` (vendored, PS1 options) | Stub, apart from the CPU (Gate 1 trace suite) and memory smokes | None | `FEAT-040`, `HW-020` |
| [Neo Geo](ng/README.md) | `mot_68000`, `zil_z80` | No RTL; Gate 0 (prerequisites) in progress | None | `FEAT-038`, `BUG-033`, `BUG-037` |
| [Mega Drive](md/README.md) | `mot_68000`, `zil_z80` | Gate 6 done 2026-12-06: the 68000 boots test cartridges at MCLK/7 and reads 3- and 6-button pads; the Z80 runs with its RAM, the bank window, BUSREQ/RESET and the YM2612 timers; the VDP has its ports, FIFO, memories, H32/H40 raster timing with access slots and its interrupts, and draws planes A and B, the window, every scroll mode, sprites (limits, masking, collision and overflow) and shadow/highlight to RGB, matching a Python reference pixel for pixel; twelve benches pass | None (ZedBoard planned) | `FEAT-047` |

### NES

- Verified in simulation: the CPU map with 2A03 decimal disable, PPU registers,
  loopy scrolling, sprites with sprite-0 hit, overflow and OAM quirks (Gate S),
  official-opcode bus timing and DMA alignment (Gate T), a sample-accurate APU
  (Gate U), mappers 0, 1, 2, 3, 4 and 7 with battery saves and four-screen VRAM
  (Gate V), and a native 2C02 path to a 256x240 framebuffer. `make
  nes_gate_w_check` compares four golden runs (CPU/PPU state, MMC3, the APU
  window and a whole-system ROM) in one command, each naming the first
  divergent CPU cycle (Gate W, 2026-11-28).
- Regression: the unit's `verilator_all` and 19 of the 24 board targets pass in
  the 2026-11-04 baseline. The other five (Levels O and P, Gates R, V and W) stopped
  at elaboration there because the board Makefile left out `math_common_pkg`; with
  that fixed (`f8540b23`) all five pass (2026-11-19).
- Board: the NES boards are the ZedBoard (`iadtm_fpga/xilinx/zedboard_xc7z020/nes`:
  built 2026-12-05, not yet run on the board) and the QMTECH EP4CGX150 with its I/O
  board (no NES wrapper yet); running on either closes `HW-026`. The EP4CE6 is too
  small for the NES; its Quartus project was removed on 2026-12-06. The EP4CE6 and
  XC3S250E fits on record predate Gates J-V.
- Open: Gates X (public conformance ROMs), Y (clean-checkout CI runs every
  check through Gate W; closes with X) and Z (qualification). No public test suite or game has been run. X's CPU timing
  tests are blocked by `BUG-064` (6502 bus-cycle sequences).

### SMS

- Verified in simulation against the documented VDP behavior: Z80 memory and I/O
  decode, the Sega mapper (512 KB), VDP registers and interrupts, the Mode 4
  renderer with sprites, scroll latching, the line interrupt and status
  semantics, and the SN76489 PSG. `make verilator_check_all` (18 homebrew-ROM
  checks) passes with SDCC 4.6.0 (2026-11-08); in the 2026-11-04 baseline it
  failed only because SDCC was missing.
- The Z80 gained the full documented instruction set on 2026-11-07 (`BUG-033`).
  ZEXDOC has no completed run.
- Board: Hardware Verified on the ML505 (2026-12-01,
  `iadtm_fpga/xilinx/ml505_xc5vlx50t/sms`): the ball tests and Alex Kidd in
  Miracle World run from the ZBT SRAM, loaded over JTAG, on DVI/VGA; no sound.
  The EP4CE6 is too small for the consoles: its SMS Quartus project (last `make bit`
  on 2026-07-04, before the Z80 rework) was removed on 2026-12-06. The installed Basys 2 is an
  XC3S100E, which the SMS overfills (198% of slices).
- Open: sound on a board, a run-time cartridge
  loader (`FEAT-041`), and a joypad module.

### TG16

- Rewritten on 2026-12-04 to one 21.477 MHz clock: the HuC6270 VDC (real
  register map, a line renderer with internal SAT, raster compare and BYR timing
  as the chip's), the HuC6260 VCE, the standard pad, HuCards of up to 1 MB with
  the 384 KB mapping, and line-doubled VGA. `make verilator_all` runs 14 benches,
  all passing; `tg16_vdc` compares random frames with a model pixel for pixel.
  `Bonk's Adventure` reaches level 1-1 in `tg16_rom_tb`, after two HuC6280 fixes
  (zero page and stack at `$2000`/`$2100`, `(zp)` addressing).
- Board: the ZedBoard build (`iadtm_fpga/xilinx/zedboard_xc7z020/tg16`) with
  `Bonk's Adventure` in block RAM meets timing (2,734 LUTs, 117.5 of 140 block
  RAM tiles, setup slack 6.1 ns) and is Hardware Verified (2026-12-04): the game
  plays with picture and every pad input right.
- Sound: the ZedBoard build plays the PSG through the ADAU1761 codec (built
  2026-12-04, not yet heard).
- Open: hearing the sound on the board, a run-time HuCard loader
  (`FEAT-041`), sprite 0 collision, and wider HuCard compatibility.

### SNES

- Verified in simulation (Gates 10-14): clocking, math, timers, joypad
  auto-read, DMA and HDMA with CPU hold, the memory map and WRAM port, the PPU
  (modes 0-7, sprites, windows, color math, interlace), the APU (`sony_spc700`,
  timers, an original boot ROM) and the S-DSP. `make check` runs lint and 16
  benches. Third-party ROMs: gilyon `cputest-basic` (1,107 tests),
  `cputest-full` (1,610) and `spctest` (1,368) pass with no failures, 21
  PeterLemon PPU images match exactly, and `snes_dsp` matches `snes_spc` sample
  by sample.
- Regression: `make -C iadtm_ip regression` runs the unit's `check` and the GX150
  board's `check`; both pass (2026-11-19).
- Board: the QMTECH EP4CGX150 image (line-doubled VGA, 1-bit audio, two pads,
  cartridges of up to 4 MB loaded over the UART into SDRAM) fits in 19,573 LEs
  and meets timing (master clock 30.34 MHz against 21.48 MHz, 1.88 ns of slack on
  the SDRAM clock). It has never run there (`HW-028`).
- Board: Hardware Verified on the ZedBoard (2026-12-04,
  `iadtm_fpga/xilinx/zedboard_xc7z020/snes`): the same `snes_board` with a 32 KB
  cartridge in block RAM, VGA, and pad 1 on the buttons and switches. The
  built-in demo and the PeterLemon `RotZoom`, `Rings` and `Mode7HDMA` ROMs, and
  `Perspective` loaded at reset from a Digilent PmodSD into a 128 KB block-RAM
  ROM, show the right pictures and answer every pad button. `Mode7HDMA` exposed a
  CPU read ending as HDMA lets go with a 1-clock cartridge (fixed by `snes`'s
  `CART_LAT`, 3 in `snes_board`). No audio, UART loader or SDRAM there.
- Limits: no ExHiROM or coprocessor cartridges, SRAM is lost at power-off,
  interlace shows at half its vertical detail on the board, and the README lists
  several timing approximations. Nothing has been compared with a real console.

### PS1

- Gate 0 is complete: every block has a port list, and `ps1.sv` decodes the PS1
  address map. `ps1_cpu` wraps the vendored `aoR3000`. `make cpu_smoke` and `make
  memory_smoke` pass (BIOS fetch from the reset vector, ALU, shifts, multiply,
  branches and delay slots, sub-word accesses, wait states).
- Gate 1 is complete: `make cpu_trace` (2026-11-14) checks nine directed and 20
  constrained-random programs against an R3000A reference interpreter, instruction
  by instruction, load delay slots included. `ps1_cpu` sets aoR3000's PS1 options
  (no TLB, no data cache, load delay slot, later HI/LO writes winning) and serves the
  scratchpad itself; the cache-control register in aoR3000 runs the instruction cache,
  so the BIOS's flush works (2026-11-14).
- Gate 2 in progress: `make system_trace` runs the same programs on the `ps1` top
  level (address decode, `ps1_ram`, `ps1_bios` through `BIOS_FILE`), and undecoded
  addresses get an open-bus answer. The peripheral stubs acknowledge every access and
  read 0 (`BUG-047` closed, 2026-11-15); a BIOS image is still missing.
- Gate 3 is complete: the same suites check COP0, every exception the PS1 takes
  without a GTE, interrupts (replayed at the RTL's instruction boundaries) and the
  interrupt controller (`ps1_irq`, 2026-11-14), after four COP0 fixes in aoR3000.
- The root counters (`ps1_timers`, IRQ4-6) match the reference interpreter cycle for
  cycle (2026-11-15), counting the GPU's video timing.
- Gate 5 has begun: `ps1_gpu`'s display control, GPUSTAT and NTSC/PAL video timing
  (VBLANK, hblank, dot clock) match the reference interpreter cycle for cycle
  (2026-11-16), as do VRAM fill and the CPU/VRAM transfers through a GP0 FIFO
  (2026-11-20), and flat rectangles, triangles and quads are drawn (2026-11-20), as
  are Gouraud-shaded ones and textured rectangles (2026-11-21); no textured polygons
  or lines yet, and nothing is displayed.
- Gate 4 is under way: the GTE's register file, the CPU's COP2 transfers and all 22
  GTE commands, colour and lighting included, match the reference interpreter
  (2026-11-14); a GTE conformance ROM has not been run.
- The controller I/O block is a stub that answers the bus and holds its outputs
  inactive; the SPU and CD-ROM have the registers that need no sound or
  commands, reached by byte lane (`BUG-048` closed, 2026-11-16). No DMA unit exists. Quartus synthesizes an empty
  netlist. Vivado needs the `xcku035` because the 2 MB main RAM is on chip (`HW-020`).
- Open: Gates 2 and 4-12 (`FEAT-040`).

### Neo Geo

- Plan only (`FEAT-038`): Gates 0-10 for an AES core on the QMTECH EP4CGX150. No
  RTL or bench exists yet.
- Gate 0 prerequisites: the `mot_68000` regression is restored and its bus-cycle
  length checked; the Z80 passes 228 of 228 `isa_check` cases and
  `sw_regression` with SDCC 4.6.0; ZEXDOC has no completed run (`BUG-033`).
- Undecided: how to supply the LO shrink ROM, the ngdevkit BIOS license, ymfm as
  a YM2610 reference, and the watchdog period.

### Mega Drive

- `FEAT-047` (2026-12-06): Gates 0-10 for an NTSC Mega Drive / Genesis core on the
  ZedBoard, cartridge ROM in the PS DDR. Gates 1 to 6 are done: `md`, `md_clkgen` and
  `md_cpu_map` run self-written cartridges from their reset vectors; `md_io` gives the
  version register and 3- and 6-button pads, and `md_irq` the V, H and TH interrupts;
  `md_zbus` gives the Z80 its RAM, the bank window into 68000 space (each access holds
  the 68000 for 33-64 master clocks) and BUSREQ/RESET, and `md_ym2612` the timers;
  `md_vdp` gives the VDP's ports, 4-entry FIFO, VRAM, CRAM and VSRAM, 3,420-MCLK lines
  and 262-line frames in H32 and H40 with access slots, and the V-, H- and Z80
  interrupts, then draws planes A and B, the window and every scroll mode to RGB: five
  self-written test screens, including an H-interrupt raster split, match a Python
  reference frame pixel for pixel; then sprites, with the SAT cache, per-line and
  dot limits, masking, collision and overflow, and shadow/highlight, in five more
  screens that match. `make verilator_all` runs twelve benches. Gate 7 (DMA) is next.
- Reuse: `mot_68000`, `zil_z80`, `ng_fm` as the base of the YM2612, and `sms_psg`. The
  VDP is the main new work. Gate 0 is done: `mot_68000` has a clock enable (`i_ce`)
  and passes its regression with it pulsing at MCLK/7.

### Board Targets

| Board | Device | Console projects | State |
| --- | --- | --- | --- |
| Basys 2 | XC3S100E (installed) | None | No console image fits or passes XST (`VER-003`, 2026-10-31); its Makefile builds only `blink` |
| RZRD EP4CE6 | EP4CE6E22C8 | None | Too small for the consoles; its SMS and NES Quartus projects were removed on 2026-12-06 |
| QMTECH EP4CGX150 | EP4CGX150DF27I7 | SNES; NES (with the I/O board) and Neo Geo planned | SNES fitted and timed, not yet loaded (`HW-028`) |
| ZedBoard | XC7Z020 | SNES, TG16, NES | NES built (2026-12-05), not yet run. SNES Hardware Verified (2026-12-04): VGA, pad 1, ROMs up to 128 KB (built in or from a PmodSD); no audio yet. TG16 Hardware Verified (2026-12-04) with a 384 KB HuCard in block RAM; no audio yet |
