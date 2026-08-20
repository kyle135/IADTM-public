# EP4CE6 Passive Module Carrier

KiCad 9 design for a passive adapter that plugs into the three breakout-header
groups on the compact EP4CE6E22C8N core module shown in the
[user manual](https://manuals.plus/ae/1005009825630078). The carrier does not
implement peripheral circuitry. It provides connectors for external modules:

- Sipeed Tang SDRAM 32 MB (one male 2x20 connector)
- iCESugar Pmod-SDCARD v1.0 (one 2x6 connector)
- two-wire Pmod UART (one 1x6 connector)
- iCESugar Pmod-VGA v1.1 (two rigidly spaced 2x6 connectors)

The manual image confirms two 2x23 groups and one right-side 2x12 group. The
local `cyclone_iv_ep4ce6` QSF describes a larger development baseboard with
onboard VGA/SDRAM and is not evidence that this compact module's breakout pins
are occupied.

![Top-side 3D render](board_3d_top.png)

## Design files

| File | Purpose |
|---|---|
| `header_pinout.md` | Physical breakout-group to FPGA-pin map and sharing notes |
| `build_io_board.py` | Schematic generator and signal allocation source of truth |
| `cyclone_iv_ep4ce6_io_board.kicad_sch` | Root schematic with J4/J5/J6 |
| `pmods.kicad_sch` | Passive external-module sockets |
| `gen_pcb.py` | Unrouted PCB placement generator |
| `cyclone_iv_ep4ce6_io_board.kicad_pcb` | Generated board foundation |

## Connector allocation

J6 supplies 24 SDRAM signals and the fixed +3V3/GND rails used by every module.
J5 supplies the other 14 SDRAM signals plus SD-card and UART. J4 supplies all
14 VGA signals. FPGA pins 55, 59, and 71 on J5 and the final five FPGA pins on
J4 are unallocated. J5 does not supply 3.3 V.

The image-derived mechanical model places J5/J6 40.64 mm apart and aligns J4
vertically at their right-hand ends. J1 is rotated 270 degrees into the channel
between J5/J6 and stops left of J4. Verify these dimensions physically.

| Carrier | External module | Module pins to FPGA pins |
|---|---|---|
| J1 | Tang SDRAM 32 MB | P1 map below; VIN/GND on P1.11/P1.12 |
| J2 | SD-card | 1:DAT3=38, 2:CLK=42, 3:DAT1=44, 10:DAT0=49, 11:CMD=51, 12:DAT2=53 |
| J3 | UART | 1:RXD=64, 2:TXD=66 |
| J7 | VGA J2, red/blue | 1:R0=105, 2:R1=106, 3:R2=103, 4:R3=104, 7:B3=100, 8:B2=101, 9:B1=98, 10:B0=99 |
| J8 | VGA J3, green/sync | 1:G0=85, 2:G1=86, 3:G2=77, 4:G3=83, 7:VSYNC=76, 8:HSYNC=28 |

### Pmod-VGA geometry

J7 and J8 are one rigid mating pair, not independent Pmods. Product imagery
shows corresponding pin rows separated by nine 2.54 mm pitches, or 22.86 mm.
They are placed at the same X coordinate, with identical orientation and
aligned pin-1 ends. Both use horizontal-entry sockets rotated to face outward;
the VGA PCB and DB15 extend beyond the carrier's right edge.

### Tang SDRAM P1 map

| P1 | Signal | FPGA | P1 | Signal | FPGA |
|---:|---|---:|---:|---|---:|
| 1 | DQ0 | 144 | 2 | DQ1 | 142 |
| 3 | DQ2 | 138 | 4 | DQ3 | 136 |
| 5 | DQ4 | 133 | 6 | DQ5 | 129 |
| 7 | DQ6 | 127 | 8 | DQ7 | 125 |
| 9 | DQ15 | 121 | 10 | DQ14 | 119 |
| 11 | +3V3 | - | 12 | GND | - |
| 13 | DQ13 | 113 | 14 | DQ12 | 111 |
| 15 | DQ11 | 143 | 16 | DQ10 | 141 |
| 17 | DQ9 | 137 | 18 | DQ8 | 135 |
| 19 | A12 | 132 | 20 | CLK | 128 |
| 21 | A9 | 126 | 22 | A11 | 124 |
| 23 | A7 | 120 | 24 | A8 | 115 |
| 25 | A5 | 112 | 26 | A6 | 110 |
| 27 | WE# | 68 | 28 | A4 | 70 |
| 29 | LDM | 72 | 30 | UDM | 39 |
| 31 | CAS# | 43 | 32 | RAS# | 46 |
| 33 | CS# | 50 | 34 | BA0 | 52 |
| 35 | BA1 | 54 | 36 | A10 | 58 |
| 37 | A0 | 60 | 38 | A1 | 65 |
| 39 | A2 | 67 | 40 | A3 | 69 |

The SDRAM module is female, so J1 is a top-mounted male header rotated into the
channel between J5/J6. SD-card, VGA, and UART use horizontal-entry female
sockets facing outward along the right edge. Each external module group has a
front-silkscreen outline. J4/J5/J6 are bottom-mounted female sockets. All module
power pins use J6's fixed +3V3/GND rails.

The compact PCB outline is 110x96 mm, reduced from the original 150x110 mm
placement canvas.

## Generate and validate

```sh
python3 build_io_board.py
kicad-cli sch erc cyclone_iv_ep4ce6_io_board.kicad_sch
kicad-cli sch export netlist --output net.net cyclone_iv_ep4ce6_io_board.kicad_sch
python3 gen_pcb.py
```

The schematic currently passes KiCad ERC with zero violations. The PCB
generator places eight footprints and both 3D renders complete successfully.

## Before fabrication

1. Measure J4/J5/J6 center positions, pin-1 orientation, connector gender, and
   carrier clearance on the physical EP4CE6 board. The image-derived placement
   and present 110x96 mm outline are not a measured mechanical profile.
2. Verify the Pmod-VGA J2/J3 center spacing is 22.86 mm on the physical module.
3. Confirm that the physical 32 MB module's P1 pinout matches the Tang SDRAM
   V1.1 2x20 map above. The repository has a verified 64 MB V1.1 pinout but no
   independently sourced 32 MB schematic; the shared 256 Mbit x16 interface is
   the current compatibility assumption.
4. Confirm the exact UART module pin order. Its current mapping uses a common
   1x6 Pmod convention and is intentionally treated as provisional.
5. Check the core board's fixed 3.3 V rail current budget for all attached
   modules.
6. Add the matching Quartus top-level ports and QSF assignments. Existing
   projects still target the original board peripherals and do not yet drive
   this carrier's new signal allocation.
7. Route SDRAM as the priority net class, keep traces short, maintain a solid
   return plane, and review the J6-to-J5 split at the intended clock rate.
8. Add mounting features as required and run full DRC. The
   generated PCB currently contains no copper tracks or zones.