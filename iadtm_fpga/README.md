# IADTM FPGA Platform Support

This directory contains the board-level FPGA projects for the IADTM workspace.
It includes vendor-specific top levels, constraints, build automation, carrier
board designs, and archived experiments for Intel/Altera and AMD/Xilinx devices.

The terms used in this document have distinct meanings:

- **FPGA resources** are device capacities such as logic, embedded RAM, DSP
  blocks, and high-speed transceivers.
- **Board resources** are physical components such as clocks, external memory,
  LEDs, video outputs, connectors, and configuration flash.
- **Project images** are the systems implemented on a board, such as a MIPS SoC,
  Sega Master System, NES, or TurboGrafx-16 target.
- **Carrier boards** are separate PCB projects and are not additional FPGA
  platforms.

## Directory Map

- [`altera/cyclone_iv_ep4cgx75/`](altera/cyclone_iv_ep4cgx75/README.md) â€”
  Cyclone IV GX EP4CGX75 PCIe board
- [`altera/cyclone_iv_ep4cgx150/`](altera/cyclone_iv_ep4cgx150/README.md) â€”
  Cyclone IV GX EP4CGX150 QMTECH core board
- [`altera/rzrd_altera_cyclone_iv/`](altera/rzrd_altera_cyclone_iv/README.md) â€”
  Cyclone IV E EP4CE6 RZRD development board
- [`altera/boards/`](altera/boards/README.md) â€” KiCad carrier-board projects
- [`altera/_archive/`](altera/_archive/) â€” archived Intel/Altera experiments
- [`xilinx/XCK70T/`](xilinx/XCK70T/README.md) â€” Kintex-7 XC7K70T PCIe board
- [`xilinx/basys2_xc3s250e/`](xilinx/basys2_xc3s250e/README.md) â€” Spartan-3E
  XC3S250E Basys 2 console targets
- [`inc/`](inc/) â€” shared toolchain discovery, helper scripts, and Make
  fragments

## Platform Summary

| Status | Board | FPGA | Primary toolchain | Project directory |
| --- | --- | --- | --- | --- |
| Active | A-E4GX V3.0 PCIe x4 board | Cyclone IV GX `EP4CGX75CF23I7N` | Quartus Prime 18.0 | [`altera/cyclone_iv_ep4cgx75/`](altera/cyclone_iv_ep4cgx75/README.md) |
| Active / bring-up | QMTECH core board | Cyclone IV GX `EP4CGX150DF27I7` | Quartus Prime 18.0 | [`altera/cyclone_iv_ep4cgx150/`](altera/cyclone_iv_ep4cgx150/README.md) |
| Active | RZRD Cyclone IV board V3.0 | Cyclone IV E `EP4CE6E22C8N` | Quartus Prime 18.0 | [`altera/rzrd_altera_cyclone_iv/`](altera/rzrd_altera_cyclone_iv/README.md) |
| Active | HVS HYVISION PCIE-OPT01 Rev F | Kintex-7 `XC7K70T-1FBG676` or `-2` | Vivado 2023.2 | [`xilinx/XCK70T/`](xilinx/XCK70T/README.md) |
| Build-proven | Digilent Basys 2 | Spartan-3E `XC3S250E-4CPG132` | Xilinx ISE 14.7 | [`xilinx/basys2_xc3s250e/`](xilinx/basys2_xc3s250e/README.md) |
| Archived / experimental | Intel Arria 10 GX development kit | Arria 10 GX `10AX115S2F45I1SG` | Quartus Prime Pro 24.1 | [`altera/_archive/Arria10GX_10AX115/`](altera/_archive/Arria10GX_10AX115/README.md) |

Status values summarize the local project documentation; the builds were not
re-run as part of this documentation update.

## FPGA Resource Comparison

Logic terminology differs by FPGA family, so values in the **Logic fabric**
column use the vendor's native metric and should not be compared as if they
were identical units.

