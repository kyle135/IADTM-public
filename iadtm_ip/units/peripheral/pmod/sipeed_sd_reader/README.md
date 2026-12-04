# sipeed_sd_reader: ZedBoard SD Card Reader with a Sipeed PMOD_TF-CARD

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Reads block 0 of a microSD card in SPI mode through a Sipeed **PMOD_TF-CARD**
plugged into the ZedBoard's JC, and shows it on a Sipeed PMOD-DTx2 in JA. It
is **read only**: nothing is ever written to the card.

`hdl/sd_zedboard.sv` wraps `sd_reader` and `spi_byte` from
[iCESugar_sd_reader](../iCESugar_sd_reader/README.md) with a 50 MHz clock, a
search for the module's pin order, the DTx2 display and logic analyser taps.

**Hardware Verified on the ZedBoard** (2026-12-04): block 0 read, `55AA` shown.
The same build also reads a **Digilent PmodSD** in JC (see
[Digilent PmodSD](#digilent-pmodsd)).

## Pictures

| Front | Back (pin labels) |
| --- | --- |
| ![Sipeed PMOD_TF-CARD, front](doc/media/sipeed_pmod_tf_card_front.jpg) | ![Sipeed PMOD_TF-CARD, back, with the pin labels](doc/media/sipeed_pmod_tf_card_back.jpg) |

Photos: Sipeed wiki, MIT License. See [`doc/media/SOURCES.md`](doc/media/SOURCES.md).

## Files

| File | Purpose |
|---|---|
| `hdl/sd_zedboard.sv` | ZedBoard top: 50 MHz MMCM, pin search on JC, `sd_reader`, DTx2 display, logic analyser taps |
| `syn/sd_zedboard.xdc` | ZedBoard pins: GCLK, buttons, switches, LEDs, DTx2 on JA, the module on JC (pull-ups on) |
| `syn/sd_zedboard_debug.tcl` | Adds an ILA on the `r_dbg_*` taps (`make xilinx_bit ILA=1`) |
| `inc/sipeed_sd_reader_filelist.mk`, `Makefile` | Build entry point: `make xilinx_bit`, `make xilinx_program`. The file list points at `../iCESugar_sd_reader/hdl` and `../sipeed_dtx2/hdl/dtx2_mux.sv`. |
| `doc/media/` | Photos of the module (Sipeed wiki, MIT License; see `SOURCES.md`) |
| `README.md` | This file |

## The module

The back of the module labels every pin. With the header at the top, the two
rows read:

```
   D3   CLK  NC   DET  GND  3V3
   D2   CMD  D0   D1   GND  3V3
```

These labels match the pins Sipeed's Tang Primer 25K NES example uses for this
module (`sd_clk`, `sd_cmd`, `sd_dat0`–`sd_dat3`).

> **The labels did not match on the board.** In the ZedBoard's JC the signals
> came out in the standard Pmod SD order by position: pin 1 CS, pin 2 MOSI,
> pin 3 MISO, pin 4 SCLK (top row, pin 1 at the end away from GND and 3V3). The
> row above says D3, CLK, NC, DET. The same happened with the
> [PMOD-DTx2](../sipeed_dtx2/README.md). Go by position, not by label.

In SPI mode the card's DAT3 is CS, CLK is SCLK, CMD is MOSI and DAT0 is MISO.

## Wiring

The module plugs straight into **JC**, top row in JC1-JC6, and a
[Sipeed PMOD-DTx2](../sipeed_dtx2/README.md) into **JA** is the display. The
ZedBoard's own buttons, switches and LEDs do the rest.

| JC pin | FPGA pin | Signal (found on the board) |
|---|---|---|
| JC1 | AB7 | CS (card DAT3) |
| JC2 | AB6 | MOSI (card CMD) |
| JC3 | Y4 | MISO (card DAT0) |
| JC4 | AA4 | SCLK (card CLK) |
| JC5, JC11 | | GND |
| JC6, JC12 | | 3.3 V |
| JC7-JC10 | R6, T6, T4, U4 | not used |

All eight JC lines have the FPGA's pull-ups on.

## Pin search

`sd_zedboard` doesn't assume the module's pin order. After reset or **BTNC**:

1. JC's eight lines float on their pull-ups for 10 ms. Lines that read low are
   left out of the first pass, and are shown on the LEDs during the search.
2. Every way of putting CS, SCLK, MOSI and MISO on four of the remaining lines
   (up to 1,680) gets 80 clocks with CS high, then CMD0 at 250 kHz. A reply of
   `01` (R1, idle) on the MISO candidate counts as an answer. The first
   arrangement that answers three tries in a row is kept.
3. If nothing answers, the DTx2 shows `no`. **BTNU** then searches again with
   every line, including any that read low.

When the card is found the DTx2 goes blank, and `sd_reader` takes over the pins.
With the module seated properly, the search finds the table above in about a
second.

## Using it

Start with all switches down.

| Control | Action |
|---|---|
| BTNC | Reset and search again |
| BTNU | Search found: read block 0. Otherwise: search again with every line |
| SW7-SW0 | Word select: bytes 2×SW and 2×SW+1. All up = bytes 510-511 |
| (nothing held) | DTx2: byte 2×SW+1, or `r` and the error code after an error |
| BTND held | DTx2: byte 2×SW. After an error: the first reply byte other than `FF` the card sent during the run (`FF`: none) |
| BTNR held | DTx2: JC pins of CS (left) and SCLK (right): `1`-`4`, `7`-`9`, `A` = JC10 |
| BTNL held | DTx2: JC pins of MOSI (left) and MISO (right) |

DTx2 while searching: `--`; nothing answered: `no`.

LEDs once the card is found are `sd_reader`'s: LD7 done, LD6 error, LD5 busy,
LD4 SDHC/SDXC, LD3 SD v2, LD2-LD0 step (see the
[iCESugar README](../iCESugar_sd_reader/README.md)). On an error, LD7 shows
whether the card ever pulled MISO low.

A good read with all switches up: right digits `AA`, BTND held `55`. LEDs
LD7, LD4, LD3, LD2, LD1 for an SDHC card.

## Building

```
make xilinx_bit        # Vivado: synthesis, place and route, bitstream (timing must be met)
make xilinx_program    # load it over the J17 USB-JTAG port
```

## Logic analyser

`make xilinx_bit ILA=1` adds an ILA. It stores a sample only when a JC line, the
search state or the LEDs change, so its 16,384 samples hold several whole SPI
commands. Each sample carries a 24-bit timestamp in 20 ns steps. `xilinx_program`
loads the probe file with the bitstream. To capture without the GUI:

```
vivado -mode batch -source $IADTM/iadtm_ip/tools/run_xilinx_ila.tcl -tclargs \
    .xilinx_impl/sd_zedboard/sd_zedboard.ltx xc7z020clg484-1 out.csv \
    <timeout_min> <trigger_position> r_dbg_chg <probe>=<compare> ...
```

Useful triggers: `r_dbg_resp_low=eq1'b1` (the card pulled MISO low during a
search reply), `r_dbg_ps=eq4'h2` (first try of a search), `r_dbg_led=eq8'h21`
(`sd_reader` starts CMD0).

## Results (2026-12-04)

- Vivado 2024.2, `xc7z020clg484-1`: timing met at 50 MHz (setup slack 13.1 ns,
  hold 0.10 ns; 11.0 ns with the ILA).
- First runs failed: the module wasn't fully seated in JC. The ILA showed JC3
  held low at rest and the card never answering. Once it was seated, a capture
  of `sd_reader`'s run decoded as:

  | Command | Reply |
  |---|---|
  | CMD0 `40 00 00 00 00 95` | `01` |
  | CMD8 `48 00 00 01 AA 87` | `01 00 00 01 AA` (SD v2) |
  | CMD55 / ACMD41 `69 40 00 00 00` | `01`, then `00` |

  Then CMD58 (SDHC) and CMD17. Block 0 read; `55AA` shown.

## Digilent PmodSD

The same bitstream works with a Digilent **PmodSD** in JC, checked on
2026-12-04. The search found Digilent's documented pinout: CS JC1, MOSI JC2,
MISO JC3, SCLK JC4 (JC7/JC8 DAT1/DAT2, JC9 card detect, JC10 write protect,
not used).

- On this module JC2 and JC3 read low at rest, and JC10 (write protect)
  too. The first pass of the search leaves out lines that rest low, so it
  found nothing. **BTNU** ran the second pass with every line, which found the
  card. Expect that step with a PmodSD.
- The card was an SD v1 card, LEDs LD7, LD2 and LD1 after the read. The DTx2
  wasn't plugged in (JA had the keypad), so block 0 was checked with the ILA
  instead. It's an MBR: boot code `FA 33 C0 8E D0 BC 00 7C`, partition 1 type
  `06` (FAT16), ending `55 AA`.

## Notes

- I couldn't find a schematic for this module, so whether it has its own
  pull-ups is unknown. The design turns on the FPGA's pull-ups on all eight JC
  lines.
- Sources: the PMOD_TF-CARD entry and photos in the Sipeed wiki
  (`docs/hardware/en/tang/tang-PMOD/FPGA_PMOD.md` in
  [sipeed/sipeed_wiki](https://github.com/sipeed/sipeed_wiki)), and
  `nestang-25k/src/nestang.cst` in
  [sipeed/TangPrimer-25K-example](https://github.com/sipeed/TangPrimer-25K-example).
- The known issue in the iCESugar README applies here too: a CMD8 timeout is
  reported as Err3 instead of Err2.
- There used to be a Basys 2 build of this unit (jumper wires to JD, wired by
  the silkscreen labels). It was never tested and was removed on 2026-12-04.
