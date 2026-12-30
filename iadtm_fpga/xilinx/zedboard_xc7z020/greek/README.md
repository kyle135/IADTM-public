# Greek on the ZedBoard

[Greek](../../../../iadtm_ip/units/consoles/greek/README.md), our own console, on the ZedBoard's programmable logic (no
processing system): the demo from the boot ROM, its picture on the 12-bit VGA port. No sound, no controllers and no
DDR yet.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** for the demo (2026-12-30): loaded over JTAG, its picture seen on a VGA monitor, LD1 and LD2 off |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/greek_zedboard_top.sv`](hdl/greek_zedboard_top.sv) |
| Constraints | [`syn/greek_zedboard.xdc`](syn/greek_zedboard.xdc) |
| Clocks | The board's 100 MHz as it is; the SH-2 moves in every third clock (33.3 MHz) |
| Timing | Met by 0.663 ns, hold 0.030 ns, with `XILINX_IMPL_EXPLORE=1` (the image that was seen); by 0.246 ns without (2026-12-30) |
| Resources | 16,533 LUTs (31%), 9,000 registers (8%), 52 block RAM tiles (37%), 37 DSPs (17%) |

## Build and run

```sh
XILINX_IMPL_EXPLORE=1 make bit   # synthesis, place and route, bitstream (about ten minutes)
make program                     # load it over the J17 ("PROG") USB-JTAG port
make sim                         # Verilator: the board's top for two pictures
```

The boot jumpers JP7 to JP11 are at JTAG (all to GND). The image is lost when the board is switched off. From WSL 2 the
programmer has to be handed over by Windows first: `usbipd bind --busid <id>` once as administrator, then
`usbipd attach --wsl --busid <id>`; `usbipd list` shows it as `0403:6014`.

## What it shows

A dark blue screen with a colour-gradient square and a red box that go left and right, a small striped sprite that goes
up and down, and a see-through green bar that stands still in front of the red box.

| Control or light | Meaning |
| --- | --- |
| BTNC | Reset |
| LD0 | Changes every 30 pictures, about twice a second |
| LD1 | A dot came too late; stays on until reset |
| LD2 | A bus cycle went where nothing is; stays on until reset |
| LD3 | The SH-2 is running |
| LD7 | Out of reset |

VGA has the top four bits of each colour.
