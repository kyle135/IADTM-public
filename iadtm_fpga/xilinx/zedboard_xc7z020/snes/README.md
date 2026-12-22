# SNES on the ZedBoard

![SNES on the ZedBoard: block diagram](doc/snes_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [SNES core](../../../../iadtm_ip/units/consoles/snes/README.md) on the ZedBoard's programmable logic, using
`snes_board` from the [QMTECH EP4CGX150 build](../../../altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md). The
line-doubled picture goes to the board's 12-bit VGA port and the board's buttons and switches act as pad 1. Cartridges
of up to 4 MB (LoROM or HiROM) come from an SD card in a Digilent PmodSD (JA) into the Zynq PS's DDR, and are read
through a 64 KB cache in block RAM; the processing system is used for nothing but its DDR. Without a card image a
built-in 32 KB ROM runs.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-04) for the block-RAM cartridge: the demo, three third-party test ROMs built in, and one loaded from the SD card; picture and every pad button. PS DDR cartridge Hardware Verified 2026-12-06: Super Mario World from the SD card. Sound Hardware Verified 2026-12-06. USB controller (2026-12-09): the D-pad moves the demo's square on the board. 2026-12-16 build (setup slack 12.21 ns, hold 0.051 ns): Super Mario World from the SD card (LD6) with its music, played with a USB controller, and the SW5 volume; a second controller not tried |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/snes_zedboard_top.sv`](hdl/snes_zedboard_top.sv), with [`hdl/snes_sd_loader.sv`](hdl/snes_sd_loader.sv), [`hdl/snes_ddr_cart.sv`](hdl/snes_ddr_cart.sv) and the shared [`../hdl/zedboard_ps7_hp0.sv`](../hdl/zedboard_ps7_hp0.sv) |
| Constraints | [`syn/snes_zedboard.xdc`](syn/snes_zedboard.xdc) |
| Master clock | 100 MHz x 47.25 / 5 / 44 = 21.4773 MHz (MMCM, VCO 945 MHz) |
| Resources | 12,289 LUTs (23%), 112 / 140 block RAM tiles (80%), 5 DSPs, the PS7 (2026-12-09 build, with the USB controllers) |
| Timing | Setup slack 12.2 ns, hold 0.051 ns |

## Build and run

```sh
make bit                       # The demo ROM, then synthesis, place and route, bitstream (only if timing is met)
make bit SNES_ROM=<path>       # The same with a LoROM image of up to 32 KB built in
make program                   # ps7_init (the DDR), the bitstream, ps7_post_config: xsdb over J17 ("PROG")
make sd_check                  # The SD loader against a modelled card (Verilator)
make cart_check                # The DDR cartridge's cache against a modelled HP port
make sys_check SYS_ROM=game.sfc [SYS_FRAMES=350]  # A whole ROM through the cache from a modelled DDR
python3 sw/snes_sd_image.py game.sfc game.img     # A card image of a ROM of up to 4 MB
```

`make program` runs the shared [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) with xsdb and the ZedBoard
`ps7_init.tcl` that Vivado ships (`data/embeddedsw/sample_sdt/zed/sdt`): the PS's DDR controller is set up only by
the PS, so a bitstream loaded without it can never read the cartridge (LD4-LD2 then show 7). The PS setup is lost at
power-off: run `make program` again after each power cycle. The boot-mode jumpers should select JTAG, or the
ZedBoard's own SD slot should hold no bootable card.

The core's own benches run from [`iadtm_ip/units/consoles/snes`](../../../../iadtm_ip/units/consoles/snes/README.md)
and the board benches from the QMTECH build (`make check` in each).

Without `SNES_ROM`, the built-in cartridge is the original demo from the QMTECH build's `sw/snes_demo_rom.py`: eight
color bars and a gray square moving across them, with a 1 kHz tone.

## ROMs from the SD card

After every reset (power-up or BTNC) [`snes_sd_loader`](hdl/snes_sd_loader.sv) reads the card in JA while the SNES
is held in reset. If block 0 holds the image marker, it copies blocks 1-N into the PS DDR through
[`snes_ddr_cart`](hdl/snes_ddr_cart.sv) and the SNES starts on that ROM; otherwise the built-in ROM runs. At the
2.68 MHz data clock a 512 KB ROM takes about 1.7 seconds and 4 MB about 13. Nothing is written to the card.

