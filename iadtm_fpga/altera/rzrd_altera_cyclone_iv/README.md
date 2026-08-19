# RZRD Cyclone IV EP4CE6 Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Board support and current MOS 6502/EhBASIC system image for the RZRD Cyclone IV
starter board. The directory contains the board top level, Quartus constraints,
Verilator smoke test, SDRAM adapter, APB peripherals, and boot-ROM software.

![RZRD Cyclone IV EP4CE6 board](doc/board.jpg)

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | Active RTL and simulation target; physical-board verification remains incomplete |
| **Maturity** | **Simulation Verified**; current-board timing and peripheral validation remain open |
| **Project path** | `iadtm_fpga/altera/rzrd_altera_cyclone_iv/` |
| **Board** | RZRD Cyclone IV starter board V3.0 |
| **FPGA** | Intel/Altera Cyclone IV E `EP4CE6E22C8N`; Quartus device `EP4CE6E22C8` |
| **Package / speed** | 144-pin EQFP (`E22`), speed grade -8 |
| **Toolchain** | Quartus Prime; Makefile default points to 18.0, project was last saved by 20.1.1 Lite |
| **Clock source** | 50 MHz on-board oscillator on `PIN_23` |
| **On-board memory** | 64 Mbit / 8 MB, 16-bit SDR SDRAM (`HY57V641620` class) |
| **Configuration storage** | `EPCS16N`, 16 Mbit serial configuration device |
| **Power** | 5 V DC input or USB power connector |
| **User I/O** | Reset, four keys/shared DIP inputs, four LEDs, four-digit seven-segment display, buzzer, and IR receiver |
| **Interfaces** | 3-bit RGB VGA, RS-232/UART, PS/2, two I2C buses, LCD header, JTAG, and Active Serial |
| **Expansion** | General-purpose headers; optional P2 RGB565 VGA/microSD module |
| **Programming** | JTAG `.sof` for volatile configuration; Active Serial `.pof` for nonvolatile configuration |
| **Current image** | MOS 6502 system with EhBASIC/monitor ROM, SDRAM-backed user RAM, and APB peripherals |

## FPGA Resources

These are device capacities, not utilization results for the current image.

| Resource | Capacity |
| --- | ---: |
| Logic elements | 6,272 |
| M9K memory blocks | 30 |
| Embedded memory | 276,480 bits (270 Kbit) |
| 18×18 multipliers | 15 |
| PLLs | 2 |
| High-speed serial transceivers | None |

## Board Hardware

| Category | Hardware |
| --- | --- |
| Clock and reset | 50 MHz oscillator; active-low reset push-button |
| Main memory | `HY57V641620`-class SDR SDRAM, 64 Mbit / 8 MB, 16-bit data bus |
| Configuration | EPCS16 serial flash; JTAG and Active Serial headers |
| Indicators | Four active-low LEDs; four-digit multiplexed seven-segment display |
| Inputs | Four active-low keys; four-position DIP switch sharing the same FPGA inputs |
| Video | On-board 1-bit-per-channel VGA with HSync/VSync |
| Serial | MAX3232-level-shifted RS-232/UART |
| Human interface | PS/2 port, IR receiver, and buzzer |
| I2C | Two buses for board devices such as the temperature sensor and serial EEPROM |
| Display expansion | Parallel HD44780-compatible LCD header |
| Optional P2 module | RGB565 VGA resistor ladder plus SPI-mode microSD; see [P2 module notes](doc/P2_VGA_SD_Module_Pinout.md) |

## Project Status

### Implemented in the current top level

- MOS 6502-compatible CPU using the shared `iadtm_ip` core
- 768-byte low RAM for zero page, stack, and page-2 data
- 16 KB EhBASIC/monitor boot ROM at `$C000-$FFFF`
- On-board SDRAM as wait-stated user RAM
- AHB-Lite shim and AHB-to-APB bridge
- APB VGA, PS/2, UART, and two I2C controllers
- Seven-segment display showing the live 6502 address bus
- Four debug LEDs for heartbeat, opcode fetch, wait-state, and peripheral access
- Directed Verilator checks for SDRAM arbitration and byte-lane behavior

### Present but not active in the current image

- The buzzer and LCD outputs are held inactive.
- User keys and the IR input are constrained but not consumed by the design.
- APB slots 5–7 return an error response.
- The optional P2 VGA/microSD module is used by the shared console targets, not
  by this EhBASIC image.

### Verification items

- The SDC constrains the board input at 50 MHz and `fpga_top` drives the CPU and
  SDRAM directly from that input. Several RTL comments and module parameters
  still say 25 MHz. Reconcile those values before claiming hardware timing.
- The P2 Rev A mapping is not verified against the specific physical unit.
- The Makefile still exposes `nes_rom` and `nes_ci`, but its local
  `sw/nes_tools/nes_nrom_to_svh.py` generator is absent. Use the maintained
  [shared NES target](../../xilinx/basys2_xc3s250e/nes/README.md) until that
  helper is restored or the targets are removed.
- Quartus and Verilator results described here were not re-run during the
  documentation normalization.

## Current Architecture

```mermaid
flowchart LR
    CLK[50 MHz clock and reset] --> CPU[MOS 6502]
    CPU --> DECODE[16-bit address decode]
    DECODE --> LRAM[Low block RAM<br/>$0000-$02FF]
    DECODE --> SDRAM[SDRAM adapter and controller<br/>$0300-$BFFF except APB window]
    DECODE --> APB[AHB-to-APB bridge<br/>$1000-$11FF]
    DECODE --> ROM[EhBASIC boot ROM<br/>$C000-$FFFF]
    APB --> VGA[VGA]
    APB --> PS2[PS/2]
    APB --> UART[UART]
    APB --> I2C0[I2C bus 0]
    APB --> I2C1[I2C bus 1]
```

