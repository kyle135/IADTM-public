# Cyclone IV EP4CGX150 module carrier

This directory contains the production source for a passive carrier that mates a QMTECH EP4CGX150 core board to the stock peripheral modules used by the current FPGA design. It replaces the obsolete custom HyperRAM/PS2 daughterboard previously kept here.

The generated board is 67.1 mm x 84.1 mm with four copper layers. CN1 and CN2 mount on the bottom and mate to the core board's J5 (U5) and J4 (U4) connectors. CN3 through CN8 mount on top for the peripheral modules. The CN1/CN2 center spacing is 61.0 mm.

## How the boards stack

The core board's two 2x32 female sockets are on the side opposite the FPGA, and CN1/CN2 point down from the carrier's bottom. The two boards therefore meet back to back: the core board lies FPGA-side down with its sockets facing up, and the carrier sits on it with the modules on top. The core board's DC jack (about 11 mm) and boxed JTAG header (about 9 mm) face down, so the stack needs feet or standoffs at least that tall.

Pin 1 decides which socket each connector meets. On the core board, U4's pin 1 is on the row nearer the board edge and U5's is on the row nearer the FPGA, both at the end away from the DC jack. CN1's pin 1 is on its inner row and CN2's on its outer row, so CN1 can only meet U5 and CN2 only U4. That is why `build_carrier.py` wires CN1 with J5/CONN B and CN2 with J4/CONN A, and why the FPGA design puts the Tang SDRAM and microSD signals on U5's balls.

The header pinout follows QMTECH's schematic (core-board manual Figure 2-9): GND on pins 1-2, 5-6 and 61-62, 3V3 on 3-4, VIN on 63-64, and FPGA I/O on 7-60. The carrier ties the GND pins to its ground, leaves the core board's 3V3 pins open, and takes VIN from 63-64.

## Interfaces

| Carrier | Mating interface | Fitted connector | Side |
| --- | --- | --- | --- |
| CN1 | QMTECH J5 (U5) | Samtec TSW-132-07-G-D, 2x32 | Bottom |
| CN2 | QMTECH J4 (U4) | Samtec TSW-132-07-G-D, 2x32 | Bottom |
| CN3 | Tang SDRAM V1.1 | Samtec TSM-120-01-L-DV, 2x20 | Top |
| CN4 | iCESugar Pmod microSD | Samtec SSM-106-L-DV, 2x6 | Top |
| CN5 | Digilent Pmod SF3 | Samtec SSM-106-L-DV, 2x6 | Top |
| CN6 | CP2102 USB UART | Samtec SSM-105-L-SV, 1x5 | Top edge |
| CN7 | iCESugar VGA J2 | Samtec SSM-106-L-DV, 2x6 | Top |
| CN8 | iCESugar VGA J3 | Samtec SSM-106-L-DV, 2x6 | Top |

CN6 is horizontal at the board's top edge. Use a CP2102 adapter whose 1x5 header is on the end of the module and whose pin order is `[3V3, TXD, RXD, GND, +5V]`; install it with the module body and USB connector projecting outward. CN7 and CN8 are separate sockets with their pin-1 centers aligned and spaced 22.86 mm apart, matching the VGA module drawing. CN3 is the male-up 2x20 socket for the female Tang SDRAM module.

The front silkscreen uses small line icons and short labels to identify the Tang SDR SDRAM, microSD, SPI flash, USB UART, and the two VGA interfaces.

The Pmod signals are translated from the logical row-major naming in the FPGA documentation to the interleaved physical pad numbering used by KiCad's 2x6 connector footprint. The iCESugar modules (microSD, VGA J2/J3) number their second row backwards, so pin 12 sits across from pin 1 and both rows end in GND and 3V3; the FPGA pin assignment places each of their signals where that pin physically lands, and pads 9-12 of CN4, CN7 and CN8 carry the module power.

## Power

The carrier creates its own +3V3 rail from header VIN with an AMS1117-3.3 linear regulator (SOT-223, LCSC C6186, a JLCPCB Basic part). The core board's VIN is 5 V from its DC jack or USB-C, so a linear regulator is enough; ST's LDL1117S33R (LCSC C435835) has the same pinout and pads and can replace it.

