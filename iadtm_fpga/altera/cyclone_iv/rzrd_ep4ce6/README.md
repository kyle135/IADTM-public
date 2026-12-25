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
| **Maturity** | **Synthesized** (Quartus Prime Lite 18.0, 2026-12-25), timing met; the directed simulation cold-starts EhBASIC from PS/2 input and reads its text from the UART pin (`BUG-016`; not yet tried on the board) — see [Recorded Results](#recorded-results) |
| **Project path** | `iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/` |
| **Board** | RZRD Cyclone IV starter board V3.0 |
| **FPGA** | Intel/Altera Cyclone IV E `EP4CE6E22C8N`; Quartus device `EP4CE6E22C8` |
| **Package / speed** | 144-pin EQFP (`E22`), speed grade -8 |
| **Toolchain** | Quartus Prime; Makefile default is Lite 18.0, project was last saved by 20.1.1 Lite |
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
  UART sign-on, then a PS/2 cold start checked against the EhBASIC
  "Memory size" prompt (passes since the `BUG-016` fix)

### Present but not active in the current image

- The buzzer and LCD outputs are held inactive.
- User keys and the IR input are constrained but not consumed by the design.
- APB slots 5–7 return an error response.
- The optional P2 VGA/microSD module is not used by this EhBASIC image. (The
  console targets that used it were removed on 2026-12-06: the EP4CE6 is too
  small for the consoles.)

### Verification items

- The console works in simulation but is not confirmed on the board (`BUG-016`).
  Peripheral accesses stall the CPU until their own APB transfer completes
  (`r_apb_busy`, with the core's `RW_DURING_STALL = 1`), and the monitor translates
  PS/2 scan codes to ASCII (`PS2_xlat`). Since 2026-12-25 the monitor also waits for the
  UART's `tx_ready` before each character: the UART has no FIFO and drops a byte written
  while it is sending, so of 49 characters one reached the pin. Load the image
  (`make program`) and type on the board; see [Console test](#console-test).
- The P2 Rev A mapping is wrong for this board (`BUG-053`): its FPGA pins 58-83 are the
  on-board SDRAM and 84-87 the LEDs. The module actually reaches the board through the
  OMDAZZ adapter on P1 and P3; green and one 5-bit channel are measured, the rest is open
  (see [`omdazz_vga_sdcard`](../../../../iadtm_ip/units/peripheral/omdazz_vga_sdcard/README.md)).
- The on-board VGA connector works (2026-11-24): the standalone
  [`test/vga_colour_bars`](test/vga_colour_bars/rzrd_vga_colour_bars.sv) image
  (`make vga_test_program`) put 640x480 colour bars on a monitor through pins 101
  (HSYNC), 103 (VSYNC), 106/105/104 (R/G/B). The EhBASIC image's `apb_vga` output on the
  same pins has not been checked.

### Recorded Results

Built on 2026-12-25 with Quartus Prime Lite 18.0.0 Build 614, simulated with Verilator 5.052:

| Flow | Result |
| --- | --- |
| `make bit` | Passes, 0 errors; 3,494 / 6,272 LEs (56 %), 1,104 registers, 139,776 / 276,480 memory bits (51 %), 86 / 92 pins |
| Timing Analyzer | **Passes in every corner.** Slow 85 °C setup slack: `cpu_clk` +2.267 ns, `clk_50` +2.692 ns; worst hold +0.106 ns (fast 0 °C) |
| `make verilator_sim` | **Passes:** the sign-on, a PS/2 `C`, then `Memory size`, all received from the UART pin at 9600 baud (46 characters written, 46 received). With the boot ROM before the `tx_ready` wait it fails: 49 written, 1 received |

The results before those fixes and the later 6502 and peripheral changes: re-run on 2026-10-24 after the `BUG-001` and `BUG-011` fixes, with Quartus Prime
18.0.0 Build 614 Standard Edition and Verilator 5.048 (g++, C++20).

| Flow | Result |
| --- | --- |
| `make bit`: Analysis & Synthesis | Passes; 0 errors, 75 warnings |
| `make bit`: Fitter | Passes; 2,183 / 6,272 LEs (35 %), 613 registers, 139,264 / 276,480 memory bits (50 %), 86 / 92 pins, 0 PLLs |
| `make bit`: Assembler | Passes; writes `syn/fpga_top.sof` |
| `make bit`: Timing Analyzer | **Passes in every corner** (`clk_50` 50 MHz, generated `cpu_clk` 25 MHz). Slow 85 °C setup slack: `cpu_clk` +2.410 ns, `clk_50` +3.370 ns; slow 0 °C: +3.570 ns, +4.380 ns. Hold, recovery, removal, and pulse width pass. Both worst paths are the half-cycle crossings between the clocks: boot-ROM output to the 6502 P register (`clk_50` to `cpu_clk`), and the 6502 opcode register to the boot-ROM address register (`cpu_clk` to `clk_50`). |
| `make verilator_lint` | 0 errors, 231 warnings (mostly `GENUNNAMED`, `UNUSEDPARAM`, `UNUSEDSIGNAL`, `EOFNEWLINE`, `PINCONNECTEMPTY`, `SYNCASYNCNET`) |
| `make verilator_sim` | **Boot passes:** `PASS: CPU boot smoke complete (fetch, LED, UART signon)`; the monitor prints `IADTM EhBASIC [C]old/[W]arm ?` on the UART. The PS/2 cold start is not reached: `INFO: EhBASIC cold start not reached: no "Memory size" prompt (UART_TX=40025)`. The sign-on repeats for the whole 80 ms run (`BUG-016`; this run predates its fix, see [Simulation smoke test](#simulation-smoke-test)). |

An earlier run the same day (`VER-002`) failed in three stacked ways, all fixed
under `BUG-001`:

- `88e4c548` had removed the divide-by-two CPU clock, so the 50 MHz design
  missed setup (WNS −5.859 ns, Fmax 38.67 MHz) and every boot-ROM read reached
  the core one CPU cycle late: the CPU loaded PC `$2828` instead of its reset
  vector. `r_cpu_clk_div` and the `cpu_clk` generated clock are restored.
- `sdram_ram_adapter` latched the access direction on the first stalled cycle,
  but `mos_6502` masks its write strobe while `i_ready_n` stalls it, so every
  SDRAM store became a read. The adapter now starts each access as a read and,
  if the CPU is writing in the release cycle, posts the write.
- `ehbasic_rom.hex` had not been rebuilt since the peripheral window moved from
  `$BE00` to `$1000` (`32b2ecbd`), so the monitor wrote its sign-on to SDRAM at
  `$BE80`. The source could not produce a valid image either: the `$8E`-byte
  monitor overran `$FF80-$FFF9` into the vectors. The monitor now starts at
  `$FF00` and the image is rebuilt with `make -C sw rom`.

## Current Architecture

```mermaid
flowchart LR
    CLK[50 MHz clock, /2 CPU clock, and reset] --> CPU[MOS 6502]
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
Low RAM and boot ROM are local FPGA memories.

The CPU, SDRAM controller, APB bridge, peripherals, and seven-segment driver run
on `w_cpu_clk`, 25 MHz divided from the 50 MHz input (`cpu_clk` in
[`syn/fpga_top.sdc`](syn/fpga_top.sdc)). The boot ROM and the low-RAM read port
stay on the 50 MHz clock, so their registered reads settle by mid-cycle and look
combinational to the core, which consumes read data in the same cycle.

SDRAM accesses stall the CPU until the controller responds. Because the core
hides its write strobe while stalled, each SDRAM access starts as a read, and a
write is posted after the CPU is released. APB accesses stall the CPU until the
bridge completes that access's own transfer (`r_apb_busy`; about 5 CPU cycles), reads
and writes alike; the core runs with `RW_DURING_STALL = 1` so its R/W output stays
valid through the stall (`BUG-016`).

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
| [`test/vga_colour_bars/`](test/vga_colour_bars/rzrd_vga_colour_bars.sv) | Standalone on-board VGA bring-up image (640x480 colour bars) |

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

Between those lines the bench prints the text it receives from the UART pin, and it fails
if the PS/2 cold start does not bring the EhBASIC "Memory size" prompt there.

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
| `make vga_test` | Build the on-board VGA colour-bar test image (`test/vga_colour_bars/`) |
| `make vga_test_program` | Load the colour-bar image through JTAG |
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

### Console test

The image's text goes to the UART only; the monitor writes nothing to the VGA output.

1. Connect a PS/2 keyboard, the RS-232 port to a terminal at 9600 baud, 8N1, no flow
   control, and the USB-Blaster. Power the board and run `make program`.
2. The terminal shows `IADTM EhBASIC [C]old/[W]arm ?` (press the reset button to see it again).
3. Press `C` on the PS/2 keyboard: `Memory size` appears. Press Enter, then answer any
   further question the same way until `Ready`.
4. Type `PRINT 2+2` and Enter: `4`.

If step 2 shows nothing, check the serial cable and settings; if step 3 does nothing, press `C`
in the terminal: when that works, the fault is on the PS/2 side.

## Boot ROM Software

The default ROM is [`sw/ehbasic/ehbasic_rom.hex`](sw/ehbasic/ehbasic_rom.hex),
one byte per line with line 0 at `$C000`. Rebuild it, and its binary twin
`ehbasic_rom.bin`, from [`sw/ehbasic/iadtm_mon.asm`](sw/ehbasic/iadtm_mon.asm)
(which includes `basic_ca65.asm`) with the cc65 assembler and linker:

```bash
cd sw
make rom
```

[`sw/ehbasic/iadtm.cfg`](sw/ehbasic/iadtm.cfg) places EhBASIC at `$C000-$FEFF`,
the monitor at `$FF00-$FFF9`, and the vectors at `$FFFA-$FFFF`. Rebuild the image
after changing the monitor's memory map: the RTL loads only this file.

See [`sw/README.md`](sw/README.md) for the EhBASIC/monitor flow and
[`sw/sdram_os/README.md`](sw/sdram_os/README.md) for the SDRAM monitor tools.

## Hardware Documentation

The vendor documents (development-board manual, EP4CE6 package and pin
information, HY57V641620 SDRAM, MAX3232 and EPCS4/EPCS16 data sheets) are not
kept in the repository; get them from the board vendor or the part makers.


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
