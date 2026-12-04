# SNES on the ZedBoard

The [SNES core](../../../../iadtm_ip/units/consoles/snes/README.md) on the ZedBoard's programmable logic (no
processing system), using `snes_board` from the [QMTECH EP4CGX150 build](../../../altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md).
The line-doubled picture goes to the board's 12-bit VGA port, the cartridge is a 128 KB ROM in block RAM, filled at
reset from an SD card in a Digilent PmodSD (JA) when the card holds a ROM image, and the board's buttons and switches
act as pad 1.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-04): the demo, three third-party test ROMs built in, and one loaded from the SD card; picture and every pad button |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/snes_zedboard_top.sv`](hdl/snes_zedboard_top.sv), with [`hdl/snes_sd_loader.sv`](hdl/snes_sd_loader.sv) |
| Constraints | [`syn/snes_zedboard.xdc`](syn/snes_zedboard.xdc) |
| Master clock | 100 MHz x 47.25 / 5 / 44 = 21.4773 MHz (MMCM, VCO 945 MHz) |
| Resources | 10,556 LUTs (20%), 111.5 / 140 block RAM tiles (80%), 3 DSPs |
| Timing | Setup slack 17.5 ns, hold 0.018 ns at 21.477 MHz |

## Build and run

```sh
make bit                       # The demo ROM, then synthesis, place and route, bitstream (only if timing is met)
make bit SNES_ROM=<path>       # The same with a LoROM image of up to 32 KB built in
make program                   # Load it over the J17 ("PROG") USB-JTAG port
make sd_check                  # The SD loader against a modelled card (Verilator)
python3 sw/snes_sd_image.py game.sfc game.img     # A card image of a ROM of up to 128 KB
```

The core's own benches run from [`iadtm_ip/units/consoles/snes`](../../../../iadtm_ip/units/consoles/snes/README.md)
and the board benches from the QMTECH build (`make check` in each).

Without `SNES_ROM`, the built-in cartridge is the original demo from the QMTECH build's `sw/snes_demo_rom.py`: eight
color bars and a gray square moving across them (its 1 kHz tone is not heard: audio is not connected yet).

## ROMs from the SD card

After every reset (power-up or BTNC) [`snes_sd_loader`](hdl/snes_sd_loader.sv) reads the card in JA while the SNES
is held in reset. If block 0 holds the image marker, it copies blocks 1-256 into the 128 KB ROM (about half a second)
and the SNES starts on that ROM; otherwise the built-in ROM is left untouched and runs. Nothing is written to the card.

The card is written raw with an image from [`sw/snes_sd_image.py`](sw/snes_sd_image.py): block 0 is the marker
(`IADTMSNS`, a HiROM flag, the length in blocks), then the ROM mirrored to 128 KB. The script removes a copier header
and picks LoROM or HiROM from the internal header (`--lorom` / `--hirom` to override). Writing the image erases the
card's partition table and filesystem:

```sh
python3 sw/snes_sd_image.py Perspective.sfc build/sd_images/perspective_sd.img
sudo dd if=build/sd_images/perspective_sd.img of=/dev/sdX bs=512 conv=fsync     # check sdX first
```

The loader's command sequence is that of `iCESugar_sd_reader`'s `sd_reader` (Hardware Verified): CMD0, CMD8, ACMD41,
then CMD58 (SD v2) or CMD16 (v1), and CMD17 per block, with byte addresses on standard-capacity cards and block
addresses on SDHC/SDXC. The SPI clock is 250 kHz during setup and 2.68 MHz for the data. `make sd_check` runs it
against a card model with an SDHC card and a LoROM image, a v1 card and a HiROM image, and a card without the marker
(only block 0 read, nothing written).

Cartridge SRAM (battery saves) is off for an SD ROM, as for the built-in one.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: the core's 5 bits per color, top 4 bits used; 512 wide, 31.49 kHz, 60.10 Hz |
| BTNU / BTND / BTNL / BTNR | Pad 1 Up / Down / Left / Right |
| SW0-SW7 (up = held) | Pad 1 A, B, X, Y, L, R, Select, Start |
| BTNC | Reset: reads the SD card again, then starts the SNES |
| JA1-JA4 | Digilent PmodSD: CS, MOSI, MISO (pull-up), SCLK |
| LD0 | Blinks every 30 frames (about once a second) |
| LD1 | A line ran out of time (sticky); should stay off |
| LD4-LD2 | SD error code, binary, LD4 high: 0 none, 1 CMD0 (no card), 2 CMD8, 3 ACMD41, 4 CMD58/CMD16, 5 CMD17, 6 data token |
| LD5 | The card works but holds no ROM image (built-in ROM runs) |
| LD6 | A ROM was loaded from the card |
| LD7 | MMCM locked |

Pad 1 is a model of a standard pad's shift register: the latch loads the buttons, each rising pin clock shifts the
next one out, and the four ID bits read high. Pad 2 reads as nothing pressed.

Not connected: the UART loader (the ZedBoard's USB-UART is on the PS side, so the loader input is held idle), the
SDRAM (none on the PL side; Vivado removes the SDRAM controller and its 43 MHz clock), and audio.

`snes_board` sets the core's `CART_LAT` to 3, so the CPU waits long enough after a DMA burst for the ROM's answer
(one clock from block RAM, up to three from the QMTECH board's SDRAM); without it a CPU read ending as HDMA lets go
got the last HDMA byte, which crashed `Mode7HDMA` on this board.

## Board test

1. All switches (SW0-SW7) down. Monitor on VGA, PROG USB to the host, power on; JA empty or a card without an image.
2. `make program`.
3. LD7 on, LD0 blinking, LD1 off (and LD2 with JA empty, LD5 with a card without an image); eight color bars with a
   gray square creeping right.
4. BTNR speeds the square up, BTNL slows and reverses it, BTNU and BTND move it; BTNC starts it over.
5. Write a ROM image to a card, put it in the PmodSD, press BTNC: LD6 and LD7 on, LD5-LD1 off, the card's ROM runs.

Result on 2026-12-04: steps 1-4 as above (with a card in JA before the loader existed). Step 5 with `Perspective`
(below): LD6, LD7 and LD0 as expected, picture and controls right.

## Third-party test ROMs

Any LoROM image of up to 32 KB can be built in with `make bit SNES_ROM=<path>`, and any image of up to 128 KB loaded
from the card. To keep several builds side by side, give each its own build directory:
`make bit SNES_ROM=RotZoom.sfc BUILD_DIR=$PWD/build/RotZoom`, then `make program BUILD_DIR=$PWD/build/RotZoom`. The
ROMs are not stored here.

From [PeterLemon/SNES](https://github.com/PeterLemon/SNES), run on 2026-12-04:

| ROM | How | What it shows | Pad | Result |
| --- | --- | --- | --- | --- |
| `PPU/Mode7/RotZoom` | Built in | Mode 7 race-track map | D-pad scrolls, L/R rotate, A/B zoom | Picture right; every control works |
| `PPU/Rings` | Built in | Two layers of rings | D-pad moves BG1; X/B and Y/A move BG2 | Picture right; every control works |
| `PPU/HDMA/Mode7HDMA` | Built in | Mode 7 floor in perspective, per-line matrix by HDMA | Left/Right scroll | Garbage before the `CART_LAT` fix; right after it |
| `PPU/Mode7/Perspective` (128 KB) | SD card | Mode 7 in perspective (HDMA) | D-pad moves, L/R rotate, Y/A and X/B move the centre | Picture and controls right |

RotZoom and Rings were run before the `CART_LAT` fix (they use no HDMA); Mode7HDMA and Perspective after it.
Between them these exercise all twelve pad buttons, Mode 7, HDMA and the auto joypad read.

## Next

- Audio through the ZedBoard's ADAU1761 codec, as a board module fed by the core's 16-bit samples.
- Cartridges over 128 KB (the PS DDR, with a cache or wait states in front of it).
- Choosing among several ROMs on one card (a FAT file system, or several images).
- A real pad on a Pmod port.