The card is written raw with an image from [`sw/snes_sd_image.py`](sw/snes_sd_image.py): block 0 is the marker
(`IADTMSNS`, a HiROM flag, the length in blocks, the SRAM size code from the cartridge header), then the ROM padded
to a power of two (32 KB to 4 MB) the way the cartridge's address lines repeat it, as `snes_load.py` does for the
QMTECH board. The script removes a copier header and picks LoROM or HiROM from the internal header (`--lorom` /
`--hirom` to override). Images from before the SRAM byte existed (128 KB, byte 11 zero) still load, without SRAM.
Writing the image erases the card's partition table and filesystem:

```sh
python3 sw/snes_sd_image.py game.sfc build/sd_images/game_sd.img
sudo dd if=build/sd_images/game_sd.img of=/dev/sdX bs=512 conv=fsync     # check sdX first
```

## The cartridge in the PS DDR

[`snes_ddr_cart`](hdl/snes_ddr_cart.sv) keeps the ROM at DDR `0x1000_0000` (up to `0x103F_FFFF`) and reaches it
through the PS's S_AXI_HP0 port (AXI3, 64 bits), clocked by the SNES master clock so there is no clock crossing in
the PL. The PS7 primitive is instantiated directly by [`zedboard_ps7_hp0`](../hdl/zedboard_ps7_hp0.sv), shared with
the other ZedBoard tops that use the DDR (the PS1 keeps its memories at `0x0100_0000`-`0x0147_FFFF`).

- Loading: the SD loader's bytes are gathered eight at a time into single-beat 64-bit writes. The SNES is held in
  reset until the last write is answered.
- Reading: a 64 KB direct-mapped cache of 32-byte lines in block RAM answers a hit a clock after the address appears,
  as the built-in ROM did. A miss fetches the line with one 4-beat burst. The core's `i_cart_rdy` holds the CPU's bus
  cycle at its last clock (or a DMA slot at its latch) until the byte is there, so a miss only makes that access slower.
- Errors: a write or read that the HP port does not take within 2^20 clocks (49 ms), or answers with an error, lights
  LD4-LD2 as 7. The usual cause is a bitstream loaded without `ps7_init`.
- SRAM: the size the image's marker gives, up to 32 KB of block RAM; it is lost at power-off.

`make cart_check` runs the cache against a model of the HP port with random handshakes and a 6-24 clock read latency:
256 KB loaded at the SD loader's fastest rate and found intact in the model, 20,000 reads made as the core makes them
with every byte checked whenever ready is high, a reload after reset with no stale byte, and a dead port timing out.
`make sys_check` runs a whole ROM from that model through the cache with `snes_board`. With Super Mario World
(512 KB LoROM, 2 KB SRAM) every frame dumped from 50 to 350 (the "Nintendo Presents" screen and the title) is
bit-identical to a run of the same core reading the ROM at once (`snes_rom_tb`), with 4,240 line fills that held
the core for 96,581 clocks in all (0.077% of the time, about 23 clocks a fill) and no AXI
fault.

The loader's command sequence is that of `iCESugar_sd_reader`'s `sd_reader` (Hardware Verified): CMD0, CMD8, ACMD41,
then CMD58 (SD v2) or CMD16 (v1), and CMD17 per block, with byte addresses on standard-capacity cards and block
addresses on SDHC/SDXC. The SPI clock is 250 kHz during setup and 2.68 MHz for the data. `make sd_check` runs it
against a card model with an SDHC card and a LoROM image, a v1 card and a HiROM image, and a card without the marker
(only block 0 read, nothing written).

