# RZRD Cyclone IV EP4CE6 Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Board support and current MOS 6502/EhBASIC system image for the RZRD Cyclone IV
starter board. The directory contains the board top level, Quartus constraints,
Verilator smoke test, SDRAM adapter, APB peripherals, and boot-ROM software.

![RZRD Cyclone IV EP4CE6 board](doc/board.jpg)

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | Active RTL and simulation target; physical-board verification remains incomplete |
| **Maturity** | **Synthesized** (Quartus 18.0, 2026-10-24); the directed boot simulation fails and 50 MHz setup timing is not met — see [Recorded Results](#recorded-results) |
| **Project path** | `iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/` |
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
- Directed Verilator boot smoke: reset-vector fetch, opcode-fetch LED, EhBASIC
  UART sign-on, then a PS/2 cold start

### Present but not active in the current image

- The buzzer and LCD outputs are held inactive.
- User keys and the IR input are constrained but not consumed by the design.
- APB slots 5–7 return an error response.
- The optional P2 VGA/microSD module is used by the shared console targets, not
  by this EhBASIC image.

### Verification items

- The SDC constrains the board input at 50 MHz and `fpga_top` drives the CPU and
  SDRAM directly from that input. `adacc61f` removed the divide-by-two CPU
  clock, but the design still assumes it: the boot ROM and low RAM read ports
  were clocked at twice the CPU rate so their registered reads looked
  combinational to the core, and `CLK_HZ` and several comments still say
  25 MHz. The image does not boot in simulation (see below).
- The P2 Rev A mapping is not verified against the specific physical unit.
- The local `nes_rom` and `nes_ci` Makefile targets were removed because their
  `sw/nes_tools/nes_nrom_to_svh.py` generator does not exist. The maintained NES
  ROM flow is the [shared NES target](../../../xilinx/cmod_a7_xc7a35t/nes/README.md).

### Recorded Results

Re-run on 2026-10-24 with Quartus Prime 18.0.0 Build 614 Standard Edition and
Verilator 5.048 (g++, C++20). Before these runs the flows needed path and shell
fixes: the Makefile and QSF were one directory short after the move to
`cyclone_iv/`, the Verilator source list still named `cyclone_iv_ep4ce6/`, the
QSF lacked `math_common_pkg.sv`, the recipes used `pipefail` under `/bin/sh`,
`clang++` was hard-coded, and the bench probed `dut.w_cpu_clk`, which
`adacc61f` removed.

| Flow | Result |
| --- | --- |
| `make bit`: Analysis & Synthesis | Passes; 0 errors, 79 warnings |
| `make bit`: Fitter | Passes; 2,126 / 6,272 LEs (34 %), 570 registers, 139,264 / 276,480 memory bits (50 %), 86 / 92 pins, 0 PLLs |
| `make bit`: Assembler | Passes; writes `syn/fpga_top.sof` |
| `make bit`: Timing Analyzer | **Setup fails at 50 MHz.** Slow 85 °C: WNS −5.859 ns, TNS −176.505 ns, Fmax 38.67 MHz. Slow 0 °C: WNS −4.163 ns. Hold, recovery, removal, and pulse width pass in every corner. The worst paths run from `mos_6502_control_unit` state registers to `mos_6502_register_file` P and X. |
| `make verilator_lint` | 0 errors, 239 warnings (mostly `GENUNNAMED`, `UNUSEDPARAM`, `UNUSEDSIGNAL`, `EOFNEWLINE`, `PINCONNECTEMPTY`, `SYNCASYNCNET`) |
| `make verilator_sim` | **Fails.** `EhBASIC boot timed out: FFFC=1 FFFD=1 LED_FETCH=1 UART_TX=0` after 500,000 cycles. The CPU loads PC `$2828` instead of the `$E828` reset vector, because the high byte arrives as `$28`, the byte at `$FFFC`; each registered ROM read returns one CPU cycle late. The core then runs from empty SDRAM near `$0Dxx` and never writes the UART. |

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
cd iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6
```

### Simulation smoke test

```bash
make verilator_smoke
```

This runs lint, compiles the Verilator model, and runs the directed boot smoke
test against the bench's SDRAM model. A passing run ends with:

```text
PASS: CPU boot smoke complete (fetch, LED, UART signon)
PASS: EhBASIC simulation complete
```

The current image does not reach these lines; see
[Recorded Results](#recorded-results).

### Quartus build

```bash
make bit
```

`make bit` runs analysis and synthesis, fitter, assembler, and TimeQuest timing
analysis, and writes the image and reports to `syn/` (`syn/fpga_top.sof`).
Individual stages are also available:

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

The Makefile compiles the generated model as C++20 with `clang++` when it is on
`PATH` and with `g++` otherwise. Select a compiler explicitly with
`VERILATOR_CXX`, then rebuild cleanly:

```bash
make clean
make VERILATOR_CXX=g++ verilator_smoke
```

### USB-Blaster not detected

Check cable power, orientation, Linux USB permissions, and the cable name
reported by `jtagconfig`. Pass the detected name through `CABLE` when needed.

### Stale generated artifacts

```bash
make clean
```

Then regenerate the boot ROM or rebuild the FPGA image as appropriate.