| Board | Device | Logic fabric | Embedded RAM | DSP / multipliers | High-speed serial transceivers |
| --- | --- | ---: | ---: | ---: | ---: |
| RZRD Cyclone IV | `EP4CE6E22C8N` | 6,272 LEs | 276,480 bits (30 M9K) | 15 Ã— 18Ã—18 multipliers | None |
| A-E4GX V3.0 | `EP4CGX75CF23I7N` | 73,920 LEs | 4,257,792 bits (462 M9K) | 198 Ã— 18Ã—18 multipliers | Up to 8 |
| QMTECH EP4CGX150 | `EP4CGX150DF27I7` | 149,760 LEs | 6,635,520 bits (720 M9K) | 360 Ã— 18Ã—18 multipliers | Up to 8 |
| Digilent Basys 2 | `XC3S250E-4CPG132` | 2,448 slices; 4,896 4-input LUTs | 216 Kbit (12 RAMB16) | 12 Ã— 18Ã—18 multipliers | None |
| HYVISION PCIE-OPT01 | `XC7K70T-1FBG676` or `-2` | 65,600 logic cells; 41,000 LUTs | 4,860 Kbit (135 Ã— 36 Kbit BRAM) | 240 DSP48E1 slices | 8 GTX |
| Arria 10 development kit | `10AX115S2F45I1SG` | 427,200 ALMs | Approximately 53 Mbit (2,713 M20K) | 1,518 variable-precision DSP blocks | 48 |

## Platform Details

Every platform below uses the same field order so hardware and project status
can be compared without mixing chip resources with board peripherals.

### A-E4GX V3.0 â€” Cyclone IV GX EP4CGX75

- **Status:** Active board and PCIe/DDR2 project; the local README records a
  board/cable/power-side JTAG-chain issue during Linux bring-up.
- **Project:** [`altera/cyclone_iv_ep4cgx75/`](altera/cyclone_iv_ep4cgx75/README.md)
- **FPGA:** `EP4CGX75CF23I7N`, 484-ball FBGA, industrial temperature grade,
  speed grade -7
- **Clock sources:** 27 MHz and 25 MHz oscillators
- **On-board memory:** 64-bit DDR2 SODIMM socket; supports 1, 2, or 4 GB
  modules; the current project configuration uses 512 MB
- **Configuration storage:** Micron `M25P128`, 128 Mbit SPI flash
- **Power:** PCIe slot power or an external 5 V/12 V barrel supply
- **User I/O:** Four LEDs, two programmable buttons, and one reconfiguration
  button
- **Interfaces:** PCIe Gen1 x4; optional-board variant with two Marvell
  88E1111 Gigabit Ethernet PHYs
- **Expansion:** 82 I/O pins from banks 7 and 8, usable as up to 41 LVDS pairs;
  independently selectable bank voltages
- **Programming:** USB-Blaster/JTAG for volatile configuration and Active
  Serial for configuration flash
- **Project image:** PCIe endpoint, DDR2 controller, and board-level integration
- **Hardware documents:** [`doc/Schematics/`](altera/cyclone_iv_ep4cgx75/doc/Schematics/)

### QMTECH Core Board â€” Cyclone IV GX EP4CGX150

- **Status:** Full fit and timing data are documented; JTAG detects the FPGA,
  but the latest recorded hardware configuration attempt fails because
  `CONF_DONE` remains low.
- **Project:** [`altera/cyclone_iv_ep4cgx150/`](altera/cyclone_iv_ep4cgx150/README.md)
- **FPGA:** `EP4CGX150DF27I7`, 672-pin FBGA, industrial temperature grade,
  speed grade -7
- **Clock sources:** 50 MHz oscillator; the current PLL produces 100, 50, and
  20 MHz domains
- **On-board memory:** 32 MB SDR SDRAM
- **Configuration storage:** EPCS-compatible Active Serial device; the design
  also uses a 32 MB Digilent Pmod SF3 for firmware storage
- **Power:** Core-board DC input; external modules use a carrier-local 3.3 V
  regulator supplied from header VIN, while the CP2102 is USB-powered
- **User I/O:** Two on-board LEDs and reset key, plus planned/module-connected
  LEDs and buttons
