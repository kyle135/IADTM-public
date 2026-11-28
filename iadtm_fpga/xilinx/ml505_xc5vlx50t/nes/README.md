# ML505 — NES Console Image

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A separate ML505 bitstream that runs the repository's NES console
([`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md))
instead of the MIPS design. It shows the NES picture on the DVI connector (the
supplied DVI-to-VGA adapter gives analog VGA as well).

## Build and load

```bash
cd iadtm_fpga/xilinx/ml505_xc5vlx50t/nes
make bit                              # hello_nes.nes, the default cartridge
make bit NES_ROM=/path/to/game.nes    # another cartridge (mappers 0, 1, 2, 3, 4, 7)
make program-hs2                      # load over JTAG through a Digilent JTAG-HS2
```

The build takes about 15 minutes and needs ISE 14.7 and sv2v 0.0.13, as the parent
directory's build does. Loading over JTAG lasts until the board is power-cycled;
`../host/ml505_prom.sh` writes `../build/ml505.bit` to the Platform Flash, so to boot
the NES image from flash, run it with `build/ml505_nes.bit` in its place.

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
  CH7301C's pixel clock, so the two stay in phase. The core's RGB (top 6 bits per
  channel), syncs and a data-enable counted from its syncs are registered together
  and sent through `../ip/ch7301c` (`ch7301c_video_if`, `ch7301c_init`).
- `ml505_nes.ucf`: pins copied from `../ml505.ucf`, and PERIOD constraints on the
  core's generated clocks (25 MHz system clock and the top's copy, and the CPU
  strobe). Paths between those clocks are not analyzed, as in the core's own SDC.
- `Makefile`: converts `NES_ROM` with the core's `nes_ines_to_cart.py` into
  `build/cart/`, which goes ahead of the core's `hdl/` on the include path, so the
  core's tracked cartridge files are not touched.

## XST and the NES core

The core was written for Quartus and Verilator. XST 14.7 needed these changes in
the core, which leave other tools' results unchanged (Gates U and W pass):

- PRG RAM and OAM are read in continuous assignments: XST rejects a memory read in
  a combinational `always` block (Xst:902).
- The APU mixer's two curves are tables filled at elaboration: XST cannot divide by
  a run-time value (Xst:870).
- The PRG ROM's `$readmemh` gives its address range: without it XST read the file but
  left the asynchronously read ROM empty.
- Under `XILINX_ISE` the CHR ROM is loaded with `$readmemh` from
  `nes_chr_rom_data.hex`, which `scripts/chr_init_to_hex.py` writes from the core's
  `nes_chr_rom_init.svh`; XST keeps none of the contents of that assignment-style
  initial block.

The core reads PRG ROM asynchronously, so the ROM is built from LUTs. A 32 KB
NROM cartridge fits easily (`hello_nes` uses 9,269 LUTs, 32%); 128-256 KB cartridges
would need the core to use block RAM.

## Status

`hello_nes.nes` runs on the board (2026-11-28): the picture on the monitor looks the
same as the core's own simulation frame (`nes_fpga_rom_tb`, frame 30), including the
garbled text, which therefore comes from the core's renderer, not from the board. The
cartridge `bounce_ball.nes` that the core tracks has an empty CHR ROM, so on this
renderer it draws nothing (XST then removes the whole console as constant), which
is why `hello_nes` is the default.
