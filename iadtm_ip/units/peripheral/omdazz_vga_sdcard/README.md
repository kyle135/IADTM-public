# OMDAZZ VGA & SD Card Module

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Board-support notes for the OMDAZZ "VGA&SD Card" add-on: a DE-15 VGA output driven by a
16-bit (RGB565) resistor ladder, plus a microSD socket wired for SPI mode. It plugs into
the OMDAZZ expansion adapter, which plugs onto the P1 and P3 headers of the RZ-EasyFPGA
(RZRD) Cyclone IV EP4CE6 board.

The unit records what the module is, how it reaches the FPGA, and how far the pin mapping
has been measured. It also holds the JTAG pin-coupling scan used to measure it. It has no
reusable RTL ([`NO_HDL.md`](NO_HDL.md)); the VGA and SD controllers live in the shared
[`display/vga`](../../display/vga/) and [`apb/apb_sdcard`](../../apb/apb_sdcard/) units.

## Status

| Item | State (2026-11-24) |
| --- | --- |
| Which RZRD headers the module uses | **Known:** P1 and P3, through the OMDAZZ adapter |
| Green channel (6 bits) | **Found:** FPGA pins 136, 137, 138, 141, 142, 143 |
| One 5-bit channel (red or blue) | **Found:** FPGA pins 1, 2, 3, 10, 144 |
| Other 5-bit channel | Not found |
| HSYNC, VSYNC | Not found |
| SD (CS, CLK, MOSI, MISO) | Not found |
| Bit order within each channel | Not measured |
| Picture on a monitor | Never tried with the measured pins |

This replaces the Rev A mapping in the RZRD
[P2 module notes](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md),
which came from a different core board and puts the module on the RZRD's SDRAM pins
(`BUG-053`).

## Hardware

### The module

| Top | Underside |
| --- | --- |
| ![Module top](doc/media/omdazz_vga_sd_module_top.jpg) | ![Module underside](doc/media/omdazz_vga_sd_module_bottom.jpg) |

From the silkscreen and the photos:

- **J1** is a 2×12 header (24 pins). One end is marked **GND 3V3**, so the module runs
  from the 3.3 V rail. The seller's "5 V supply" wording is generic listing text.
- **R1–R18** sit in a row on top. Sixteen of them form the RGB565 ladder; the other two
  are probably series resistors on the sync lines (not measured).
- **U1**, the microSD socket, is on the underside with **R19–R24** and **C43** beside
  it. These are probably the SD pull-ups and decoupling (not measured).
