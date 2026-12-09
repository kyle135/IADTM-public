# NES on the ZedBoard

The [NES core](../../../../iadtm_ip/units/consoles/nes/README.md) on the ZedBoard's programmable logic (no processing
system). The cartridge's PRG ROM is a block RAM in the top, its CHR ROM sits in the core's synchronous pattern planes,
the picture goes through two frame buffers to the board's 12-bit VGA port, the APU goes through the board's ADAU1761
codec to the headphone and line-out jacks, and the buttons and switches act as player 1's pad.

| Field | Value |
| --- | --- |
| Status | **Built, not yet tested on the board** (2026-12-05): `Castlevania III - Dracula's Curse` (MMC5) runs in simulation through the whole top (`make sim`), the intro's castle scene on the VGA scanout |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/nes_zedboard_top.sv`](hdl/nes_zedboard_top.sv) |
| Constraints | [`syn/nes_zedboard.xdc`](syn/nes_zedboard.xdc) |
| Clocks | 50 MHz from the MMCM (VCO 1000 MHz); the core's 25 MHz system clock (divide by 2) and its CPU clock (one cycle per three PPU dots) |
| Resources (256 KB PRG, 128 KB CHR) | 16,897 LUTs (32%), 136 / 140 block RAM tiles (97%), no DSPs |
| Timing | Met: worst setup slack 10.4 ns (CPU to system clock), hold 0.067 ns; system clock 40 ns (Fmax 36 MHz), CPU clock modelled at 13 system clocks |

## Build and run

```sh
make bit NES_ROM=<game.nes>                # Convert the cartridge, then synthesis, place and route, bitstream
make program                               # Load it over the J17 ("PROG") USB-JTAG port
make sim NES_ROM=<game.nes> SIM_FRAMES=620 # Verilator: the whole top; build/sim/frame.ppm is the last frame
```

`make cart` runs the core's [`nes_ines_to_cart.py`](../../../../iadtm_ip/units/consoles/nes/sw/nes_tools/nes_ines_to_cart.py)
into `build/cart/` and copies the core's sources to `build/nes_src/` with the cartridge's include files laid over the
tracked ones (the tracked files stay as they are). The CHR ROM is split into the two pattern planes
(`nes_chr_lo.hex`, `nes_chr_hi.hex`) by
[`scripts/chr_init_to_hex.py`](scripts/chr_init_to_hex.py). `build/nes_src/nes_zedboard_rom.svh`
gives the top the PRG image's path and size. The ROM path may contain spaces; ROMs are not stored here, and `build/` is
not committed.

The core is built with `NES_EXTERNAL_PRG` (the PRG ROM outside the core, here a block RAM read two system clocks after
the address, well inside the 14 system clocks before the CPU samples it), `NES_SYNC_CHR` and `NES_FRAME_BUFFER`. The
frame buffer and its palette are [`hdl/nes_frame_buffer.sv`](hdl/nes_frame_buffer.sv) and
[`hdl/nes_palette.sv`](hdl/nes_palette.sv) (generic RTL).

Cartridges: mappers 0, 1, 2, 3, 4, 5 (MMC5) and 7. The block RAM sets the size limit: a PRG ROM of up to 256 KB and a
CHR ROM of up to 128 KB (256 KB + 128 KB fills 136 of the 140 tiles with the frame buffers and the console's RAMs).

The core's benches run from [`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md);
`make nes_mapper5_check` there is the MMC5 bench.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 59.5 Hz, the 256 x 240 frame doubled and centred, 4 bits a colour |
| HPH OUT, LINE OUT | Sound: the APU's mix minus its average (DC blocker, about 1 Hz), 16 bits at 48.83 kHz, the same on both channels, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) |
| BTNU / BTND / BTNL / BTNR | Pad Up / Down / Left / Right |
| SW0 / SW1 (up = pressed) | Pad A / B |
| SW6 / SW7 (up = pressed) | Pad Select / Start |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration) instead of the D-pad's Up and Down, and the LEDs show the level as a bar |
| SW2-SW4 | Not used (until 2026-12-08 SW3-SW2 were the volume) |
| BTNC | Reset |
| LD0 | Blinks every 30 NES frames (about once a second) |
| LD2 | The audio codec is set up (every I2C write acknowledged) |
| LD3 | The codec never answered (three attempts); should stay off |
| LD7 | MMCM locked |

The codec's MCLK is the 25 MHz clock (512 x fs, no codec PLL), so fs = 48.83 kHz. Its headphone and line outputs are
fixed at 0 dB; the level is set in the FPGA (SW5 and BTNU / BTND, above). Not modelled: the MMC5's own sound
channels (Castlevania III US does not use them) and player 2.

## Board test

With `Castlevania III - Dracula's Curse`, built with `make bit NES_ROM=<path to the .nes>`:

1. All switches (SW0-SW7) down (the volume at its quietest). Monitor on VGA, headphones in HPH OUT, PROG USB to the
   host, power on.
2. `make program`.
3. LD7 on, LD0 blinking about once a second, LD2 on, LD3 off.
4. The intro: a film strip with sprocket holes down both sides scrolls up; after about ten seconds Dracula's castle
   appears in a frame. Music plays in both ears; with SW5 up, BTNU raises it and BTND lowers it (3 dB a press, the LEDs a bar).
5. SW7 up, then down (Start): the title / game-start screens.
6. In play: the D-pad buttons move Trevor; SW0 up, then down (A): he jumps; SW1 (B): he attacks.
7. BTNC: back to the intro.
