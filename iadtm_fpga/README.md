# IADTM FPGA Platform Support

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../ISSUES.md).

This directory contains the board-level FPGA projects for the IADTM workspace.
It includes vendor-specific top levels, constraints, build automation, carrier
board designs, and shared tooling for Intel/Altera and AMD/Xilinx devices.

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

- [`altera/cyclone_iv/a-e4gx75/`](altera/cyclone_iv/a-e4gx75/README.md) —
  Cyclone IV GX EP4CGX75 PCIe board
- [`altera/cyclone_iv/qmtech_ep4cgx150/`](altera/cyclone_iv/qmtech_ep4cgx150/README.md) —
  Cyclone IV GX EP4CGX150 QMTECH core board
- [`altera/cyclone_iv/rzrd_ep4ce6/`](altera/cyclone_iv/rzrd_ep4ce6/README.md) —
  Cyclone IV E EP4CE6 RZRD development board
- [`altera/boards/`](altera/boards/) — KiCad carrier-board projects
- [`xilinx/basys2_xc3s100e/`](xilinx/basys2_xc3s100e/README.md) — Spartan-3E
  XC3S100E Basys 2 bring-up (`blink`)
- [`xilinx/ml505_xc5vlx50t/`](xilinx/ml505_xc5vlx50t/README.md) — Virtex-5
  XC5VLX50T ML505 evaluation board
- [`xilinx/zedboard_xc7z020/`](xilinx/zedboard_xc7z020/README.md) — Zynq-7000
  XC7Z020 ZedBoard PL board shell
- [`xilinx/qmtech_xc7k325t/`](xilinx/qmtech_xc7k325t/README.md) — Kintex-7
  XC7K325T QMTECH development board (new; the PS1, Saturn and TurboDuo since 2026-12-27; not run yet)
- [`inc/`](inc/) — shared toolchain discovery, helper scripts, and Make
  fragments
- [`hvl/`](hvl/) — simulation models shared by the board benches
  (`ddr2_sodimm_model.sv`, used by the ML505 and A-E4GX benches)

## Platform Summary

