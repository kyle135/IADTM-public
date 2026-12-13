# adau1761

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Stereo playback through an Analog Devices ADAU1761 codec, the audio chip on the ZedBoard.
`adau1761_out` sets the codec up over I2C (through [`i2c_master`](../i2c/README.md)), then
sends it 16-bit samples over I2S. No PS, no AXI, no codec PLL.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-05): the ZedBoard TG-16 plays its stereo sound through the board's ADAU1761. Simulation Verified against a behavioural codec (69 checks, with the PLL mode added 2026-12-06 for the TurboDuo; the PLL mode is not yet run on the board); first used by the [ZedBoard TG-16](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md) |
| Top level | [`hdl/adau1761_out.sv`](hdl/adau1761_out.sv) |
| Bench | [`hvl/adau1761_out_tb.sv`](hvl/adau1761_out_tb.sv) |

## Interface

| Port | Use |
| --- | --- |
| `i_clk`, `i_rst_n` | The clock is also the codec's MCLK: the board forwards it (an ODDR) |
| `i_left`, `i_right` | Signed 16-bit samples, read every clock |
| `o_bclk`, `o_lrclk`, `o_sdata` | I2S to the codec (the FPGA is the master); `o_sdata` goes to DAC_SDATA (GPIO0) |
| `o_scl_oen`, `i_scl`, `o_sda_oen`, `i_sda` | Open-drain I2C: 0 pulls the line low |
| `o_ready` | Every setup write was acknowledged |
| `o_error` | Three attempts were not acknowledged |

| Parameter | Default | Use |
| --- | --- | --- |
| `WAIT_CLKS` | 262,144 | Clocks after reset before the first write (12 ms at 21.5 MHz) |
| `SCL_DIV` | 128 | Clocks per SCL half (84 kHz at 21.5 MHz) |
| `I2C_ADDR` | `7'h3B` | `0111 0 ADDR1 ADDR0`; the ZedBoard top drives both address pins high |
| `FRAME_CLKS` | 512 | Clocks a frame (fs = `i_clk` / `FRAME_CLKS`); must be 512 without the PLL |
| `PLL_ENA` | 0 | The codec's core from its fractional PLL at 1024 x fs |
| `PLL_X`, `PLL_R`, `PLL_N`, `PLL_M` | 1, 4, 100, 487 | The PLL: MCLK / (X + 1) x (R + N / M) = 1024 x MCLK / `FRAME_CLKS`, MCLK / (X + 1) at most 13.5 MHz (the Linux driver's `adau_calc_pll_cfg`); the defaults are the TurboDuo's: 21.477 MHz, `FRAME_CLKS` 487, fs 44,101 Hz |
| `HP_VOL` | 0 | Headphone volume in dB, -57 to +6 in 1 dB steps (R29/R30 bits 7:2 = 57 + `HP_VOL`); the line outputs stay at 0 dB |

## Clocks and data

- MCLK = `i_clk` = 512 x fs, taken straight to the codec core (R0 = `0x03`), so fs =
  `i_clk` / 512: 41.95 kHz from the TG-16's 21.477 MHz.
- BCLK = `i_clk` / 8 (64 bits a frame), LRCLK = `i_clk` / 512, low for the left channel.
  Each word is MSB first, one BCLK after the LRCLK edge: 16 bits, then 16 zeros. LRCLK and
  data change as BCLK falls; the codec samples on the rising edge.
- Each word sent is the rounded mean of the 512 samples of the frame before, a box filter
  that keeps tones above fs / 2 from folding back at full strength.
- With `PLL_ENA` (the ZedBoard TurboDuo): the core runs from the codec's PLL at 1024 x fs,
  fs = `i_clk` / `FRAME_CLKS` (44,101 Hz with 487, one CD audio sample a frame). BCLK keeps
  64 bits a frame; its half periods are `FRAME_CLKS` / 128 clocks rounded down or up (3 or
  4 at 487) so that each frame is exactly `FRAME_CLKS`. The mean is over the frame's
  `FRAME_CLKS` samples (a multiply by 2^25 / `FRAME_CLKS`).

## Setup

21 writes, each 3 bytes after the address: `0x40`, the register's low byte, the value. With
`PLL_ENA`, 23: R0 = `0x0E` (core off, from the PLL, 1024 x fs), the PLL control register
`0x4002` in one write of six bytes (M, N, `{R, X, fractional}`, `0x01` enable: `01 E7 00 64
23 01` for the defaults), `WAIT_CLKS` for it to lock, R0 = `0x0F` (core on), then the rest
from `0x4015` on. The
register map and bit positions come from the Linux driver (`sound/soc/codecs/adau17x1.h`,
`adau1761.c`), because the datasheet could not be fetched when this was written.

| Register | Value | Meaning |
| --- | --- | --- |
| `0x4000` clock control | `0x03` | Core clock on, from MCLK, MCLK = 512 x fs |
| `0x4015`, `0x4016` serial port | `0x00`, `0x00` | Slave, stereo; 64 BCLKs a frame, 1-BCLK delay |
| `0x4017` converter 0 | `0x00` | Converters at fs |
| `0x40F8`, `0x40EB` | `0x00`, `0x01` | Serial port and DSP sampling rates at fs |
| `0x401C`, `0x401E` playback mixers | `0x21`, `0x41` | On, from the left / right DAC |
| `0x4020`, `0x4021` line-out mixers | `0x03`, `0x09` | On, left / right playback mixer at 0 dB |
| `0x4023`, `0x4024` headphones | `0xE7`, `0xE7` | 0 dB, unmuted, headphone output on / headphone mode |
| `0x4025`, `0x4026` line out | `0xE6`, `0xE6` | 0 dB, unmuted, line mode |
| `0x4029` playback power | `0x03` | Left and right on |
| `0x402A` DAC control 0 | `0x03` | Both DACs on |
| `0x40F2` serial input route | `0x01` | Serial input straight to the DACs (no DSP program) |
| `0x40F9`, `0x40FA` clock enables | `0x7F`, `0x03` | All |
| `0x4036` dejitter | `0x00`, then `0x03` | Restarted after the power changes, as the driver does in slave mode |

## Bench

```bash
export VERILATOR_HOME=/NAS/tools/verilator/5.052
make verilator_all
```

`adau1761_out_tb` puts a behavioural codec on an open-drain bus. It checks the 21 writes
byte for byte, `o_ready`, the BCLK and LRCLK periods, that LRCLK changes only as BCLK falls,
and that the words an I2S receiver decodes are the frame means: constants, the extremes, a
square wave at the clock rate (mean 0) and small values. A second instance with no codec
on its bus must raise `o_error`. A third with `PLL_ENA` and `FRAME_CLKS` 487 checks its 23
writes (the PLL's in one 9-byte transfer, the lock wait before R0 = `0x0F`), LRCLK every 487
clocks, 64 BCLKs a frame with halves of 3 or 4 clocks, and the frame means of constants.

## Open items

- Hardware: heard on the ZedBoard (2026-12-05, TG-16 title music in both ears and in-game
  sound, one output jack). The other jack and the LD2/LD3 setup indicators were not checked.
- The PLL mode is heard on the board in the TurboDuo build (`Exile`'s CD music, 2026-12-07).
- No volume control or record path.