- **Interfaces:** 12-bit VGA, CP2102 USB-to-UART, Pmod SF3 SPI NOR, and 4-bit
  microSD through direct-plug modules
- **Expansion:** Two 2Ã—32 J4/J5 headers with 108 usable 3.3 V single-ended I/O
  positions in the documented mapping
- **Programming:** USB-Blaster/JTAG, OpenOCD support, and EPCS Active Serial
- **Project image:** Quad-core MIPS32 Release 1 SoC with CP1, TLB, boot ROM,
  APB peripherals, 32 MB main SDRAM, and a 64 MB Tang SDRAM module
- **Hardware documents:** Board manuals are in
  [`doc/`](altera/cyclone_iv_ep4cgx150/doc/)

### RZRD Board V3.0 â€” Cyclone IV E EP4CE6

- **Status:** Active simulation and board-bring-up target; Verilator smoke and
  Quartus build/program flows are provided. The EP4CE6 is too small for the
  repository's complete MIPS32 configuration.
- **Project:** [`altera/rzrd_altera_cyclone_iv/`](altera/rzrd_altera_cyclone_iv/README.md)
- **FPGA:** `EP4CE6E22C8N`; Quartus device name `EP4CE6E22C8`; 144-pin EQFP,
  speed grade -8
- **Clock sources:** 50 MHz oscillator
- **On-board memory:** Hynix `HY57V641620`-class 64 Mbit / 8 MB SDR SDRAM,
  16-bit data bus
- **Configuration storage:** `EPCS16N`, 16 Mbit serial configuration device
- **Power:** 5 V through the DC input or USB power connector
- **User I/O:** Active-low reset, four active-low user keys, four active-low
  LEDs, a four-position DIP switch sharing the key inputs, four-digit
  seven-segment display, buzzer, and IR receiver
- **Interfaces:** On-board 3-bit RGB VGA, RS-232 through MAX3232, PS/2, two I2C
  buses with LM75A-class temperature sensor and AT24C08 EEPROM, and a parallel
  HD44780-compatible LCD header
- **Expansion:** General-purpose headers; the separate P2 VGA/microSD module
  supplies RGB565 VGA and SPI-mode microSD for console targets
- **Programming:** JTAG `.sof` for volatile configuration and Active Serial
  `.pof` for nonvolatile configuration
