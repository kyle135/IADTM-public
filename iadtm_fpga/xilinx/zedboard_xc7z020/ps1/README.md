# PS1 on the ZedBoard

The whole [PS1](../../../../iadtm_ip/units/consoles/ps1/README.md) on the ZedBoard: the CPU, the GPU and the SPU in the
programmable logic. Main RAM, BIOS and sound RAM are in the Zynq PS's DDR, reached over the PS's `S_AXI_HP0` port. A
small demo program runs as the BIOS. It draws a picture with the GPU and plays a four-chord arpeggio on two SPU voices
through the ADAU1761 codec.

| Field | Value |
| --- | --- |
| Status | **Hardware verified (2026-12-06):** the monitor shows the demo's picture, the tune plays, and the LEDs read as the board test expects. `make sim` passes: the whole top against a modelled DDR with random latency |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program`; Verilator 5.052; MIPS binutils (`mips-linux-gnu-`) for the demo |
| Top level | [`hdl/ps1_zedboard_top.sv`](hdl/ps1_zedboard_top.sv) |
| Constraints | [`syn/ps1_zedboard.xdc`](syn/ps1_zedboard.xdc) |
| Clocks | [`hdl/ps1_zedboard_clk.sv`](hdl/ps1_zedboard_clk.sv): one MMCM, 100 MHz x 40.625 / 4 = VCO 1015.625 MHz. PS1 and HP0 33.854 MHz (/30); codec MCLK 22.569 MHz (/45); VGA 25.155 MHz (/40.375) |
| Resources | 26,591 LUTs (50%), 15,551 flip-flops, 140 / 140 block RAM tiles (VRAM 128), 114 DSPs |
| Timing | PS1 clock: setup slack 2.62 ns, hold 0.024 ns at 33.854 MHz (Fmax 37.2 MHz). VGA and codec clocks: 19.1 ns and 36.6 ns of setup slack |

## Build and run

```sh
make demo       # The demo program: build/ps1_zed_demo.bin (and .hex for the bench)
make sim        # The bench: build/sim/frame.png (one VGA frame) and build/sim/audio.wav
make bit        # Synthesis, place and route, bitstream
make program    # ps7_init, the demo into the DDR, the bitstream (xsdb over J17)
```

`build/` is not committed.

`make program` runs the ZedBoard's shared [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl). It sets up the PS (clocks,
DDR) with Vivado's ZedBoard `ps7_init.tcl`. It then writes `build/ps1_zed_demo.bin` to the BIOS's DDR address
(0120_0000h), loads the bitstream, and turns on the PS-PL level shifters. It is volatile: a power cycle clears it all.

`make sim` runs [`hvl/ps1_zedboard_tb.sv`](hvl/ps1_zedboard_tb.sv). It is built with
[`hvl/zedboard_ps7_hp0_model.sv`](hvl/zedboard_ps7_hp0_model.sv) in place of the PS7: the PS1's AXI memory model, with
random handshake delays, preloaded with the demo as `ps7_program.tcl` would. The bench saves one VGA frame once the
display is on. It collects 6,000 samples as the codec clock takes them, and at least a tenth must be non-silent. A
modelled codec acknowledges every I2C byte, and the codec setup must have finished by the end. It fails on an AXI
error, an SPU frame overrun or a VGA line of the wrong length.

## How it works

- **Memories in the DDR.** `ps1 #(EXT_MEM = 1)` hands main RAM, BIOS and sound RAM to `ps1_ddr`, an AXI3 master on HP0
  (the shared [`../hdl/zedboard_ps7_hp0.sv`](../hdl/zedboard_ps7_hp0.sv)). DDR map: main RAM 0100_0000h, BIOS
  0120_0000h, sound RAM 0140_0000h. The PS1 stays in reset until `ps1_ddr` has cleared its cache tags.
  - `ps1_ddr` keeps a 4 KB direct-mapped cache of sound RAM for the SPU. It is in distributed RAM: VRAM, the CPU's caches
    and TLB, and the GPU take all 140 block RAM tiles.
  - CPU accesses go straight to the DDR, one at a time. The BIOS (kseg1) is never cached on a PS1, so the demo runs
    slowly, but it counts time in vblanks.
- **VRAM is 256 rows** (1024 x 256 x 16 bits, 128 RAMB36), as in [`../ps1_gpu`](../ps1_gpu/README.md).
- **33.854 MHz, 0.04% below a PS1's 33.8688 MHz.** Two one-cycle dividers were the only paths too long for it. They
  now take more cycles:
  - the GPU's edge-slope divide: two cycles per edge, so three more cycles per triangle, matched in the reference model
  - the GTE's RTPS/RTPT divide: four steps inside the command's existing cycle count
