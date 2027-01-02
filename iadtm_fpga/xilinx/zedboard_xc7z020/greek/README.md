# Greek on the ZedBoard

[Greek](../../../../iadtm_ip/units/consoles/greek/README.md), our own console, on the ZedBoard: it plays a recorded fight
with its textures from the board's DDR, on the 12-bit VGA port. The processing system is there for its DDR only. Sound
comes out of the headphone (black) and line-out (green) jacks. USB controllers on a PMOD-USBHOST in JC play the game, and work a recording.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** for the demo without DDR (2026-12-30): its picture seen on a VGA monitor, LD1 and LD2 off. The fight from DDR: loaded over JTAG and its picture seen by the author (2026-12-30), LD1 and LD2 off. With the zoom at 640 x 480: running, LD1 and LD2 stay off (reported by the author, 2026-12-30). Level 1, the hospital, short and long: the same. Level 1 with sound: music and effects heard by the author on the ZedBoard (2026-12-30), LD1 and LD2 off. The longer level 1 with the 64 MB window (CHANGELOG 8.88): running, LD1 and LD2 stay off (reported by the author, 2026-12-31). The game of 8.97, and the 3D pill with the triangle engine in the bitstream (8.99): the same. So with see-through triangles, the pill half of glass (9.00). The sprite engine with flat colour, the line table and dithering (9.08), and the game that uses them (9.12): running, LD1 and LD2 off (2026-12-31). The sprite engine's `STAT_LINE` agrees with its [clock budget](../../../../iadtm_ip/units/graphics/sprite_engine/doc/SPRITE_ENGINE_SPEC.md#10-memory-clocks-and-budget) in 101 scenes (*measured*, 2026-12-31). With the geometry unit in the bitstream, Charon's lift rides (9.17) run smoothly, LD1 and LD2 off (reported by the author, 2026-12-31). In Charon the SH-2 and the 3D hardly slow the sprites, and no line of either engine was late, LD1 and LD2 off; but on the early road the SH-2 took more than a picture's time for 22 of 301 pictures, nearly all with 190 to 200 sprites (*measured*, 2027-01-01). With the triangle engine that passes over hidden dots and the game of 9.27: the title's pill and the road look as before, the lift ride is smooth, LD1 and LD2 off (reported by the author, 2027-01-01). A USB controller may have to be plugged in again after loading. |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/greek_zedboard_top.sv`](hdl/greek_zedboard_top.sv) |
| Constraints | [`syn/greek_zedboard.xdc`](syn/greek_zedboard.xdc) |
| Clocks | The board's 100 MHz as it is; the SH-2 moves in every second clock (50 MHz; until CHANGELOG 9.28 every third, 33.3 MHz). A quarter of it, 25 MHz, for the audio codec |
| Timing | Met by 0.047 ns, hold 0.025 ns, with `XILINX_IMPL_EXPLORE=1 XILINX_IMPL_PLACE=AltSpreadLogic_high` (2027-01-02), with the SH-2's SHAD and SHLD (CHANGELOG 9.79); the tightest path is in the triangle engine's line memory. On the board Charon is smooth with it, built with `SHIFTS=1`, LD1 and LD2 off (reported by the author, 2027-01-02). Before, CHANGELOG 9.54: met by 0.380 ns, hold 0.021 ns, with `XILINX_IMPL_EXPLORE=1 XILINX_IMPL_PLACE=AltSpreadLogic_high` (2027-01-01), with everything up to CHANGELOG 9.54: the SH-2's shorter multiplies, its cache lines of 8 bytes at a time, and 256 MB for the sprite engine. On the board Charon is smooth with it, LD1 and LD2 off (reported by the author, 2027-01-01). Before, CHANGELOG 9.37: met by 0.321 ns, hold 0.037 ns, with `XILINX_IMPL_EXPLORE=1 XILINX_IMPL_PLACE=AltSpreadLogic_high` (2027-01-01), with everything up to CHANGELOG 9.37: the SH-2 that fetches ahead and has no DMA controller, the triangle engine that passes over hidden dots, and its fog; 0.317 ns with `XILINX_IMPL_EXPLORE=1` alone. On the board Charon's road runs smoothly with it, LD1 and LD2 off (2027-01-01). Before, each alone: the SH-2 at 50 MHz that fetches ahead (CHANGELOG 9.31) met by 0.231 ns, hold 0.021 ns, with `XILINX_IMPL_EXPLORE=1 XILINX_IMPL_PLACE=AltSpreadLogic_high`, running on the board: Charon's road is smooth, LD1 and LD2 off; the new engine with the SH-2 at 33.3 MHz met by 0.310 ns, hold 0.035 ns, with `XILINX_IMPL_EXPLORE=1`, five other placements 0.065 to 0.294 ns, running on the board |
| Resources | 26,529 LUTs (50%), 17,741 registers (17%), 111 block RAM tiles (79%), 66 DSPs (30%). Before, CHANGELOG 9.54: 26,259 LUTs (49%), the same registers, block RAM and DSPs. Before that, CHANGELOG 9.37: 26,015 LUTs (49%), 17,737 registers (17%), the same block RAM and DSPs. Before that, each alone: 26,063 LUTs (49%), 17,576 registers (17%), 109 block RAM tiles (78%), 62 DSPs (28%) with the SH-2 that fetches ahead; 27,449 LUTs (52%), 17,513 registers (16%), 111 block RAM tiles (79%), 62 DSPs (28%) with the new engine |

## Build and run

```sh
XILINX_IMPL_EXPLORE=1 make bit   # synthesis, place and route, bitstream (about ten minutes)
make program                     # set up the DDR, write the scene into it, load the bitstream: xsdb over J17 ("PROG")
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/scene640/scene.bin   # the same fight at 640 x 480 (make scene640 there)
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/level1/scene.bin     # level 1, the hospital (make level1 there)
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/game/game.bin        # level 1 to be played (make game there)
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/pill/pill.bin        # the 3D: a pill behind a figure (make pill there)
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/corridor/corridor.bin   # the 3D with textures (make corridor there)
make program SCENE=../../../../iadtm_ip/units/consoles/greek/build/salesman/salesman.bin   # the hero of Charon on show (make salesman there)
make send SCENE=<as above>       # the same over Ethernet, in about two seconds: Greek keeps its bitstream. Without the loader on the board it starts that first, with BIT=<bitstream>
make send_bit BIT=<bitstream> SCENE=<as above>   # the bitstream too, over Ethernet; about 1.5 s; SCENE= for the bitstream alone
make boot BIT=<bitstream> SCENE=<as above>   # build/boot/BOOT.BIN for an SD card in J12: the board starts the game without a PC, and make send works at once. In QEMU only so far
make reset_check TIMES=1000      # a test program is loaded so many times while it writes to the DDR: does a reset in the middle do harm? After make loader BIT=<bitstream>; the game has to be loaded again
make measure_board               # how much the SH-2 and the 3D slow the sprites in Charon (3 minutes; over Ethernet, JTAG=1 for the cable on J17, which takes 3 to 11 minutes to load); then it can be played, and
make measure_read                # tells what it has counted by then. The game has to be loaded again after it
make budget_board                # the sprite engine's own count of its clocks against its budget (two minutes on the board, over Ethernet like the two above, then some minutes of the PC's); the game has to be loaded again after it
make sim                         # Verilator: the board's top with the demo, the switches and the buttons
make bit PROGRAM=demo            # the first demo instead, all on chip
```

What goes into the DDR is packed first and unpacked on the board ([`../unpack`](../unpack/README.md)): Charon's 60 MB are 14 MB then, loaded in
three minutes. `PACK=0` sends the files as they are.

The boot jumpers JP7 to JP11 are at JTAG (all to GND). The image is lost when the board is switched off. From WSL 2 the
programmer has to be handed over by Windows first: `usbipd bind --busid <id>` once as administrator, then
`usbipd attach --wsl --busid <id>`; `usbipd list` shows it as `0403:6014`.

## What it shows

With the pill: a large one, half of glass with beads in it, tumbles behind a figure, six small ones go round both, and two searchlights sweep over them. A changes the 3D between 320 x 240 and 640 x 480, B makes the glass solid or clear, Start stops it.

With the corridor: a walk along 72 m of the hospital, whose staff comes the other way. The cross (or BTNL and BTNR, to turn) walks and turns by oneself, Start goes back to being led; A changes the corridor between 320 x 240 and 640 x 480, B calls five times the staff, or sends them away.

A fight of 72 seconds on a road at night, which fades out and starts again; or level 1, 9 minutes 22 seconds in a hospital. With `PROGRAM=demo`: a dark blue screen with a colour-gradient square and a red box that go left and right, a small striped sprite that goes
up and down, and a see-through green bar that stands still in front of the red box.

| Control or light | Meaning |
| --- | --- |
| BTNC | Reset |
| USB controller (iCESugar PMOD-USBHOST in JC, either socket): SNES style, Xbox style, or GameCube style (0079:0006) | The game: the cross walks, Y, B, A and X shoot left, down, right and up, Start holds it. A recording: Start: stop the recording and let it go on. Left, Right: 10 seconds back, on. L, R: a minute back, on. Select: from the beginning |
| BTNL, BTNR, SW7 | Left, Right and Start of the same pad |
| SW6 up + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv)), 3 dB a step; it begins at a sixteenth (-24 dB, eight steps below full). The LEDs show it as a bar |
| SW5 up + BTNU / BTND | Every second line darker, for an interlaced look ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv)), 16 steps; the timing doesn't change. The LEDs show it as a bar. With SW6 up too the buttons are the volume |
| SW4 up | No dithering: the low four bits of each colour are dropped, to compare. Down, a colour between two of the VGA port's 16 levels is a pattern of both ([`zedboard_dither`](../hdl/zedboard_dither.sv)), so that glows and shadows have no bands |
| LD0 to LD7 below | Only with SW5 and SW6 down |
| LD0 | Changes every 30 pictures, about twice a second |
| LD1 | A dot came too late; stays on until reset |
| LD2 | A bus cycle went where nothing is, or the DDR answered with an error; stays on until reset |
| LD3 | The SH-2 is running |
| LD4 | The audio codec is set up |
| LD5 | The audio codec never answered |
| LD6 | A USB controller is there |
| LD7 | Out of reset; off if the DDR was never set up (`make program`) |

SW5 and SW6 are the other way round than on this board's other consoles, where SW5 is the volume.

VGA has the top four bits of each colour.
