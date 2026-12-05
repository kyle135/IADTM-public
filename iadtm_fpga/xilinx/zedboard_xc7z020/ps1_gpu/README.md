# PS1 GPU demo on the ZedBoard

The [PS1](../../../../iadtm_ip/units/consoles/ps1/README.md) GPU alone (`ps1_gpu`, `ps1_vram`, `ps1_gpu_scanout`; no
CPU) on the ZedBoard's programmable logic. After reset, a command ROM is played into the GPU's bus port. The GPU draws
a 320 x 240 scene into VRAM, and its scan-out shows the display area on the board's 12-bit VGA port.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-05): the monitor shows the scene as the reference model draws it. Simulation: the RTL's VGA frame matches the reference model pixel for pixel |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); Verilator 5.052 for `make sim` |
| Top level | [`hdl/ps1_gpu_zedboard_top.sv`](hdl/ps1_gpu_zedboard_top.sv) |
| Constraints | [`syn/ps1_gpu_zedboard.xdc`](syn/ps1_gpu_zedboard.xdc) |
| Clock | 25 MHz from the shell's [`zedboard_clk_rst`](../hdl/zedboard_clk_rst.sv) (MMCM, 100 MHz x 10 / 40), for both the GPU and the scan-out |
| Resources | 4,769 LUTs (9%), 2,599 flip-flops, 129 / 140 block RAM tiles (92%: VRAM 128), 38 DSPs |
| Timing | Setup slack 3.5 ns, hold 0.12 ns at 25 MHz. The worst path (36 ns, 58 logic levels) runs from the GPU's state into its texture UV arithmetic, so the GPU would need pipelining to reach the PS1's 33.87 MHz |

## Build and run

```sh
make sim        # The ROM, the Verilator bench, and a pixel-for-pixel check against the reference model
make bit        # The ROM, then synthesis, place and route, bitstream
make program    # Load it over the J17 ("PROG") USB-JTAG port
```

[`sw/ps1_gpu_scene.py`](sw/ps1_gpu_scene.py) holds the scene and writes `build/ps1_gpu_rom.hex` and
`build/ps1_gpu_rom.svh`. `build/` is not committed.

`make sim` runs [`hvl/ps1_gpu_zedboard_tb.sv`](hvl/ps1_gpu_zedboard_tb.sv). The bench waits for the ROM to be played,
checks the VGA timing, and saves one frame's 640 x 480 pins to `build/frame.hex`. The script then plays the same ROM
through the reference model's GPU (`ps1_mips_ref.Gpu`, the one the PS1 trace benches check `ps1_gpu` against). It
works out the picture the board should show and fails on any pixel that differs. It also writes
`build/ps1_gpu_expect.ppm` and `build/ps1_gpu_capture.ppm` to look at.

## How it works

- **VRAM is 256 rows**, not 512: 1024 x 256 x 16 bits, 128 RAMB36. The PS1's 1 MB would need 256 tiles, and the
  XC7Z020 has 140 (`HW-020`). `ps1_gpu` takes `VRAM_ROWS = 256`; rows wrap at 256. The scene, its texture (at
  (640, 0)) and its CLUT (at (0, 248)) all stay above row 256.
- **The ROM player.** Each ROM word is `{wait, gp1, data}`. A GP1 word is written at once. Before a GP0 word the
  player reads GPUSTAT until bit 25 is set (FIFO not full; the ROM sets DMA direction 1 first). For a word marked
  wait, it also waits for bit 26 (idle). The script marks the first word of each command.
- **Scan-out.** `ps1_gpu_scanout` makes 640 x 480 at 60 Hz. It shows the GP1(05h) display start and the GP1(08h)
  width, with 320-pixel lines doubled across and 240-line modes doubled down. The ZedBoard uses the top 4 of each
  5-bit channel.

The scene covers each kind of drawing the GPU has:

- a shaded background quad
- a tilted textured quad and three raw textured rectangles: a 16 x 16 4-bit texture repeated by the texture window,
  with transparent corners
- a shaded triangle and a flat quad
- semi-transparent rectangles, modes 0 and 1
- five fills
- a polyline frame, a star of shaded lines and a flat line

Dithering is on.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 60 Hz (25 MHz pixel clock, 31.25 kHz), 4 bits per colour |
| BTNC | Reset: clears the GPU and plays the ROM again |
| LD0 | Blinks about once a second (30 VSYNCs on, 30 off) |
| LD1 | The ROM has been played |
| LD2 | GPUSTAT idle when the player last read it (on once the scene is drawn) |
| LD7 | MMCM locked |
| SW0-SW7, other buttons | Not used |

## Board test

1. All switches (SW0-SW7) down. Monitor on VGA, PROG USB to the host, power on.
2. `make program`.
3. LD7 on, LD1 on, LD2 on, LD0 blinking about once a second.
4. The monitor shows `build/ps1_gpu_expect.ppm`:
   - a navy-to-plum background inside a yellow frame
   - a tilted quad of rainbow diamonds, top left, with a brighter green patch where the mode 1 rectangle adds to it
   - three diamond sprites below it, with the background showing through their corners
   - a red-green-blue triangle, top right
   - a dark teal square under a pale rectangle, crossed by a white line
   - a star of coloured lines, bottom right
   - five bars along the bottom
5. Press BTNC: the picture goes black for a moment, then comes back the same.

Result on 2026-12-05: the picture matched `build/ps1_gpu_expect.ppm`, with gaps between the five bars. The LEDs and
BTNC were not reported.
