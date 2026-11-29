# ML505 — NES Console Image

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A separate ML505 bitstream that runs the repository's NES console
([`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md))
instead of the MIPS design. It shows the NES picture on the DVI connector (the
supplied DVI-to-VGA adapter gives analog VGA as well). Super Mario Bros. 3 (MMC3,
256 KB PRG + 128 KB CHR) runs on it.

## Build and load

```bash
cd iadtm_fpga/xilinx/ml505_xc5vlx50t/nes
make bit                                   # hello_nes.nes, the default cartridge
make bit NES_ROM=/path/to/game.nes         # another cartridge (mappers 0, 1, 2, 3, 4, 7)
make program-hs2                           # load over JTAG through a Digilent JTAG-HS2
make load                                  # PRG over 32 KB only: fill the SRAM, start
```

Use a separate `BUILD_DIR=...` per cartridge to keep several images. The build takes
about 15 minutes and needs ISE 14.7 and sv2v 0.0.13, as the parent directory's build
does. Cartridge ROMs are the user's own files and are never committed.

**Cartridges with more than 32 KB of PRG ROM** keep it in the board's ZBT SRAM
(`NES_EXT_PRG=1`, chosen automatically from the iNES header). After configuration the
console waits in reset; `make load` (`scripts/nes_load_prg.py`) writes the PRG ROM
into the SRAM over JTAG in 128-byte blocks, reads every block back and compares, and
only then starts the console. 256 KB loads and verifies in about 3 seconds. The SRAM
survives the CPU RESET button but not a power cycle: after one, load the bitstream
and run `make load` again.

Loading over JTAG lasts until the board is power-cycled; `../host/ml505_prom.sh`
writes `../build/ml505.bit` to the Platform Flash, so to boot an NES image from
flash, run it with that image's `ml505_nes.bit` in its place.

## Controls

| NES | ML505 |
| --- | --- |
| D-pad | User buttons N, S, W, E |
| Start | User button C (centre) |
| A, B, Select | SW8 positions 1, 2, 3 (on = pressed) |
| Reset | CPU RESET button |

The eight user LEDs show player 1's pad in NES order (LED 0 = A ... LED 7 = Right).
Player 2 is idle. There is no sound yet (the core's 1-bit beep output is not
connected).

## How it is put together

- `hdl/ml505_nes_top.sv`: a DCM makes the core's 50 MHz clock from the 100 MHz
  oscillator. The core divides it by 2 in a flip-flop for its 25 MHz system clock
  (PPU timing and VGA); the top copies that divider, with the same reset, for the
  CH7301C's pixel clock, and releases the console's reset only on an edge that keeps
  the two in phase. The core's RGB (top 6 bits per channel), syncs and a data-enable
  counted from its syncs are registered together and sent through `../ip/ch7301c`
  (`ch7301c_video_if`, `ch7301c_init`).
- `hdl/ml505_nes_prg_sram.sv` (external PRG): one PRG byte per SRAM word on board
  lines A1..A18 (`o_sram_a[29:12]`, word bit k on `o_sram_a[29-k]`, as the MIPS
  design), with that design's 25 MHz timing (IOB registers, SRAM clock inverted, read
  data at the second rising edge, late write). While the console runs it reads the
  CPU's current PRG address every cycle; the byte is ready in 3 clocks, the CPU takes
  it about 14 later. The loader uses `../hdl/ml505_jtag_debug.sv` on USER1 (1064 bits).
- `ml505_nes.ucf` (and `ml505_nes_sram.ucf` with external PRG): pins copied from
  `../ml505.ucf`, and PERIOD constraints on the core's generated clocks (25 MHz
  system clock and the top's copy, and the CPU strobe). Paths between those clocks
  are not analyzed, as in the core's own SDC.
- `Makefile`: converts `NES_ROM` with the core's `nes_ines_to_cart.py` into
  `build/cart/`. sv2v looks for an include beside the including file before the `-I`
  directories, so the core's sources are copied to `build/nes_src/` with the
  cartridge's include files laid over the core's tracked ones (the tracked files are
  not touched). Until this copy, every ISE build used the tracked cartridge's
  parameters (mapper 0, one CHR bank), which only matched `hello_nes` by luck.

## The NES core under XST, and the large-cartridge options

The core was written for Quartus and Verilator. These changes in the core keep
Quartus and Verilator results unchanged (all 24 `nes_sim_all` checks pass):

- PRG RAM, OAM and MMC3's bank registers are read in continuous assignments: XST
  rejects a memory read in a combinational `always` block (Xst:902).
- The APU mixer's two curves are tables filled at elaboration: XST cannot divide by a
  run-time value (Xst:870). MMC3's bank masks are plain truncating assignments
  rather than width casts, and its register reset is unrolled.
- The PRG ROM's `$readmemh` gives its address range: without it XST read the file
  but left the asynchronously read ROM empty.
- Under `XILINX_ISE` the CHR ROM is loaded with `$readmemh` (XST keeps none of the
  contents of the assignment-style initial block).
- `NES_EXTERNAL_PRG` (`hdl/nes_ext_prg.svh`): `nes_prg_banks` passes the PRG byte
  address out and returns the board's byte, through two ports added to every level
  (`nes`, `nes_cpu_map`, `nes_cart`, the mappers). Without the define nothing changes.
- `NES_SYNC_CHR` (this build always sets it): the pattern tables are two dual-port
  block RAMs, the low and high planes (address bit 3), read synchronously; port A
  serves the current tile and the sprite fetch, port B the next tile and the CPU,
  and the per-pixel signals that meet the pattern bytes are delayed one clock. Only
  the cartridge's CHR ROM size is kept (SMB3's 128 KB is 32 RAMB36).
  `scripts/chr_init_to_hex.py` writes the two plane images. In simulation SMB3's
  frames are pixel-identical with and without it.

The core also had a real rendering bug for mapper 4: the background's CHR address
left out the plane bit, so tile numbers were shifted and backgrounds came out
scrambled (fixed 2026-11-28; the Gate W system golden frame CRC was re-recorded).

## Status

| Cartridge | Image | Result (2026-11-28) |
| --- | --- | --- |
| `hello_nes.nes` | 32 KB PRG in LUTs (or in the SRAM, as a test) | Runs; the picture looks the same as the core's simulation frame, garbled text included (the core's renderer) |
| Super Mario Bros. 3 | PRG in SRAM, CHR in block RAM; 9,230 LUTs, 33 RAMB36, timing met | Runs: title screen as in simulation |

Known problems, all in the core's renderer and visible in simulation too: the
picture sits about a quarter-screen right and SMB3's curtain is missing, and the
image tears, because the renderer draws every VGA pixel live from the PPU state
while the VGA frame (59.5 Hz) and the NES frame (60.1 Hz) drift. `bounce_ball.nes`,
the core's tracked cartridge, has an empty CHR ROM and draws nothing on this
renderer.