- **Project images:** MOS 6502/EhBASIC platform plus shared SMS, NES, and TG16
  source trees described under [Shared Console Targets](#shared-console-targets)
- **Hardware documents:** [Board manual](altera/rzrd_altera_cyclone_iv/doc/dev_board_manual.pdf),
  [P2 module notes](altera/rzrd_altera_cyclone_iv/doc/P2_VGA_SD_Module_Pinout.md),
  and [Quartus assignments](altera/rzrd_altera_cyclone_iv/syn/fpga_top.qsf)

### HVS HYVISION PCIE-OPT01 Rev F â€” Kintex-7 XC7K70T

- **Status:** Active Vivado integration project; the six-pin JTAG header signal
  order remains undocumented in the local hardware notes.
- **Project:** [`xilinx/XCK70T/`](xilinx/XCK70T/README.md)
- **FPGA:** `XC7K70T-1FBG676` or `XC7K70T-2FBG676`, 676-ball FBGA
- **Clock sources:** 50 MHz system, 200 MHz differential DDR2, 100 MHz PCIe,
  and 156.25 MHz SFP references
- **On-board memory:** 256 MB DDR2-800, 32-bit data bus
- **Configuration storage:** On-board SPI configuration flash
- **Power:** Supplied by the PCIe slot
- **User I/O:** Eight SMD LEDs, four panel LEDs, two switches, and UART TX/RX
  on the user header
- **Interfaces:** PCIe Gen2 x4, two SFP/SFP+ cages, UART, and general-purpose
  user header
- **Expansion:** J5 general-purpose I/O header
- **Programming:** Six-pin 1.25 mm JTAG header; use the local pin-finder notes
  before connecting a cable
- **Project image:** Dual-core MIPS32 SoC with boot ROM, DDR2 arbitration,
  peripherals, and a PCIe BAR0 scratchpad
- **Hardware documents:** [Platform README](xilinx/XCK70T/README.md),
  [XDC constraints](xilinx/XCK70T/syn/fpga_top.xdc), and
  [`doc/`](xilinx/XCK70T/doc/)

### Digilent Basys 2 â€” Spartan-3E XC3S250E

- **Status:** SMS, NES, and TG16 targets complete synthesis, place-and-route,
  timing, and bitstream generation according to the local implementation
  reports.
- **Project:** [`xilinx/basys2_xc3s250e/`](xilinx/basys2_xc3s250e/README.md)
- **FPGA:** `XC3S250E-4CPG132`, 132-pin CPBGA, speed grade -4
- **Clock sources:** Board-selectable 25, 50, or 100 MHz oscillator; current
  constraints use 50 MHz
- **On-board memory:** FPGA block RAM only for the current targets
- **Configuration storage:** Xilinx Platform Flash
- **Power:** USB or the board's external power input
- **User I/O:** Eight LEDs, eight slide switches, four push-buttons, and a
  four-digit seven-segment display
- **Interfaces:** 8-bit VGA, PS/2, USB programming/data interface, and four
  six-pin expansion headers
- **Expansion:** Four 6-pin connectors
- **Programming:** On-board USB programming interface; generated image is
  `<target>/build/basys2.bit`
- **Project images:** Sega Master System, Nintendo Entertainment System, and
  TurboGrafx-16/PC Engine
- **Hardware documents:** [Shared UCF constraints](xilinx/basys2_xc3s250e/basys2.ucf)
  and [platform README](xilinx/basys2_xc3s250e/README.md)

### Intel Arria 10 GX Development Kit â€” Archived

- **Status:** Archived experimental target; Quartus pin locations and several
  generated IP blocks remain incomplete, so it is not an active build target.
- **Project:** [`altera/_archive/Arria10GX_10AX115/`](altera/_archive/Arria10GX_10AX115/README.md)
- **FPGA:** `10AX115S2F45I1SG`, F45 1517-ball BGA, speed grade -1
- **Clock sources:** 100 MHz system and PCIe references, 156.25 MHz QSFP
  reference, programmable FMC clocks, and external SMA clock input
- **On-board memory:** 2 GB DDR4 SODIMM
- **Configuration storage:** 512 Mbit EPCQ-L serial flash
- **Power:** External 12 V DC supply
- **User I/O:** Four user LEDs, configuration/power indicators, two buttons,
  four-position user DIP switch, and RS-232/UART
- **Interfaces:** PCIe Gen2 x4, four QSFP+ cages, FMC HPC, FMC LPC, and UART
- **Expansion:** VITA 57.1 FMC HPC and LPC connectors
- **Programming:** On-board USB-Blaster II, external JTAG, and Active Serial
- **Project image:** Archived MIPS/DDR4/PCIe integration experiment
- **Hardware documents:** [Archived platform README](altera/_archive/Arria10GX_10AX115/README.md)

## Shared Console Targets

The console source trees live under
[`xilinx/basys2_xc3s250e/`](xilinx/basys2_xc3s250e/), but they serve two build
contexts:

| Target | CPU | Basys 2 status | EP4CE6 collateral |
| --- | --- | --- | --- |
| [Sega Master System](xilinx/basys2_xc3s250e/sms/README.md) | Zilog Z80-compatible `zil_z80` | ISE build and timing pass | Quartus project, RZRD pinout, Verilator tests |
| [Nintendo Entertainment System](xilinx/basys2_xc3s250e/nes/README.md) | MOS 6502-compatible `mos_6502` | ISE build and timing pass | Quartus project, staged NES/PPU/APU tests |
| [TurboGrafx-16 / PC Engine](xilinx/basys2_xc3s250e/tg16/README.md) | Hudson Soft HuC6280-compatible `huc_6280` | ISE build and timing pass | Quartus project and staged TG16 tests |

Build a Basys 2 image from the parent directory:

```bash
cd xilinx/basys2_xc3s250e
make TARGET=sms bit
make TARGET=nes bit
make TARGET=tg16 bit
```

Run a retained EP4CE6 Quartus build from the target directory:

```bash
cd xilinx/basys2_xc3s250e/sms
make bit
```

## Carrier-Board Projects

| Carrier project | Intended host | Current repository status |
| --- | --- | --- |
| [`cyclone_iv_ep4ce6_io_board`](altera/boards/cyclone_iv_ep4ce6_io_board/README.md) | Compact EP4CE6 core module | KiCad schematic passes ERC; generated PCB is unrouted and mechanical dimensions require physical verification |
| [`cyclone_iv_ep4cgx150_io_board`](altera/boards/cyclone_iv_ep4cgx150_io_board/README.md) | QMTECH EP4CGX150 J4/J5 | Experimental daughterboard schematic and PCB foundation; routing and several component/mechanical choices remain open |

These PCB projects are separate from the FPGA platform projects. Their local
READMEs contain fabrication blockers and must be reviewed before ordering
hardware.

## Shared Toolchain Setup

Common vendor-path configuration lives in [`inc/tools.mk`](inc/tools.mk). It
defines the tool roots used by the board Makefiles, including:

- `ALTERA_HOME` and `QUARTUS_BIN`
- `XILINX_HOME` and `XILINX_VIVADO_HOME`
- Verilator, `sv2v`, Icarus Verilog, and other open-source simulation/lint tools

The file also includes shared FPGA tooling from the `iadtm_ip` workspace so
board projects and reusable IP use the same build conventions.

## Build Entry Points

Quartus platforms use the common `synth`, `fit`, `asm`, `sta`, `bit`, and
`program` targets where supported:

```bash
cd altera/cyclone_iv_ep4cgx75
make bit
make program
```

```bash
cd altera/cyclone_iv_ep4cgx150
make bit
make program
```

```bash
cd altera/rzrd_altera_cyclone_iv
make verilator_smoke
make bit
make program
```

The Kintex-7 target uses Vivado batch mode:

```bash
cd xilinx/XCK70T
make synth
make pnr
make bit
make sta
```

## Known Hardware-Verification Gaps

- The EP4CGX75 README records a broken JTAG-chain symptom that still requires
  board, cable, and power checks.
- The EP4CGX150 JTAG path detects the FPGA, but the latest configuration attempt
  records `CONF_DONE` low; its microSD path is implemented but not card-validated.
- The RZRD P2 VGA/microSD Rev A mapping is not yet verified against the specific
  physical unit documented in the console-target READMEs.
- The HYVISION board's six-pin JTAG connector order is not documented.
- The archived Arria 10 project still has incomplete pin placement and generated
  IP.
- Both KiCad carrier projects have fabrication blockers listed in their local
  READMEs.

## Adding or Updating a Platform

Keep new platform entries in the same order used above:

1. Status
2. Project directory
3. Exact FPGA ordering code, package, and speed grade
4. Clock sources
5. On-board memory
6. Configuration storage
7. Power input
8. User I/O
9. Board interfaces
10. Expansion connectors
11. Programming methods
12. Project images
13. Hardware documentation

Record unverified facts explicitly as **unverified** or **TBD** rather than
inferring them from a visually similar board.

## Device References

- [Intel Cyclone IV E product table](https://www.intel.com/content/www/us/en/products/details/fpga/cyclone/iv/e/products.html)
- [Intel Cyclone IV GX product table](https://www.intel.com/content/www/us/en/products/details/fpga/cyclone/iv/gx/products.html)
- [AMD Spartan-3E FPGA Family Data Sheet (DS312)](https://docs.amd.com/go/en-US/ds312)
- [AMD Kintex-7 product table](https://www.amd.com/en/products/adaptive-socs-and-fpgas/fpga/kintex-7.html)
- [Intel Arria 10 Device Overview](https://www.intel.com/content/www/us/en/docs/programmable/683332/)