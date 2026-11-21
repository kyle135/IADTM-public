# Fabrication signoff

Project: QMTECH EP4CGX150 passive module carrier  
PCB revision / commit: ____________________  
Reviewer: ____________________  
Date: ____________________

Do not release a production quantity until every required item is checked and the prototype gate has passed.

## Generated-design checks

These checks are enforced by `release_carrier.sh`:

- [ ] Schematic and PCB regenerated from source without errors
- [ ] ERC reports zero violations
- [ ] PCB DRC reports zero violations and zero unconnected items
- [ ] Schematic/PCB parity check reports zero violations
- [ ] BOM lists 15 fitted references with manufacturer, MPN, and datasheet
- [ ] Gerber ZIP passes an integrity check
- [ ] Gerber and drill files have been viewed in an independent CAM viewer
- [ ] Fabrication checksums match the files sent to the manufacturer

## Core-board measurements

Measure the actual QMTECH board; do not infer these from photographs.

- [ ] J4/J5 center spacing is 61.0 mm
- [ ] J4 and J5 each have 2x32 contacts on 2.54 mm pitch
- [ ] J4/J5 female sockets are on the side opposite the FPGA (the boards stack back to back)
- [ ] U4 pin 1 is on the row nearer the board edge and U5 pin 1 on the row nearer the FPGA, both at the end away from the DC jack, so CN1 meets U5 and CN2 meets U4
- [ ] Pins 1-2, 5-6 and 61-62 are GND, 3-4 are 3V3 and 63-64 are VIN on the physical board (continuity check)
- [ ] Feet or standoffs clear the core board's DC jack and JTAG header, which face down in the stack
- [ ] Pin 1 location and row numbering match CN1/CN2 silkscreen and schematic
- [ ] TSW-132-07-G-D pin size and 7.0 mm post length mate correctly
- [ ] Carrier outline clears all core-board components, hardware, and enclosure features
- [ ] Bottom connector solder joints remain accessible and mechanically supported
- [ ] Required board-to-board separation is compatible with component heights

Measured spacing: __________ mm  
Required separation: __________ mm

Caliper readings, 2026-11-18 (pointed jaws, likely seated against the near wall of each hole, so
each reads about one hole width, 1.0-1.24 mm, under centre to centre): pin 1 to pin 63, 77.5 mm
(78.74 expected); U5 outer row to U4 outer row, 62.3 mm (63.54); U5 inner row to U4 inner row,
57.5 mm (58.46); board width 66.8 mm (67.1); board edge to pin 1, 1.2 mm. The outer-minus-inner
difference (4.8 mm against 5.08) and the equal shortfall on the first two readings fit 2.54 mm
pitch and a 61.0 mm spacing; accepted as such. Confirm by seating TSW-132-07-G-D headers in the
bare carrier before assembly.

## Module fit checks

Use the exact modules intended for assembly.

- [ ] Tang SDRAM V1.1 pin count, pitch, pin 1, body envelope, and mating height fit CN3
- [ ] iCESugar Pmod microSD pin count, pitch, pin 1, body envelope, and mating height fit CN4
- [ ] Digilent Pmod SF3 pin count, pitch, pin 1, body envelope, and mating height fit CN5
- [ ] CP2102 UART pin order, pitch, pin 1, body envelope, and mating height fit CN6
- [ ] CP2102 adapter has an end-mounted 1x5 header and `[3V3, TXD, RXD, GND, +5V]` pin order
- [ ] CP2102 module fits CN6 with its USB connector accessible beyond the top edge
- [ ] iCESugar VGA J2/J3 gauge-fit CN7/CN8 at 22.86 mm pin-1 spacing
- [ ] All modules can be inserted and removed without colliding with another module
- [ ] USB, VGA, SD, and other user-accessed connectors remain physically accessible
- [ ] No module body or exposed conductor can contact carrier solder joints or test points

## Electrical checks before assembly

- [ ] J4/J5 VIN source pins are confirmed against the physical core board
- [ ] VIN is 5 V nominal: at least 4.6 V at full load and no more than 6 V (AMS1117-3.3 dropout and dissipation)
- [ ] Worst-case module load is below the 1 A regulator rating, and (VIN - 3.3 V) x load stays under about 1 W
- [ ] Core-board source, connector, trace, and regulator current limits support that load
- [ ] Core J4/J5 +3V3 pins are verified isolated from carrier +3V3
- [ ] Module I/O voltage levels are all compatible with 3.3 V FPGA I/O
- [ ] Inrush, back-powering, and USB-powered-module behavior have been reviewed

Measured VIN: __________ V  
Estimated worst-case +3V3 load: __________ A

## Bare-board inspection

- [ ] Board dimensions and connector centers match drawing/measurement
- [ ] Layer order is F.Cu / In1.Cu GND / In2.Cu +3V3 / B.Cu
- [ ] Copper weight, dielectric thickness, finish, solder mask, and stackup are approved
- [ ] PTH finished-hole diameters fit connector and test-point leads
- [ ] Board outline, plating, solder mask, and silkscreen match CAM review
- [ ] Continuity and isolation are tested, especially VIN, +3V3, and GND
- [ ] No short exists between carrier +3V3 and the isolated core +3V3 contacts

## Prototype power-up

Use a current-limited bench supply for first power-up with modules removed.

- [ ] Resistance checks show no short from VIN or +3V3 to GND
- [ ] First power-up current is normal
- [ ] TP2 measures 3.27 V to 3.33 V under no load
- [ ] +3V3 ripple and load-step behavior are acceptable under representative load
- [ ] Regulator temperature is acceptable at worst-case load
- [ ] Modules are installed one at a time and each interface passes a functional test
- [ ] Full-system test passes with all modules fitted simultaneously
- [ ] Power cycling, reset, USB attach/detach, and removable-media operations pass

No-load +3V3: __________ V  
Full-load +3V3: __________ V  
Maximum regulator temperature: __________ C

## Approval

- [ ] One fully assembled prototype has passed all checks above
- [ ] Any prototype findings have been incorporated and the release regenerated
- [ ] Final fabrication package has been independently reviewed

Electrical approval: ____________________  Date: __________  
Mechanical approval: ____________________  Date: __________  
Production approval: ____________________  Date: __________
