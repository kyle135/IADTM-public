# A-E4GX V3.0 Cyclone IV GX Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory targets the A-E4GX V3.0 PCI Express development board fitted
with an Intel/Altera Cyclone IV GX EP4CGX75. The current RTL combines a
dual-core MIPS32 system, DDR2, a PCIe Gen1 x4 endpoint, UART and board-status
indicators. Hardware-specific claims below are separated from features that
are only present in the RTL or generated-IP plan.

## Platform Summary

| Field | Value |
| --- | --- |
| Status | Active source integration; hardware verification is incomplete |
| Maturity | **Timing Closed**; current physical-board programming remains blocked by the documented JTAG-chain issue |
| Board | A-E4GX V3.0 (silkscreen `A-E4GX V30`) |
| FPGA | Cyclone IV GX `EP4CGX75CF23I7N` |
| Package / speed | 484-ball FBGA (`F23`), industrial grade, speed grade -7 |
| Toolchain | Quartus Prime 18.0 Standard Edition |
| Top level | [`hdl/fpga_top.sv`](hdl/fpga_top.sv) |
| Quartus project | [`syn/fpga_top.qpf`](syn/fpga_top.qpf) |
| Current image | Dual-core MIPS32 SoC with DDR2 and PCIe BAR0 test path |

The board family was sold with EP4CGX30, EP4CGX50 and EP4CGX75 variants. This
project's exact Quartus device is `EP4CGX75CF23I7`; do not reuse the constraints
unchanged for another fitted device.

## FPGA Resources

| Resource | EP4CGX75 capacity |
| --- | ---: |
| Logic elements | 73,920 |
| M9K memory blocks | 462 |
| Embedded memory | 4,257,792 bits |
| 18 x 18 multipliers | 198 |
| High-speed transceiver channels | Up to 8 |

These are device capacities, not current design utilization. Consult the
Quartus compilation reports under `syn/output_files/` after a successful local
build for image-specific use.

## Board Hardware

| Category | Board resource |
| --- | --- |
| Clock sources | 25 MHz differential DDR2 reference, 27 MHz GXB/calibration reference and 100 MHz differential PCIe reference |
| Main memory | 64-bit DDR2 SODIMM socket; the retained project configuration describes a 512 MB interface |
| Configuration | Micron `M25P128`, 128 Mbit SPI flash through Active Serial |
| PCI Express | Gen1 x4 edge connector using the Cyclone IV GX hard IP |
| User I/O | Four LEDs, two programmable buttons and one reconfiguration button |
| Expansion | 82 I/O pins from banks 7 and 8, usable as up to 41 LVDS pairs; independent bank-voltage selection |
| Programming | USB-Blaster/JTAG for SRAM configuration; Active Serial for configuration flash |
| Power | PCIe slot power or external 5 V / 12 V DC input |
| Optional variant | Two Marvell 88E1111 Gigabit Ethernet PHYs; not fitted on the documented base-board package |

The 64-bit SODIMM socket was advertised for DDR2-400/533/667/800 modules and
1, 2 or 4 GB capacities. The supplied kit was described as including a 1 GB
DDR2-667 module, while the current RTL comments and generated-IP interface
describe 512 MB. Confirm the installed module and regenerate the memory IP as
needed before relying on either capacity.

## Project Status

### Present in the current source

- Two-core `mips32_1x2` CPU complex
- 64 KiB instruction boot-ROM window
- DDR2 ALTMEMPHY controller and CPU/PCIe arbitration path
- PCIe Gen1 x4 endpoint and a 4 KiB BAR0 scratchpad/loopback path
- UART, GPIO and timer connections through `periph_top`
- LEDs for DDR2 initialization, PCIe link state and PHY/reset status
- Clock-domain crossing and timing constraints for CPU, DDR2 and PCIe domains

### Generated IP required

The top level instantiates vendor-generated blocks that must exist below
`ip/` before the complete project can compile:

- DDR2 ALTMEMPHY controller
- PCI Express Gen1 x4 hard-IP wrapper
- CPU clock PLL and associated generated files
- Optional `altgx` example design if the disabled SFP path is restored

Generated output is intentionally not treated as portable hand-written RTL.
Regenerate it with settings that match the installed memory, the selected FPGA
and Quartus 18.0.

### Not active or not yet verified

- The remaining GXB channels are reserved for an optional 3.125 Gbit/s SFP
  design, but the SFP ports and instance are currently commented out.