| Lifecycle | Maturity | Board | FPGA | Primary toolchain | Project directory |
| --- | --- | --- | --- | --- | --- |
| Active | **Hardware Verified** | A-E4GX V3.0 PCIe x4 board | Cyclone IV GX `EP4CGX75CF23I7N` | Quartus Prime 18.0 | [`altera/cyclone_iv/a-e4gx75/`](altera/cyclone_iv/a-e4gx75/README.md) |
| Active / bring-up | **Timing Closed** | QMTECH core board | Cyclone IV GX `EP4CGX150DF27I7` | Quartus Prime 18.0 | [`altera/cyclone_iv/qmtech_ep4cgx150/`](altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| Active | **Simulation Verified** | RZRD Cyclone IV board V3.0 | Cyclone IV E `EP4CE6E22C8N` | Quartus Prime 18.0 | [`altera/cyclone_iv/rzrd_ep4ce6/`](altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| Maintained | **Timing Closed** | Digilent Basys 2 | Spartan-3E `XC3S100E-4CPG132` | Xilinx ISE 14.7 | [`xilinx/basys2_xc3s100e/`](xilinx/basys2_xc3s100e/README.md) |
| New | **Stub** | Xilinx/AMD ML505 | Virtex-5 `XC5VLX50T-1FFG1136` | Xilinx ISE 14.7 | [`xilinx/ml505_xc5vlx50t/`](xilinx/ml505_xc5vlx50t/README.md) |
| Active | **Hardware Verified** | Avnet/Digilent ZedBoard | Zynq-7000 `XC7Z020-1CLG484C` | Vivado 2024.2 | [`xilinx/zedboard_xc7z020/`](xilinx/zedboard_xc7z020/README.md) |
| New | **Simulation Verified** | QMTECH XC7K325T development board | Kintex-7 `XC7K325T-1FFG676C` | Vivado 2026.1 | [`xilinx/qmtech_xc7k325t/`](xilinx/qmtech_xc7k325t/README.md) |

Maturity uses the repository-wide evidence ladder: **Stub**, **Behavioral**,
**Simulation Verified**, **Synthesized**, **Timing Closed**, and **Hardware
Verified**. The table reports the highest evidence preserved in each local
project. These builds were not re-run during this documentation update.

## FPGA Resource Comparison

Logic terminology differs by FPGA family, so values in the **Logic fabric**
column use the vendor's native metric and should not be compared as if they
were identical units.

| Board | Device | Logic fabric | Embedded RAM | DSP / multipliers | High-speed serial transceivers |
| --- | --- | ---: | ---: | ---: | ---: |
| RZRD Cyclone IV | `EP4CE6E22C8N` | 6,272 LEs | 276,480 bits (30 M9K) | 15 × 18×18 multipliers | None |
| A-E4GX V3.0 | `EP4CGX75CF23I7N` | 73,920 LEs | 4,257,792 bits (462 M9K) | 198 × 18×18 multipliers | Up to 8 |
| QMTECH EP4CGX150 | `EP4CGX150DF27I7` | 149,760 LEs | 6,635,520 bits (720 M9K) | 360 × 18×18 multipliers | Up to 8 |
| Digilent Basys 2 | `XC3S250E-4CPG132` | 2,448 slices; 4,896 4-input LUTs | 216 Kbit (12 RAMB16) | 12 × 18×18 multipliers | None |
| Avnet/Digilent ZedBoard | `XC7Z020-1CLG484C` | 85,000 logic cells; 53,200 6-input LUTs | 4.9 Mbit (140 RAMB36) | 220 DSP48E1 | None (PL); dual Cortex-A9 PS |
| QMTECH XC7K325T | `XC7K325T-1FFG676C` | 326,080 logic cells; 203,800 6-input LUTs | 16.0 Mbit (445 RAMB36) | 840 DSP48E1 | 8 GTX on the die, none usable: their supplies are grounded on this board |

## Platform Details

Every platform below uses the same field order so hardware and project status
can be compared without mixing chip resources with board peripherals.

### A-E4GX V3.0 — Cyclone IV GX EP4CGX75

- **Status:** Active; brought up on 2026-11-27 in a Linux host (PCIe slot,
  USB-Blaster): PCIe Gen1 x4, 1 GiB DDR2 and a CPU running host-loaded
  firmware all verified on the board; the image boots from the configuration
  flash.
- **Maturity:** **Hardware Verified**, timing closed.
- **Project:** [`altera/cyclone_iv/a-e4gx75/`](altera/cyclone_iv/a-e4gx75/README.md)
- **FPGA:** `EP4CGX75CF23I7N`, 484-ball FBGA, industrial temperature grade,
  speed grade -7
- **Clock sources:** 25 MHz oscillator, a 100 MHz oscillator (marked 27 MHz on
  the schematic), and the 100 MHz PCIe reference
- **On-board memory:** 64-bit DDR2 SODIMM socket; supports 1, 2, or 4 GB
  modules; the installed module is 1 GiB (two ranks)
- **Configuration storage:** Micron `M25P128`, 128 Mbit SPI flash
- **Power:** PCIe slot power or an external 5 V/12 V barrel supply
- **User I/O:** Four LEDs, two programmable buttons, and one reconfiguration
  button; no UART
- **Interfaces:** PCIe Gen1 x4; optional-board variant with two Marvell
  88E1111 Gigabit Ethernet PHYs
- **Expansion:** 82 I/O pins from banks 7 and 8, usable as up to 41 LVDS pairs;
  independently selectable bank voltages
- **Programming:** USB-Blaster/JTAG for volatile configuration and Active
  Serial for configuration flash
- **Project image:** PCIe Gen1 x4 endpoint (BAR0 registers, 256 MiB BAR2 DDR2
  window), hand-written DDR2 controller, `mips32_1x1` CPU with a boot-ROM
  loader and a host mailbox
- **Hardware documents:** [`doc/Schematics/`](altera/cyclone_iv/a-e4gx75/doc/Schematics/)

### QMTECH Core Board — Cyclone IV GX EP4CGX150

- **Status:** Full fit and timing data are documented; JTAG detects the FPGA,
  but the latest recorded hardware configuration attempt fails because
  `CONF_DONE` remains low.
- **Maturity:** **Timing Closed**; the failed configuration attempt does not
  qualify as Hardware Verified.
- **Project:** [`altera/cyclone_iv/qmtech_ep4cgx150/`](altera/cyclone_iv/qmtech_ep4cgx150/README.md)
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
- **Expansion:** Two 2×32 J4/J5 headers with 108 usable 3.3 V single-ended I/O
  positions in the documented mapping
- **Programming:** USB-Blaster/JTAG, OpenOCD support, and EPCS Active Serial
- **Project image:** Quad-core MIPS32 Release 1 SoC with CP1, TLB, boot ROM,
  APB peripherals, 32 MB main SDRAM, and a 64 MB Tang SDRAM module
- **Hardware documents:** Board manuals are in
  [`doc/`](altera/cyclone_iv/qmtech_ep4cgx150/doc/)

### RZRD Board V3.0 — Cyclone IV E EP4CE6

- **Status:** Active simulation and board-bring-up target; Verilator smoke and
  Quartus build/program flows are provided. The EP4CE6 is too small for the
  repository's complete MIPS32 configuration.
- **Maturity:** **Simulation Verified**; current-board timing and peripheral
  validation remain open.
- **Project:** [`altera/cyclone_iv/rzrd_ep4ce6/`](altera/cyclone_iv/rzrd_ep4ce6/README.md)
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
- **Hardware documents:** Board manual (vendor document, not kept in the repository),
  [P2 module notes](altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md),
  and [Quartus assignments](altera/cyclone_iv/rzrd_ep4ce6/syn/fpga_top.qsf)

### Digilent Basys 2 — Spartan-3E XC3S100E

- **Status:** The board's FPGA is an XC3S100E (JTAG IDCODE `0x01c10093`). The
  supported `blink` bring-up image completes synthesis, place-and-route,
  timing, and bitstream generation. SMS, NES, TG16, and `io_demo` do not fit
  this device.
- **Maturity:** **Timing Closed** for `blink`.
- **Project:** [`xilinx/basys2_xc3s100e/`](xilinx/basys2_xc3s100e/README.md)
- **FPGA:** `XC3S100E-4CPG132`, 132-pin CPBGA, speed grade -4
- **Clock sources:** Board-selectable 25, 50, or 100 MHz oscillator; current
  constraints use 50 MHz
- **On-board memory:** No external working memory
- **Configuration storage:** Xilinx Platform Flash
- **Power:** USB or the board's external power input
- **User I/O:** Eight LEDs, eight slide switches, four push-buttons, and a
  four-digit seven-segment display
- **Interfaces:** 8-bit VGA, PS/2, USB programming/data interface, and four
  six-pin expansion headers
- **Expansion:** Four 6-pin connectors
- **Programming:** `make program` (Digilent `djtgcfg` over the on-board USB/JTAG
  interface); generated image is `<target>/build/basys2.bit`
- **Project image:** `blink` LED counter
- **Hardware documents:** [`blink` UCF constraints](xilinx/basys2_xc3s100e/basys2_blink.ucf)
  and [platform README](xilinx/basys2_xc3s100e/README.md)

### Avnet/Digilent ZedBoard — Zynq-7000 XC7Z020

- **Status:** Active. The PL-only board shell (no processing system) builds in
  Vivado 2024.2, loads over JTAG and runs on the board: VGA test patterns shown,
  heartbeat and switch/button LEDs reported working (2026-12-04). The console
  builds use the PS DDR (through HP0) and the ADAU1761; no further platform
  bring-up is planned.
- **Maturity:** **Hardware Verified** (PL board shell), timing closed.
- **Project:** [`xilinx/zedboard_xc7z020/`](xilinx/zedboard_xc7z020/README.md)
- **FPGA:** `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`), 484-ball CSBGA,
  speed grade -1; marking on the board on hand **unverified**
- **Clock sources:** 100 MHz PL oscillator (`Y9`); 33.333 MHz PS oscillator
- **On-board memory:** 512 MB DDR3 on the PS memory controller
- **Configuration storage:** 256 Mbit Quad-SPI flash or SD card through the PS
  boot ROM; JTAG for volatile PL loads
- **Power:** 12 V barrel jack
- **User I/O:** Eight LEDs, eight slide switches, five push-buttons (PL); one LED
  and two buttons on the PS
- **Interfaces:** 12-bit VGA, HDMI (ADV7511), 128 x 32 OLED, ADAU1761 audio;
  Gigabit Ethernet, USB-UART, USB OTG and SD card on the PS
- **Expansion:** Pmod JA-JD (PL) and JE (PS MIO), FMC-LPC, XADC header; banks 34
  and 35 run from VADJ (jumper J18)
- **Programming:** `make program`: Vivado hardware manager over the on-board
  Digilent USB-JTAG (J17); generated image is `build/zedboard.bit`
- **Project image:** PL board shell: 1 Hz heartbeat, switch and button LEDs,
  640 x 480 VGA test patterns
- **Other images:** [`snes/`](xilinx/zedboard_xc7z020/snes/README.md), the SNES
  console on VGA with the buttons and switches as pad 1 (Hardware Verified,
  2026-12-04)
- **Hardware documents:** [platform README](xilinx/zedboard_xc7z020/README.md) and
  [`zedboard.xdc`](xilinx/zedboard_xc7z020/zedboard.xdc), from the ZedBoard master
  XDC

### QMTECH XC7K325T Development Board — Kintex-7 XC7K325T

- **Status:** New (2026-12-24). The PS1, the Saturn and the TurboDuo with the
  SuperGrafx moved here from the ZedBoard on 2026-12-27. Every image passes in
  simulation and in trial builds for the XC7K160T; nothing has been built for
  this part or run on the board yet.
- **Maturity:** **Simulation Verified**
- **Project:** [`xilinx/qmtech_xc7k325t/`](xilinx/qmtech_xc7k325t/README.md)
- **FPGA:** `XC7K325T-1FFG676C` (Vivado part `xc7k325tffg676-1`), 676-ball BGA,
  speed grade -1; no processing system
- **Clock sources:** 50 MHz oscillator (`F22`)
- **On-board memory:** 256 MB DDR3 (`MT41K128M16JT-125:K`, 16 bits) on the FPGA's
  own pins, through Vivado's memory controller
- **Configuration storage:** `S25FL128L`, 16 MB SPI flash
- **Power:** 6 V, 2 A barrel jack
- **User I/O:** Three LEDs and two buttons, plus PROGRAM_B
- **Interfaces:** None of its own: the HDMI, USB, Ethernet and microSD sockets go
  only to the Raspberry Pi CM4 connector
- **Expansion:** Three 12-pin Pmods and a 50-pin header with 42 I/O, 3.3 V
- **Programming:** `make program` with a Xilinx JTAG cable on the 6-pin header J1
- **Project images:** Board shell; DDR3 test over the whole memory; latency of
  the consoles' memory port; [PS1](xilinx/qmtech_xc7k325t/ps1/README.md);
  [Saturn](xilinx/qmtech_xc7k325t/ss/README.md); [TurboDuo and
  SuperGrafx](xilinx/qmtech_xc7k325t/tg16/README.md)
- **Hardware documents:** [platform README](xilinx/qmtech_xc7k325t/README.md) and
  [`qmtech_xc7k325t_master.xdc`](xilinx/qmtech_xc7k325t/qmtech_xc7k325t_master.xdc),
  from QMTECH's schematic

## Shared Console Targets

The console source trees live under
[`iadtm_ip/units/consoles/`](../iadtm_ip/units/consoles/). Board wrappers select
the target-specific pins and clocking:

| Target | CPU | Basys 2 status |
| --- | --- | --- |
| Sega Master System | Zilog Z80-compatible `zil_z80` | Not supported; overfills the XC3S100E |
| Nintendo Entertainment System | MOS 6502-compatible `mos_6502` | Not supported; overfills the XC3S100E and no longer passes XST 14.7 |
| TurboGrafx-16 / PC Engine | Hudson Soft HuC6280-compatible `huc_6280` | Not supported; overfills the XC3S100E and no longer passes XST 14.7 |

The 2026-10-31 ISE 14.7 results behind the Basys 2 column are in the
[Basys 2 README](xilinx/basys2_xc3s100e/README.md#console-images-on-ise-147-ver-003).
Build the supported Basys2 image from the parent directory:

```bash
cd xilinx/basys2_xc3s100e
make TARGET=blink bit
```

Build the ZedBoard board shell:

```bash
cd xilinx/zedboard_xc7z020
make bit
```

Run the RZRD EP4CE6 Quartus build (the EhBASIC computer) from its board directory:

```bash
cd altera/cyclone_iv/rzrd_ep4ce6
make bit
```

The EP4CE6 is too small for the consoles; the NES and SMS EP4CE6 Quartus projects
were removed on 2026-12-06.

## Carrier-Board Projects

| Carrier project | Intended host | Current repository status |
| --- | --- | --- |
| [`cyclone_iv_ep4ce6_io_board`](altera/cyclone_iv/sfydosh_ep4ce6/io_board/README.md) | Compact EP4CE6 core module | KiCad schematic passes ERC; generated PCB is unrouted and mechanical dimensions require physical verification |
| [`cyclone_iv_ep4cgx150_io_board`](altera/boards/cyclone_iv_ep4cgx150_io_board/README.md) | QMTECH EP4CGX150 J4/J5 | Experimental daughterboard schematic and PCB foundation; routing and several component/mechanical choices remain open |

These PCB projects are separate from the FPGA platform projects. Their local
READMEs contain fabrication blockers and must be reviewed before ordering
hardware.

## Shared Toolchain Setup

Common vendor-path configuration lives in [`inc/tools.mk`](inc/tools.mk). It
defines the tool roots used by the board Makefiles, including:

- `ALTERA_HOME` and `QUARTUS_BIN`: Quartus Prime Lite 18.0 by default, which needs no licence file and has every
  Cyclone IV used here. Set `ALTERA_HOME` for another install. Results recorded before CHANGELOG 8.01 are from the
  Standard Edition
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

## Known Hardware-Verification Gaps

- The EP4CGX75 README records a broken JTAG-chain symptom that still requires
  board, cable, and power checks.
- The EP4CGX150 JTAG path detects the FPGA, but the latest configuration attempt
  records `CONF_DONE` low; its microSD path is implemented but not card-validated.
- The RZRD P2 VGA/microSD Rev A mapping is not yet verified against the specific
  physical unit documented in the console-target READMEs.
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