- **Audio.** The codec clock is exactly 2/3 of the PS1 clock, so the codec's frame rate (MCLK / 512) is the SPU's
  sample rate, 44.08 kHz, and no sample is dropped or repeated.
  - Each SPU sample is held in a register. A toggle crosses to the codec clock through two flip-flops, and the codec
    side then takes the held sample. It is stable for 768 PS1 clocks.
  - [`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/hdl/adau1761_out.sv) sets the codec up over I2C and
    plays the samples over I2S. SCL and SDA pass through two flip-flops first.
- **Video.** The GPU's 640 x 480 scan-out on its own 25.155 MHz clock (59.9 Hz) on the 12-bit VGA port, 4 bits per
  colour. VRAM is dual-clock, and the scan-out synchronises the display settings it takes from the PS1 clock.

The demo, [`sw/ps1_zed_demo.S`](sw/ps1_zed_demo.S), draws once:

- a navy-to-plum shaded background
- a red-green-blue triangle
- a dotted yellow frame
- four step bars
- a chord square

Then it loops forever. Voice 0 plays an arpeggio of C, Am, F and G, four steps per chord; voice 1 plays each chord's
bass note. Both voices play one looping ADPCM square-wave block. Each step lights its bar yellow, and each chord gives
the square a new colour. A step is 10 vblanks, about a sixth of a second.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 60 Hz, 4 bits per colour |
| HPH OUT (headphone) or LINE OUT | Sound from the ADAU1761 |
| PROG USB (J17) | JTAG: `make program` |
| Boot-mode jumpers | JTAG (or no bootable SD card), so nothing else runs on the PS |
| BTNC | Reset the PS1 and the codec. The DDR keeps the demo, so it starts again |
| LD0 | Blinks about once a second (30 vsyncs on, 30 off) |
| LD1 | The PS1 is out of reset (the PS has released FCLK_RESET0_N and `ps1_ddr` has cleared its cache) |
| LD2 | The codec is set up |
| LD3 | The codec never answered over I2C |
| LD4 | AXI error or timeout in `ps1_ddr` |
| LD5 | An SPU frame overran (sound RAM too slow) |
| LD6 | The audio is not silent (a sample above 1/64 of full scale in the last second) |
| LD7 | MMCM locked |
| SW0 | Up: the LEDs show `ps1_ddr`'s debug byte instead (see below) |
| SW1-SW7, other buttons | Not used |

## Board test

1. All switches (SW0-SW7) down. Boot-mode jumpers on JTAG. Monitor on VGA, headphones or a speaker on HPH OUT (start
   quiet), PROG USB to the host, power on.
2. `make program`. xsdb prints `ps7_init done`, `wrote .../ps1_zed_demo.bin (... bytes) to 0x01200000`, `programmed
   the PL` and `ps7_post_config done`.
3. LEDs: LD7, LD1, LD2 and LD6 on; LD0 blinking about once a second; LD3, LD4 and LD5 off.
4. The monitor shows `build/sim/frame.png` (from `make sim`), except that the lit bar and the square's colour change
   with the tune.
5. The headphones play a repeating C, Am, F, G arpeggio over a bass note, about six notes a second.
6. Press BTNC: the picture blanks for a moment and the tune starts again from C.

What a failure points to:

- LD1 off: `ps1_ddr` is stuck clearing its tags, which should not happen. Check that LD7 is on.
- LD1 off with LD7 on: the PS has not released FCLK_RESET0_N. `ps7_post_config` did not run.
- LD4 on: HP0 did not answer, or answered with an error. Put SW0 up and read the debug byte:

  | LEDs | Meaning |
  | --- | --- |
  | LD7-LD6 | The first error: 1 timeout, 2 error on a read, 3 error on a write; 0 no error |
  | LD5-LD3 | `ps1_ddr`'s state then: 2 read address, 3 read data, 4 write address and data, 5 write response |
  | LD2-LD1 | The access: 0 a CPU or GPU word, 1 an SPU cache fill, 2 an SPU write |
  | LD0 | At least one HP0 transaction has completed |

  ps1_ddr and the PS1 wait for FCLK_RESET0_N, which `ps7_post_config` releases after it turns the PS-PL level shifters
  on. Before that, HP0 does not see the PL's requests.
- LD3 on: the codec did not acknowledge over I2C.
- No picture with LD1 on: the CPU is not running the demo. Check that the `wrote ... to 0x01200000` line appeared.

## Revision history

| Version | Date | Description |
| --- | --- | --- |
| 1.0 | 2026-12-06 | First version: the PS1 at 33.854 MHz with its memories in the PS DDR, the demo, the bench; built and timed, not yet run on the board |
| 1.1 | 2026-12-06 | `ps1_ddr` and the PS1 wait for FCLK_RESET0_N; SW0 shows `ps1_ddr`'s debug byte on the LEDs; picture and sound verified on the board |
| 1.2 | 2026-12-06 | The PS1 includes its DMA controller (`ps1_dma`; the demo does not use it). Built and timed (figures above), `make sim` passes; on the board the picture and sound are as before |
| 1.3 | 2026-12-06 | `ps1_dma` gains chopping, the CPU running between DMA segments and the slice interrupt mode (the demo still uses no DMA). Rebuilt and timed (figures above), `make sim` passes; not yet run on the board |
