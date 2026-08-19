# Digilent Basys 2 XC3S250E Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the IADTM Sega Master System, Nintendo
Entertainment System, and TurboGrafx-16/PC Engine targets.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | All three console images complete synthesis, place-and-route, timing, and bitstream generation |
| **Maturity** | **Timing Closed**; retained reports do not record a current physical-board validation run |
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
| **Current images** | Sega Master System, Nintendo Entertainment System, and TurboGrafx-16/PC Engine |

## FPGA Resources

These are XC3S250E device capacities. Target-specific utilization is shown in
[Implementation Results](#implementation-results).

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

All three console images complete synthesis, place-and-route, timing analysis,
and bitstream generation in the retained ISE reports. These results were not
re-run during this documentation pass, and they do not by themselves confirm
console accuracy or testing on a currently connected physical board.

### Project Images

| Target | CPU | Board result | Detailed documentation |
| --- | --- | --- | --- |
| Sega Master System | Zilog Z80-compatible `zil_z80` | Bitstream and timing pass | [`sms/README.md`](sms/README.md) |
| Nintendo Entertainment System | MOS 6502-compatible `mos_6502` | Bitstream and timing pass | [`nes/README.md`](nes/README.md) |
| TurboGrafx-16 / PC Engine | Hudson Soft HuC6280-compatible `huc_6280` | Bitstream and timing pass | [`tg16/README.md`](tg16/README.md) |

The target directories also retain Quartus projects and simulation collateral
for the RZRD EP4CE6 board. The parent Makefile is the source of truth for Basys
2 builds; target-local Makefiles are the retained EP4CE6 flows.

## Implementation Results

The following values are copied from the target-local ISE implementation
reports documented in each target README.

| Target | Occupied slices | LUTs | RAMB16 | Bonded I/O | Timing result |
| --- | ---: | ---: | ---: | ---: | --- |
| SMS | 2,031 / 2,448 (82%) | 3,711 / 4,896 (75%) | 12 / 12 (100%) | 31 / 92 (33%) | 50 MHz constraint met |
| NES | 1,225 / 2,448 (50%) | 2,227 / 4,896 (45%) | 1 / 12 (8%) | 31 / 92 (33%) | 50 MHz constraint met |
| TG16 | 2,083 / 2,448 (85%) | 3,802 / 4,896 (77%) | 6 / 12 (50%) | 31 / 92 (33%) | Board and master-clock constraints met |

All three images use resource-reduced hardware paths selected by the
`XILINX_ISE` define. Full behavioral implementations remain available to
simulation where the XC3S250E cannot hold the complete design.

## Shared Pin Contract

All Basys 2 images expose the same `basys2_top` ports and use
[`basys2.ucf`](basys2.ucf):

- 50 MHz input clock
- Four controller/reset buttons
- Eight debug or controller switches
- Eight status LEDs
- 3:3:2 RGB VGA plus HSync and VSync

Target-specific button, switch, and LED meanings are described in the target
READMEs.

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
make TARGET=sms bit
make TARGET=nes bit
make TARGET=tg16 bit
```

Generated images are written to:

```text
sms/build/basys2.bit
nes/build/basys2.bit
tg16/build/basys2.bit
```

### Build targets

| Target | Purpose |
| --- | --- |
| `make TARGET=<target> verilog` | Convert the selected SystemVerilog closure with `sv2v` |
| `make TARGET=<target> synth` | Run conversion and XST synthesis |
| `make TARGET=<target> bit` | Run the complete implementation and bitstream flow |
| `make TARGET=<target> timing` | Re-run TRCE on the routed design |
| `make TARGET=<target> clean` | Remove the selected target's generated build directory |
| `make sms-bit`, `make nes-bit`, `make tg16-bit` | Convenience aliases for complete builds |

Override tool locations without editing the Makefile:

```bash
make SV2V=/path/to/sv2v ISE_ROOT=/path/to/ISE TARGET=sms bit
```

The build intentionally requires `sv2v` version 0.0.13 for reproducible
Verilog conversion.

## Programming

Use the Basys 2 USB programming interface with Xilinx iMPACT or Digilent Adept.
Select the generated `<target>/build/basys2.bit` file for the FPGA.

[`program.cmd`](program.cmd) is an iMPACT batch template, but its relative
`build/basys2.bit` path must be adjusted for the selected target before use.
Do not assume it points to the most recently built image.

## Current Hardware Reductions

- **SMS:** Native VRAM/WRAM primitives and a reduced two-color VGA renderer;
  audio is omitted from the Basys 2 image.
- **NES:** Sparse bootstrap PRG lookup, native CPU RAM, and a reduced VGA test
  renderer; the fuller renderer remains available to simulation.
- **TG16:** Native clock and palette-memory primitives; audio is omitted from
  the Basys 2 image.

See each target README for emulation accuracy, simulation gates, ROM workflows,
and the retained EP4CE6 implementation details.

## Known Limitations

- ISE 14.7 is a legacy toolchain and may require a supported compatibility
  environment on modern Linux systems.
- SMS consumes every RAMB16 block and TG16 uses 85% of the available slices,
  leaving limited margin for added hardware.
- The target-local READMEs describe both EP4CE6 and Basys 2 implementations;
  check the named section and build command before interpreting a result.
- Build results summarized here were not re-run during documentation
  normalization.