The built-in ROM has no SRAM.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: the core's 5 bits per color, top 4 bits used; 512 wide, 31.49 kHz, 60.10 Hz |
| BTNU / BTND / BTNL / BTNR | Pad 1 Up / Down / Left / Right |
| SW0, SW1, SW2, SW3, SW4, SW7 (up = held) | Pad 1 A, B, X, R, L, Start. Y and Select are on the USB controllers only (Select was SW6 until 2026-12-21; before 2026-12-08, R was SW5 and SW3-SW2 the volume) |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration) instead of the pad's Up and Down, and the LEDs show the level as a bar |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look, and the dark lines swap every frame (`ALTERNATE`, since 2026-12-21: nearer to real interlace, with a 30 Hz flicker); the timing does not change. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up too, the buttons and LEDs are the volume's. Added 2026-12-21: simulated only, no bitstream built with it yet |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style USB controllers through [`../hdl/zedboard_usb_pad.sv`](../hdl/zedboard_usb_pad.sv), beside the buttons and switches: every button is the SNES button of the same name, Y included. A single controller is player 1 in either socket; with two, the top socket is player 1 and the bottom one player 2 |
| HPH OUT, LINE OUT | Sound: the DSP's 16-bit stereo samples (32 kHz) through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) at 41.95 kHz, MCLK the master clock; the codec's outputs at 0 dB |
| BTNC | Reset: reads the SD card again, then starts the SNES |
| JA1-JA4 | Digilent PmodSD: CS, MOSI, MISO (pull-up), SCLK |
| LD0 | Blinks every 30 frames (about once a second) |
| LD1 | A line ran out of time (sticky); should stay off |
| LD4-LD2 | Error code, binary, LD4 high: 0 none; SD: 1 CMD0 (no card), 2 CMD8, 3 ACMD41, 4 CMD58/CMD16, 5 CMD17, 6 data token; 7 the DDR did not answer (no `ps7_init`?) or answered an error |
| LD5 | The card works but holds no ROM image (built-in ROM runs) |
| LD6 | A ROM was loaded from the card |
| LD7 | MMCM locked |

Pad 1 is a model of a standard pad's shift register: the latch loads the buttons, each rising pin clock shifts the
next one out, and the four ID bits read high. Pad 2 is the same register with the second USB controller's buttons, or
nothing pressed.

Not connected: the UART loader (the ZedBoard's USB-UART is on the PS side, so the loader input is held idle), the
SDRAM (none on the PL side; Vivado removes the SDRAM controller and its 43 MHz clock), and the 1-bit audio streams
(`snes_board`'s `o_sample_l` / `o_sample_r` go to the codec instead). The codec's ready and error flags have no LED
left.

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

Result on 2026-12-04 (block-RAM cartridge): steps 1-4 as above (with a card in JA before the loader existed). Step 5
with `Perspective` (below): LD6, LD7 and LD0 as expected, picture and controls right.

The PS DDR cartridge (2026-12-05). Its test:

1. All switches down, boot-mode jumpers on JTAG, monitor on VGA, PROG USB to the host, power on; JA empty.
2. `make program`: xsdb prints `ps7_init done`, `programmed the PL`, `ps7_post_config done`.
3. The demo as in steps 3-4 above (the DDR is not used yet).
4. A card with `sw/snes_sd_image.py` of a ROM over 128 KB (e.g. Super Mario World) in JA, BTNC: a pause of a second
   or two (512 KB), then LD6 and LD7 on, LD5-LD1 off, and the game runs. LD4-LD2 at 7 means the DDR did not answer.

Result on 2026-12-06: Super Mario World (512 KB LoROM, 2 KB SRAM) ran from the card (step 4).

Sound (2026-12-06). Its test:

1. All switches down, headphones (quietly) in HPH OUT, `make program`; JA empty.
2. The demo's 1 kHz tone in both ears, quiet; SW5 up and BTNU pressed: louder each press (3 dB), the LEDs a growing bar; BTND quieter; SW5 down.
3. Switches back down, the SMW card in JA, BTNC: the "Nintendo Presents" chime, then the title music.
4. The other jack (LINE OUT): the same sound.

Result on 2026-12-06: sound working on the board (reported by the user; the steps were not reported one by one).

## Third-party test ROMs

Any LoROM image of up to 32 KB can be built in with `make bit SNES_ROM=<path>`, and any image of up to 4 MB loaded
from the card (without coprocessors: no SA-1, Super FX, DSP-1 and the like). To keep several builds side by side, give each its own build directory:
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

- A faster SD data clock (the loader runs at 2.68 MHz; 4 MB takes about 13 s), and SRAM saved to the card.
- Choosing among several ROMs on one card (a FAT file system, or several images).