- The optional dual-Ethernet board variant is described by retained
  schematics; the base kit does not populate those PHYs.
- The most recent Linux bring-up note records a detectable USB-Blaster but a
  broken JTAG chain. The full image has therefore not been confirmed on this
  physical board.
- The repository has legacy Windows PCIe utilities but no maintained Linux
  kernel driver or userspace BAR test program.
- `syn/fpga_top.qsf` selects the 484-ball `F23` device but retains a stale
  `DEVICE_FILTER_PIN_COUNT 672` line. The exact device assignment takes
  precedence; remove or correct that filter during the next constraints pass.

## Current Architecture

```text
                       +--------------------+
                       | 2-core MIPS32 SoC  |
                       +----+----------+----+
                            |          |
                     boot/periph     AHB data
                            |          |
                  +---------+--+   +---v----------------+
                  | ROM, UART, |   | CPU / PCIe DDR arb |
                  | GPIO,timer |   +---------+----------+
                  +------------+             |
                                      Avalon-MM 64-bit
                                             |
                                      +------v-------+
                                      | DDR2 SODIMM  |
                                      +--------------+

    PCIe Gen1 x4 hard IP <--> BAR0 loopback <--> arbiter / DDR path
```

The 27 MHz board clock feeds the control/CPU clocking path, the 25 MHz input is
the DDR2 PLL reference, and the PCIe block consumes the dedicated 100 MHz
reference. The generated DDR2 PHY and PCIe hard IP create additional clock
domains covered by [`syn/fpga_top.sdc`](syn/fpga_top.sdc).

## Address Map

| Address range | Size | Function | Notes |
| --- | ---: | --- | --- |
| `0x1000_0000` - `0x1000_FFFF` | 64 KiB | CPU peripherals | UART, GPIO, timer and interrupt path through `periph_top` |
| `0x1FC0_0000` - `0x1FC0_FFFF` | 64 KiB | Instruction boot ROM | Initialized from `boot_rom.hex` |
| `0x8000_0000` - `0x8FFF_FFFF` | 256 MiB | CPU-visible DDR2 window | Current CPU decoder window; smaller than the 512 MB physical-interface description |
| `0xFE00_0000` - `0xFE00_0FFF` | 4 KiB | PCIe BAR0 test window | Must match the PCIe IP-wizard BAR0 setting |

The table records the decoder comments in the current RTL. Reconcile the
256 MiB CPU window, 512 MB controller description and actual SODIMM capacity
before extending software beyond the first mapped window.

## Repository Layout

| Path | Purpose |
| --- | --- |
| `hdl/` | Board top level, DDR arbiter, CDC bridge and PCIe BAR0 loopback |
| `hvl/` | Retained testbenches for the top level and DDR arbiter |
| `ip/` | Location for generated Quartus IP |
| `syn/` | Quartus project, constraints and timing setup |
| `sw/` | Legacy Windows PCIe driver collateral |
| `doc/` | Schematics, pin map, datasheets and protocol references |

## Build and Program

Tool paths are inherited from [`../../../inc/tools.mk`](../../../inc/tools.mk).

```bash
cd altera/cyclone_iv_ep4cgx75
make synth
make fit
make asm
make sta
```

Run the complete compile with:

```bash
make bit
```

After a successful build, program the volatile `.sof` image with:

```bash
make program
```

`make program` uses the `CABLE` Make variable. Override it when the local cable
name differs from the retained default:

```bash
make program CABLE='USB-Blaster [1-1]'
```

Use `jtagconfig` or `quartus_pgm -l` from the active Quartus installation to
list the actual cable name. A report of `Unable to read device chain - JTAG
chain broken` usually points to board power, cable orientation, header contact
or another unpowered device in the chain.

## Hardware Documentation

- [`doc/Schematics/`](doc/Schematics/) contains the main-board, power, DDR2 and
  optional-Ethernet schematics plus `board_PIN_IO.xls`.
- [`doc/Datasheets/`](doc/Datasheets/) contains configuration-flash and power
  component datasheets.
- [`doc/Protocols/`](doc/Protocols/) contains the retained Avalon interface
  reference.
- [`doc/ug_ddr_sdram.pdf`](doc/ug_ddr_sdram.pdf) is the retained DDR SDRAM IP
  user guide.

The previously recorded `rzrd.net` page for the EP4CE6 board is not a source
for this A-E4GX board, so it is deliberately not cited here.
