# Digilent Basys 2 XC3S250E Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the compact Basys2 I/O demo.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | `io_demo` bitstream completes synthesis, place-and-route, timing, and bitstream generation |
| **Maturity** | **Timing Closed** for `io_demo`; console images are not supported on this target |
| **Project path** | `iadtm_fpga/xilinx/basys2_xc3s250e/` |
| **Board** | Digilent Basys 2 |
| **FPGA** | Xilinx Spartan-3E `XC3S250E-4CPG132` |
| **Package / speed** | 132-pin CPBGA, speed grade -4 |
| **Toolchain** | Xilinx ISE 14.7 plus pinned `sv2v` 0.0.13 |
| **Clock source** | Board-selectable 25, 50, or 100 MHz; current UCF constrains 50 MHz |
| **On-board memory** | No external working memory used by these images; targets use FPGA block RAM |
| **Configuration storage** | Xilinx Platform Flash |
| **Power** | USB or the board's external power input |
| **User I/O** | Eight switches, eight LEDs, four buttons, and four-digit seven-segment display |
| **Interfaces** | 8-bit VGA, PS/2, USB programming/data, and four six-pin expansion headers |
| **Expansion** | Four 6-pin connectors |
| **Programming** | On-board USB/JTAG interface; generated image is `<target>/build/basys2.bit` |
| **Current image** | `io_demo`: 6502 + BRAM boot ROM + APB 7-segment/PS2/VGA peripherals |

## FPGA Resources

These are XC3S250E device capacities. The console results formerly retained in
this README are historical measurements and are not supported current builds.

| Resource | Capacity |
| --- | ---: |
| Equivalent logic cells | 5,508 |
| Slices | 2,448 |
| Four-input LUTs | 4,896 |
| Slice flip-flops | 4,896 |
| RAMB16 blocks | 12 (216 Kbit total) |
| 18×18 multipliers | 12 |
| Digital clock managers | 4 |
| Bonded user I/O in CP132 package | 92 |

## Board Hardware

| Category | Hardware |
| --- | --- |
| Clock | User-selectable 25, 50, or 100 MHz oscillator plus a secondary oscillator socket |
| Configuration | Xilinx Platform Flash and on-board USB programming controller |
| Inputs | Eight slide switches and four push-buttons |
| Indicators | Eight LEDs and a four-digit seven-segment display |
| Video | VGA with 3 red, 3 green, and 2 blue bits plus HSync/VSync |
| Human interface | PS/2 keyboard/mouse port |
| Expansion | Four 6-pin headers |
| Power | USB or external supply |

The current console wrapper uses the 50 MHz clock, all four buttons, all eight
switches, all eight LEDs, and the VGA output defined in
[`basys2.ucf`](basys2.ucf). The seven-segment display, PS/2 port, and expansion
headers are board resources but are not part of the shared console pin contract.

## Project Status

The Basys2 target is now limited to `io_demo`. The previous SMS, NES, and TG16
images consumed most or all of this device's slices, LUTs, or block RAM and are
not part of the supported Basys2 build matrix. The console migration target is
[`../cmod_a7_xc7a35t/`](../cmod_a7_xc7a35t/), where a TG16 Vivado flow currently
exists and NES/SMS wrappers remain to be added.

### Project Images

| Target | CPU | Board result | Detailed documentation |
| --- | --- | --- | --- |
| I/O demo | MOS 6502-compatible `mos_6502` | Bitstream and timing pass | This README |

The target directories retain historical Quartus projects and simulation
collateral. The only supported parent Makefile target here is `io_demo`.

## Implementation Results

The following values are copied from the target-local ISE implementation
reports documented in each target README.

| Target | Occupied slices | LUTs | RAMB16 | Bonded I/O | Timing result |
| --- | ---: | ---: | ---: | ---: | --- |
| `io_demo` | 1,950 / 2,448 (79%) | 3,465 / 4,896 (70%) | 1 / 12 (8%) | 61 / 92 (66%) | 67.42 MHz maximum; timing closed |

The `io_demo` image uses one RAMB16 for its boot ROM. The VGA framebuffer is
disabled; the VGA path uses the compact passthrough/background-color mode.

## Shared Pin Contract

The Basys2 `io_demo` exposes `fpga_top` ports and uses
[`basys2.ucf`](basys2.ucf):

- 50 MHz input clock
- Four controller/reset buttons
- Eight debug or controller switches
- Eight status LEDs
- 3:3:2 RGB VGA plus HSync and VSync

Buttons, switches, LEDs, seven-segment, VGA, PS/2, and PMOD diagnostics are
described by the current `io_demo` top-level implementation.

## Build

The SystemVerilog source remains authoritative. The build converts the complete
target closure to Verilog-2005, then runs the native ISE flow:

```text
SystemVerilog -> sv2v -> XST -> NGDBuild -> MAP -> PAR -> TRCE -> BitGen
```

Run from this directory:

```bash
cd iadtm_fpga/xilinx/basys2_xc3s250e
make tool-check
make TARGET=io_demo bit
```

Generated images are written to:

```text
`io_demo/build/basys2.bit`
```

### Build targets

| Target | Purpose |
| --- | --- |
| `make TARGET=<target> verilog` | Convert the selected SystemVerilog closure with `sv2v` |
| `make TARGET=<target> synth` | Run conversion and XST synthesis |
| `make TARGET=<target> bit` | Run the complete implementation and bitstream flow |
| `make TARGET=<target> timing` | Re-run TRCE on the routed design |
| `make TARGET=<target> clean` | Remove the selected target's generated build directory |
| `make TARGET=io_demo bit` | Complete supported Basys2 build |

Override tool locations without editing the Makefile:

```bash
make SV2V=/path/to/sv2v ISE_ROOT=/path/to/ISE TARGET=sms bit
```

The build intentionally requires `sv2v` version 0.0.13 for reproducible
Verilog conversion.

## Programming

Use the Basys 2 USB programming interface with Xilinx iMPACT or Digilent Adept.
Select `io_demo/build/basys2.bit` for the FPGA.

[`program.cmd`](program.cmd) is an iMPACT batch template, but its relative
`build/basys2.bit` path must be adjusted for the selected target before use.
Do not assume it points to the most recently built image.

## Current Hardware Implementation

- **IO_DEMO:**

| Resource | Utilization         |
| -------- | ------------------- |
| RAMB16   | 1 / 12              |
| Slices   | 1,950 / 2,448 (79%) |
| LUTs     | 3,465 / 4,896 (70%) |
| I/O      | 61 / 92 (66%)       |

- Timing: 0 errors
- Maximum frequency: 67.42 MHz
- DRC: 0 errors

