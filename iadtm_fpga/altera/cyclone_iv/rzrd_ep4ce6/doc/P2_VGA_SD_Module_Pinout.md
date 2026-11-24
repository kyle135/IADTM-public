# P2 Header — VGA & Micro SD Card Module Pinout

**Board:** RZRD Altera Cyclone IV board (EP4CE6E22C8N FPGA)
**Module:** "VGA 2.0" combo daughter board (DE-15 VGA + microSD slot), plugs into mainboard header **P2**
**Header:** 24-pin, dual row (2×12), pin 1/2 marked GND/3V3 on both module and mainboard silkscreen for alignment

> **Wrong for the RZRD (`BUG-053`, 2026-11-23).** This mapping belongs to the `ep4ce6CoreBoard` core board. On the RZRD, FPGA pins 58-83 are the on-board SDRAM (58 = CKE, 59 = A11, 73/74 = BS0/BS1, ...) and 84-87 are the user LEDs; see [`syn/fpga_top.qsf`](../syn/fpga_top.qsf). A VGA test pattern on these pins gave no signal on the module. Do not use the FPGA pin numbers below until Rev B records the real header pins. The module actually reaches the RZRD through the OMDAZZ adapter on headers P1 and P3; the measured pins so far are in [`omdazz_vga_sdcard`](../../../../../iadtm_ip/units/peripheral/omdazz_vga_sdcard/README.md).

---

## Revision history

| Rev | Date       | Status                          | Notes                                                                                                   |
|-----|------------|----------------------------------|-----------------------------------------------------------------------------------------------------------|
| A   | 2026-08-07 | **Unverified against this unit** | Sourced from third-party GitHub repo (see Sources). Board is visually/mechanically identical to the reverse-engineered reference (same P1–P4 header layout, same GND/3V3 alignment marks on VGA/SD module), but signal assignments have not yet been confirmed by direct continuity trace on Kyle's specific unit. |
| A'  | 2026-11-23 | **Wrong for the RZRD**           | FPGA pins 58-83 are the RZRD's SDRAM and 84-87 its LEDs (`BUG-053`). The header pin order may still hold; the FPGA pin numbers do not. |
| B   | —          | —                                | *Reserved — update here once GND/3V3 (and ideally a few signal pins) are multimeter-confirmed.*         |

**Before first power-up:** at minimum, verify pins 1 (GND) and 2 (3V3) with a multimeter before seating the module. A reversed GND/3V3 pair is the most common way to damage a cheap module like this.

---

## Pinout table

Format: `header pin — signal (FPGA package pin)`. FPGA pin numbers refer to the Cyclone IV EP4CE6E22C8N package pins on the mainboard, not the module itself.

| Pin | Signal (FPGA pin) | | Pin | Signal (FPGA pin) |
|-----|---------------------|---|-----|---------------------|
| 1   | GND                 | | 2   | 3V3                 |
| 3   | SD_MOSI (86)        | | 4   | SD_CS (85)          |
| 5   | SD_MISO (84)        | | 6   | SD_CLK (83)         |
| 7   | RED (80)            | | 8   | RED (77)            |
| 9   | RED (76)            | | 10  | RED (75)            |
| 11  | RED (74)            | | 12  | GREEN (73)          |
| 13  | GREEN (72)          | | 14  | GREEN (71)          |
| 15  | GREEN (70)          | | 16  | GREEN (69)          |
| 17  | GREEN (68)          | | 18  | BLUE (67)           |
| 19  | BLUE (66)           | | 20  | BLUE (65)           |
| 21  | BLUE (64)           | | 22  | BLUE (60)           |
| 23  | VSYNC (59)          | | 24  | HSYNC (58)          |

### Signal grouping key
- **Power** — pins 1–2: GND, 3V3
- **SD card (SPI mode)** — pins 3–6: MOSI, CS, MISO, CLK (not SDIO — use an SPI-based SD controller)
- **VGA red channel** — pins 7–11 (5 bits, resistor-ladder DAC)
- **VGA green channel** — pins 12–17 (6 bits)
- **VGA blue channel** — pins 18–22 (5 bits)
- **VGA sync** — pins 23–24: VSYNC, HSYNC (direct digital FPGA outputs)

Total color depth: 5-6-5 RGB (16-bit), driven through an on-module resistor ladder — not a discrete DAC chip.

## FPGA project mapping

The SMS and TG16 Quartus projects use this module through `P2`:

- `o_vga_r[4:0]`: FPGA pins 74, 75, 76, 77, 80 from MSB to LSB
- `o_vga_g[5:0]`: FPGA pins 68, 69, 70, 71, 72, 73 from MSB to LSB
- `o_vga_b[4:0]`: FPGA pins 60, 64, 65, 66, 67 from MSB to LSB
- `o_vga_vsync`, `o_vga_hsync`: FPGA pins 59, 58
- `o_sd_mosi`, `o_sd_cs_n`, `i_sd_miso`, `o_sd_clk`: FPGA pins 86, 85, 84, 83

The upstream source identifies the color groups but does not label resistor-ladder bit
significance. The assignments above assume header order runs from each channel's LSB to
MSB. Confirm the resistor values or trace one color channel before changing this document
to Rev B. The SD outputs are currently parked at SPI idle (`CS=1`, `CLK=0`, `MOSI=1`);
the physical interface is wired, but a filesystem/ROM-loader controller is not yet present.

---

## Diagram

![P2 VGA and microSD module header pinout](P2_VGA_SD_Module_Pinout_Diagram.svg)

Gray denotes power, teal denotes SD/SPI, coral/green/blue denote the RGB565
resistor ladder, and purple denotes VGA sync.

---

## Notes / gotchas

- **This mainboard also has its own onboard VGA D-sub connector** (silkscreened "VGA," located near the UART/PS2 ports, separate from this P2 module). Confirm you're wiring/constraining against the **P2 module's** FPGA pins above, not the onboard VGA port's pins — they are two independent signal paths on this kit.
- The little pass-through board with "全能扩展小板" (universal expansion board) silkscreen, labeled E2/E4/P3/P4, appears to be a simple interposer/FPC adapter in this stack and is not expected to alter pin numbering — but this has not been independently confirmed either.
- SD card is SPI-mode only on this module (4 signal lines: CS/MOSI/MISO/CLK). If you need full SDIO 4-bit bus, this module won't support it.
- Shared board constraints: [`syn/fpga_top.qsf`](../syn/fpga_top.qsf)

---

## Sources

- Community-maintained pinout & schematics: [github.com/trozodejamon/ep4ce6CoreBoard](https://github.com/trozodejamon/ep4ce6CoreBoard) (MIT license) — built from the AliExpress seller's own schematic plus physical probing on a mechanically identical Cyclone IV EP4CE6E22C8N core board / P1–P4 expansion header family.
- Photos of Kyle's specific kit (mainboard, "全能扩展小板" interposer, "VGA 2.0" module, and assembled stack) confirm matching header layout and GND/3V3 alignment convention — cross-referenced 2026-08-07.
- No official datasheet or schematic was located for this exact "VGA 2.0" module as of this writing.
