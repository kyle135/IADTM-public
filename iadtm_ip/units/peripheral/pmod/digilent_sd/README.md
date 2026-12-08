# digilent_sd: ZedBoard SD Card Reader with a Digilent PmodSD

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Reads block 0 of a microSD card in SPI mode through a Digilent **PmodSD** plugged
into the ZedBoard's JC. It is **read only**: nothing is ever written to the card.

This unit has no RTL of its own. It builds the ZedBoard top `sd_zedboard` from
[sipeed_sd_reader](../sipeed_sd_reader/README.md), which wraps `sd_reader` from
[iCESugar_sd_reader](../iCESugar_sd_reader/README.md) and finds the module's pin
order by itself, so the same design reads both modules. Only the constraints file
(and its comments) is this module's own.

**Hardware Verified on the ZedBoard** (2026-12-04): block 0 read; an MBR ending
`55 AA`.

## Files

| File | Purpose |
|---|---|
| `syn/sd_zedboard_pmodsd.xdc` | ZedBoard pins: GCLK, buttons, switches, LEDs, DTx2 on JA, the PmodSD on JC (pull-ups on) |
| `inc/digilent_sd_filelist.mk`, `Makefile` | Build entry point: `make xilinx_bit`, `make xilinx_program`. The file list points at `../sipeed_sd_reader/hdl`, `../iCESugar_sd_reader/hdl` and `../sipeed_dtx2/hdl/dtx2_mux.sv`. |
| `NO_HVL.md` | Points to the shared bench, `../sipeed_sd_reader/hvl/sd_zedboard_tb.sv`, which `make verilator_all` here runs |
| `README.md` | This file |

## Wiring

The PmodSD plugs straight into **JC**. A [Sipeed PMOD-DTx2](../sipeed_dtx2/README.md)
in **JA** is the display, and it's optional: the LEDs show the read status without
it. If JA holds anything other than the DTx2, unplug it, because the design drives
JA.

| JC pin | FPGA pin | PmodSD signal |
|---|---|---|
| JC1 | AB7 | CS (card DAT3) |
| JC2 | AB6 | MOSI (card CMD) |
| JC3 | Y4 | MISO (card DAT0) |
| JC4 | AA4 | SCLK (card CLK) |
| JC7, JC8 | R6, T6 | DAT1, DAT2 (not used) |
| JC9 | T4 | Card detect (not used) |
| JC10 | U4 | Write protect (not used) |

This is Digilent's documented pinout, and it's what the design's pin search found
on the board.

## Using it

Start with all switches down and the card in.

1. Press **BTNC**. The search runs for about a second.
2. On this module JC2 and JC3 (and JC10) read low at rest, and the first pass of the
   search leaves those lines out, so it finds nothing: the DTx2 shows `no`, and the
   LEDs show the low lines (LD1, LD2, LD7). Press **BTNU** to run the second pass with
   every line. When it finds the card, the DTx2 goes blank and the LEDs go off.
3. Press **BTNU** again to read block 0.
4. LD7 on and LD6 off: the read worked. With the DTx2 and all switches up, the right
   digits show `AA` and, with BTND held, `55`.

The rest of the controls, the LEDs and the logic analyser are as in
[sipeed_sd_reader](../sipeed_sd_reader/README.md#using-it).

## Building

```
make xilinx_bit        # Vivado: synthesis, place and route, bitstream (timing must be met)
make xilinx_bit ILA=1  # the same with the logic analyser
make xilinx_program    # load it over the J17 USB-JTAG port
```

## Results (2026-12-04)

- Vivado 2024.2, `xc7z020clg484-1`: timing met at 50 MHz (setup slack 13.1 ns,
  hold 0.10 ns).
- The second pass of the search found CS JC1, MOSI JC2, MISO JC3, SCLK JC4.
- The card was an SD v1 card. After the read the LEDs were LD7, LD2 and LD1 (done,
  step 6).
- The keypad was in JA, not the DTx2, so block 0 was checked from an ILA capture of
  the transfer: an MBR, boot code `FA 33 C0 8E D0 BC 00 7C`, partition 1 type `06`
  (FAT16), ending `55 AA`. (That run used the `sipeed_sd_reader` build, which is the
  same design; this unit's XDC differs only in its comments.)