- 4.6 V to 6 V input in practice (about 1.1 V dropout at 0.5 A; absolute maximum 15 V)
- 3.3 V fixed output, 1 A maximum; at the expected 300 mA of module load it dissipates about 0.5 W, spread by the tab trace and three vias into the +3V3 plane
- 10 uF input capacitor
- two 22 uF output capacitors
- VIN, +3V3, and GND test points (left unfitted; probe their plated holes)

Until 2026-11-18 the carrier used an AP63203WU-7 buck converter (3.8 V to 32 V input); it was replaced because JLCPCB could not supply it or its inductor.

The core board's J4/J5 +3V3 pins are deliberately not connected. This prevents the carrier regulator from being paralleled with the core board regulator. Before power is applied, verify which J4/J5 pins supply VIN and confirm that their voltage and current capacity are compatible with the AP63203 and installed modules.

## PCB construction

| Layer | Use |
| --- | --- |
| F.Cu | Components and signals |
| In1.Cu | GND plane |
| In2.Cu | +3V3 plane |
| B.Cu | Signals and bottom connectors |

The release generator uses the routing, clearances, stackup, footprints, net assignments, and connector placement encoded in `build_carrier_pcb.py`. Do not hand-edit generated schematic or PCB output without making the equivalent source-generator change.

## Source and generation

- `gen_io_board.py`: symbol and schematic primitives, including authoritative J4/J5 pin-table parsing
- `build_carrier.py`: carrier schematic, net mapping, exact parts, and power stage
- `build_carrier_pcb.py`: board outline, layer stack, placement, routing, planes, and placement assertions
- `release_carrier.sh`: gated fabrication and assembly export

Generate a complete release from this directory:

```sh
./release_carrier.sh
```

The script regenerates the schematic and PCB, requires clean ERC, normal DRC, and schematic-parity DRC, then creates `fabrication/` containing:

- BOM CSV
- schematic PDF
- Gerbers and fabrication ZIP
- plated and non-plated drill files, maps, and report
- front and bottom assembly PDFs
- front and mirrored rear copper routing PDFs and PNGs
- component position CSV files
- `jlcpcb/`: JLCPCB assembly BOM and CPL for every part except the test points (top-side SMD parts and sockets, bottom-side through-hole CN1/CN2; Standard PCBA, both sides), written by `build_carrier_jlcpcb.py` (part centres from the pads' outer extent), and `not_fitted.csv` listing the test points left unfitted
- board STEP model
- top, bottom, and isometric 3D renders
- SHA256 checksums

The root-level `pcb_top_routed.png` and `pcb_bottom_routed.png` files are refreshed from these copper plots on every release. They are routing views, not component renderings. `pcb_routing_overview.png` overlays front copper in red and rear copper in blue so via and pad transitions can be followed across both signal layers; the GND and +3V3 inner planes are intentionally omitted from this overview.

## Current validation

The 2026-11-18 release, generated with KiCad 10.0.8, has passed:

- ERC: 0 errors and 0 warnings
- PCB DRC: 0 violations and 0 unconnected items
- schematic/PCB parity: 0 footprint errors
- all 15 fitted references have manufacturer, exact MPN, and datasheet metadata
- all 15 fitted footprints resolve to installed 3D component models
- CN1/CN2 center spacing assertion: exactly 61.0 mm
- Gerber ZIP integrity check
- STEP and assembly-document export

These checks prove internal CAD consistency. They do not prove the external module dimensions, connector mating heights, core-board clearances, or the electrical capability of the physical VIN source.

## Manufacturing release gate

Complete and sign `FABRICATION_SIGNOFF.md` against the actual core board and every actual module before ordering an assembled production run. Build and electrically test one prototype before a volume order. No CAD-only process can honestly guarantee a flawless first build without those physical checks.

## Retired sources

`build_io_board.py`, `gen_pcb.py`, `route_io_board.py`, and the legacy sub-sheets belong to the obsolete custom daughterboard. They are not called by `release_carrier.sh` and are not production sources for this carrier. The local MD-60S footprint/model is likewise unused by the carrier.