The peripheral window overlays the SDRAM address range and takes priority.
Low RAM and boot ROM are local FPGA memories. SDRAM and APB transactions insert
wait states until the selected target completes.

## Address Map

### 6502 memory map

| Address range | Function | Implementation |
| --- | --- | --- |
| `$0000-$02FF` | Low RAM | FPGA block RAM |
| `$0300-$0FFF` | User RAM | On-board SDRAM |
| `$1000-$11FF` | APB peripheral window | Eight 64-byte slots |
| `$1200-$BFFF` | User RAM | On-board SDRAM |
| `$C000-$FFFF` | Boot ROM | EhBASIC and monitor image |

### APB peripheral slots

| Slot | Address range | Peripheral | Current status |
| ---: | --- | --- | --- |
| 0 | `$1000-$103F` | `apb_vga` | Implemented |
| 1 | `$1040-$107F` | `apb_ps2_controller` | Implemented |
| 2 | `$1080-$10BF` | `apb_uart` | Implemented |
| 3 | `$10C0-$10FF` | `apb_i2c` bus 0 | Implemented |
| 4 | `$1100-$113F` | `apb_i2c` bus 1 | Implemented |
| 5 | `$1140-$117F` | Reserved | Returns `PSLVERR` |
| 6 | `$1180-$11BF` | Reserved | Returns `PSLVERR` |
| 7 | `$11C0-$11FF` | Reserved | Returns `PSLVERR` |

The SDRAM is not an APB peripheral. It is the flat user-RAM window driven by
[`sdram_ram_adapter`](hdl/sdram_ram_adapter.sv) and the shared
`sdram_hy57v641620_controller`.

## Repository Layout

| Path | Purpose |
| --- | --- |
| [`hdl/fpga_top.sv`](hdl/fpga_top.sv) | Board top level and 6502 memory map |
| [`hdl/apb_peripherals.sv`](hdl/apb_peripherals.sv) | APB slot decode and peripheral integration |
| [`hdl/boot_rom.sv`](hdl/boot_rom.sv) | EhBASIC/monitor boot ROM |
| [`hdl/sdram_ram_adapter.sv`](hdl/sdram_ram_adapter.sv) | 6502 byte-access to 16-bit SDRAM command adapter |
| [`hvl/fpga_top_tb.sv`](hvl/fpga_top_tb.sv) | Directed Verilator testbench and SDRAM model |
| [`sw/`](sw/README.md) | EhBASIC/monitor ROM generation and SDRAM monitor tools |
| [`syn/`](syn/README.md) | Quartus project, constraints, and synthesis notes |
| [`doc/`](doc/) | Board manual, device data, component data sheets, photos, and P2 notes |

## Build and Programming

Run commands from this directory:

```bash
cd iadtm_fpga/altera/rzrd_altera_cyclone_iv
```

### Simulation smoke test

```bash
make verilator_smoke
```

This runs lint, compiles the Verilator model, and executes the directed SDRAM
tests. The expected tail includes byte- and halfword-lane checks followed by:

```text
All directed SDRAM arbitration/HSIZE tests passed.
```

### Quartus build

```bash
make bit
```

`make bit` runs analysis and synthesis, fitter, assembler, and TimeQuest timing
analysis. Individual stages are also available:

| Target | Purpose |
| --- | --- |
| `make synth` | Quartus Analysis & Synthesis |
| `make fit` | Fitter/place-and-route |
| `make asm` | Generate the `.sof` image |
| `make sta` | Static timing analysis |
| `make bit` | Complete Quartus flow |
| `make program` | Program the `.sof` through JTAG |
| `make verilator_lint` | Lint the current top and testbench |
| `make verilator_sim` | Compile and run the directed simulation |
| `make verilator_smoke` | Lint plus directed simulation |
| `make clean` | Remove generated build artifacts |

Override the Quartus executable directory when necessary:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

Program the volatile SRAM image through JTAG:

```bash
make program
```

Select a particular cable when more than one USB-Blaster is connected:

```bash
make CABLE="USB-Blaster [X-Y]" program
```

## Boot ROM Software

The default ROM is [`sw/ehbasic/ehbasic_rom.hex`](sw/ehbasic/ehbasic_rom.hex).
Regenerate the source-managed image from the software directory:

```bash
cd sw
make gen
```

See [`sw/README.md`](sw/README.md) for the EhBASIC/monitor flow and
[`sw/sdram_os/README.md`](sw/sdram_os/README.md) for the SDRAM monitor tools.

## Hardware Documentation

- [Development-board manual](doc/dev_board_manual.pdf)
- [EP4CE6 package information](doc/ep4ce6_package_information.pdf)
- [EP4CE6 pin information](doc/ep4ce6_pin_information.pdf)
- [SDRAM data sheet](doc/hy57v641620.pdf)
- [MAX3232 data sheet](doc/max3232.pdf)
- [EPCS4/EPCS16 configuration-device data](doc/serial_configuration_devices_epcs4_epcs16.pdf)
- [P2 VGA/microSD module notes](doc/P2_VGA_SD_Module_Pinout.md)
- [Quartus pin assignments](syn/fpga_top.qsf)

## Troubleshooting

### Verilator host compiler errors

The Makefile selects clang and C++20 for generated-model compilation. Verify
that `clang++` and Verilator are available, then rebuild cleanly:

```bash
make clean
make verilator_smoke
```

### USB-Blaster not detected

Check cable power, orientation, Linux USB permissions, and the cable name
reported by `jtagconfig`. Pass the detected name through `CABLE` when needed.

### Stale generated artifacts

```bash
make clean
```

Then regenerate the boot ROM or rebuild the FPGA image as appropriate.