- The SD interface is SPI only: four signal lines, not the 4-bit SD bus.
- Seller photos show an earlier silkscreen, "16位电阻网络VGA & SD卡 2.0" ("16-bit
  resistor-network VGA & SD card 2.0"). The unit on the bench reads "OMDAZZ VGA&SD Card".

### The OMDAZZ expansion adapter

![OMDAZZ expansion adapter](doc/media/omdazz_expansion_adapter.jpg)

The adapter ("全能扩展小板", universal expansion board) stacks onto the RZRD:

| Connector | What it is |
| --- | --- |
| P1, P3 | Sockets on the underside that plug onto the RZRD's P1 and P3 headers |
| **E2** | Yellow 2×12 male header. **The VGA & SD module plugs in here**; the white dot marks pin 1 |
| E1 | 2×8 female header |
| E4 | 40-pin FPC connector (the kit's camera) |

How E2's 22 signal pins route to P1 and P3 is what the [pin scan](#measuring-the-mapping)
works out.

### RZRD headers P1 and P3

![RZ-EasyFPGA A2.2 headers](doc/media/rzrd_easyfpga_a2_2_headers.jpg)

The board on the bench is silkscreened **RZ-EasyFPGA A2.2** (the
[RZRD README](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) calls it
V3.0). Each header pin has its FPGA pin number printed beside it. The tables below give
those numbers, read from the photo, with each pin's on-board signal from the RZRD
[`fpga_top.qsf`](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/syn/fpga_top.qsf).
Every FPGA pin on these headers is also wired to something on the board; the only spare
one is 111.

**P1** (2×19). The "1"/"2" marks are at the GND end, so the odd pins are the row that
starts at 110:

| Hdr | FPGA | On-board signal | Scan | Hdr | FPGA | On-board signal | Scan |
| --: | --: | --- | --- | --: | --: | --- | --- |
| 1 | — | GND | | 2 | — | GND | |
| 3 | 110 | `o_beep` | | 4 | 111 | (spare) | |
| 5 | 112 | `t_scl` | | 6 | 113 | `t_sda` | |
| 7 | 114 | `o_uart_txd` | | 8 | 115 | `i_uart_rxd` | |
| 9 | 119 | `i_ps_clock` | | 10 | 120 | `i_ps_data` | |
| 11 | 121 | `o_seg[1]` | | 12 | 124 | `o_seg[6]` | |
| 13 | 125 | `o_seg[2]` | | 14 | 126 | `o_seg[5]` | |
| 15 | 127 | `o_seg[7]` | | 16 | 128 | `o_seg[0]` | |
| 17 | 129 | `o_seg[3]` | | 18 | 132 | `o_seg[4]` | |
| 19 | 133 | `o_dig[0]` | | 20 | 135 | `o_dig[1]` | |
| 21 | 136 | `o_dig[2]` | **G** | 22 | 137 | `o_dig[3]` | **G** |
| 23 | 138 | `o_lcd_rw` | **G** | 24 | 141 | `o_lcd_rs` | **G** |
| 25 | 142 | `o_lcd_d[0]` | **G** | 26 | 143 | `o_lcd_en` | **G** |
| 27 | 144 | `o_lcd_d[2]` | **R/B** | 28 | 1 | `o_lcd_d[1]` | **R/B** |
| 29 | 2 | `o_lcd_d[4]` | **R/B** | 30 | 3 | `o_lcd_d[3]` | **R/B** |
| 31 | 7 | `o_lcd_d[6]` | | 32 | 10 | `o_lcd_d[5]` | **R/B** |
| 33 | 11 | `o_lcd_d[7]` | | 34 | 24 | (unassigned; input-only clock pin) | |
| 35 | — | 3V3 | | 36 | — | 3V3 | |
| 37 | — | 5V | | 38 | — | 5V | |

**P3** (2×10), listed from the 5V end. Which end is pin 1 has not been read off the board:

| FPGA | On-board signal | FPGA | On-board signal |
| --: | --- | --: | --- |
| — | 5V | — | 5V |
| 105 | `o_vga_g` | 106 | `o_vga_r` |
| 103 | `o_vga_vsync` | 104 | `o_vga_b` |
| 100 | `i_ir` | 101 | `o_vga_hsync` |
| 98 | `t_i2c_sda` | 99 | `t_i2c_scl` |
| 90 | `i_ckey[2]` | 91 | `i_ckey[3]` |
| 88 | `i_ckey[0]` | 89 | `i_ckey[1]` |
| 86 | `o_leds[1]` | 87 | `o_leds[0]` |
| 84 | `o_leds[3]` | 85 | `o_leds[2]` |
| — | GND | — | GND |

Pins 24 and 88–91 are input-only clock pins on the EP4CE6, so they cannot carry a colour
or sync line. One of them could carry SD MISO.

## Mapping on the RZRD

### Measured

- **Green (6 bits): FPGA pins 136, 137, 138, 141, 142, 143** (P1 pins 21–26). These are
  six bits, so this is green in RGB565.
- **Red or blue (5 bits): FPGA pins 1, 2, 3, 10, 144** (P1 pins 27–30 and 32). Which
  colour it is has not been measured.

Within each group, each pin pulled every other pin of the group high and low. No other
header pin moved with them.

### Not yet measured

- The other 5-bit colour, HSYNC, VSYNC and the four SD lines: 11 of E2's 22 signals.
- Which colour the 5-bit group is, and the bit order within each group.

### Working guess (not measured)

Pins found so far sit next to each other on P1: R/B on P1 pins 27–30 and 32, green on
21–26. If the adapter keeps that order, the next 5-bit channel would be five of P1 pins
15–20 (FPGA 127, 128, 129, 132, 133, 135). The header pins that floated in the scan, with no
pull-up on them (7, 11, 111, 114, 121, 127), plus input-only 24, are candidates for the
syncs and SD. **None of this is confirmed; do not constrain a design on it.**

### What the measured pins mean for a design

- The module **shares pins with the LCD header** (data, RS, RW, EN) and with **two
  seven-segment digit enables** (`o_dig[2]`, `o_dig[3]`). A design using the module
  cannot use the LCD, and the seven-segment display will flicker with the green channel
  unless its digit enables are left out.
- The module does **not** use FPGA pins 58–83, so the SDRAM can run alongside it. The
  Rev A mapping put the module on exactly those pins, which is why its VGA test showed
  "no signal".

## Measuring the mapping

The mapping above came from the pin-coupling scan in
[`syn/rzrd_pin_scan/`](syn/rzrd_pin_scan/), run over JTAG on 2026-11-24.

**How it works.** The module's ladder ties the pins of each colour together through
resistors of a few kΩ. The scan image drives one FPGA pin high, then low, then high, then
low, and reads every other pin as an input after each step. Pins on the same colour
follow the driven pin. Pins that do not move are either unconnected or held by an
on-board pull-up or load.

**Safety.** The image has no clock and no CPU. It never drives the oscillator (23), the
reset key (25), the keys and DIP switches (88–91, input-only), the IR receiver (100),
UART RX (115) or PS/2 (119, 120), since other devices drive those. It holds SDRAM CLK (43)
and CKE (58) low so the SDRAM ignores its other pins. Every driven pin is limited to 4 mA.
Expect the buzzer to click and the seven-segment display and LEDs to flicker while it
runs.

**Runs.**

| Date | Setup | Result |
| --- | --- | --- |
| 2026-11-24 | Bare board, nothing on P1/P3 | No ladder groups (only seven-segment crosstalk, 128–135) |
| 2026-11-24 | Adapter on P1/P3, module on E2, no monitor | The two groups above; raw log in [`results/`](syn/rzrd_pin_scan/results/2026-11-24_module_on_adapter.out) |

In the second run, FPGA pins 101 and 103–106 (the on-board VGA's syncs and colour lines on
P3) read low with nothing driven. In the bare-board run only 101 did. The cause is not
established; a monitor on the board's own VGA connector would explain it. The pairs
52/53, 71/72 and 75/76 are SDRAM lines next to each other and are not on any header.

**Limits.** A sensed pin only follows if nothing else holds it. On-board pull-ups and
loads (the seven-segment lines, LEDs and I2C pull-ups) can keep a pin from crossing the
input threshold. That is the likely reason the third colour group did not appear. Sync
and SD lines are not joined to anything on the module, so the scan cannot find them at
all.

### Running the scan

With the adapter and module seated, no microSD card in the slot and no monitor on the
module, run:

```bash
source /NAS/tools/altera_env.sh
make rzrd_pin_scan HW="USB-Blaster [3-2.2]"
```

The target builds the image the first time (Quartus 18.0, under a minute), loads it over
JTAG and prints each driven pin with the pins that followed it. The image is volatile;
power-cycling the board restores its flash image. `pin_list.txt` maps each scan bit to
its FPGA pin and says whether the scan may drive it.

## Next steps

1. With the board off, measure resistance from the module's DE-15 to the adapter's
   P1/P3 through-holes:
   - DE-15 pin 13 (HSYNC) and pin 14 (VSYNC): about 0–100 Ω to one header pin each.
   - DE-15 pin 3 (blue): 0.5–10 kΩ to each blue ladder pin. If these are 1, 2, 3, 10
     and 144, that group is blue; measure DE-15 pin 1 (red) instead to find the missing
     group.
2. The four E2 pins left over are then SD. Their order follows the module's J1 pinout,
   which still needs reading from the board.
3. Drive colour bars through the found pins with a monitor on the module to settle the
   bit order.
4. Record the confirmed mapping as Rev B of the
   [P2 module notes](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md),
   fix the console QSFs, and close `BUG-053`.

## Files

| Path | Purpose |
| --- | --- |
| `README.md` | This file |
| `doc/media/` | Photos of the module, the adapter and the RZRD headers |
| `syn/rzrd_pin_scan/omdazz_rzrd_pin_scan.sv` | Scan image: ISSP-driven one-pin-at-a-time driver |
| `syn/rzrd_pin_scan/omdazz_rzrd_pin_scan.qsf`, `.qpf` | Quartus project and pin assignments for the RZRD |
| `syn/rzrd_pin_scan/pin_list.txt` | Scan bit to FPGA pin, RZRD signal and drive permission |
| `syn/rzrd_pin_scan/scan.tcl` | `quartus_stp` script that drives each pin and logs the probes |
| `syn/rzrd_pin_scan/analyze.py` | Prints the pin groups from a scan log |
| `syn/rzrd_pin_scan/run.sh` | Build, load, scan and analyse in one step |
| `syn/rzrd_pin_scan/results/` | Recorded scan logs |
| `inc/omdazz_vga_sdcard_filelist.mk`, `Makefile` | Unit entry point (`make help`) |

## Related

- [`BUG-053` and `HW-008`](../../../../ISSUES.md): the wrong Rev A mapping and the RZRD
  hardware checks.
- [RZRD P2 module notes](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md)
  (Rev A, wrong for this board).
- [RZRD platform README](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md).
