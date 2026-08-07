# IADTM FPGA Platform Support

This directory contains the FPGA board projects for the IADTM workspace.
It includes the vendor-specific top levels, shared build tooling, board-carrier
projects, and archived experiments for the Intel/Altera and Xilinx targets.

## Directory Map

- `altera/` - Quartus-based Cyclone IV projects, board carriers, and archives
- `xilinx/` - Vivado-based Kintex-7 projects
- `inc/` - shared toolchain setup, helper scripts, and common make fragments

## Board / Project Index

| Path | Board / Project | Toolchain | Notes |
|------|-----------------|-----------|-------|
| `altera/cyclone_iv_ep4ce6/` | EP4CE6 FPGA platform | Quartus Prime 18.0 | Main Cyclone IV EP4CE6 bring-up target; includes Verilator smoke flow and NES support |
| `altera/cyclone_iv_ep4ce6_nes/` | EP4CE6 NES bring-up | Quartus Prime 18.0 | NES-oriented wrapper around the EP4CE6 platform |
| `altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms/` | RZRD EP4CE6 Sega Master System bring-up | Quartus Prime 18.0 | SMS-oriented wrapper for the RZRD board |
| `altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_tg16/` | RZRD EP4CE6 TurboGrafx-16 / PC Engine bring-up | Quartus Prime 18.0 | HuC6280-based console path for the RZRD board |
| `altera/cyclone_iv_ep4cgx150/` | Cyclone IV GX EP4CGX150 MIPS32 SoC | Quartus Prime 18.0 | QMTECH core-board SoC target |
| `altera/cyclone_iv_ep4cgx75/` | Cyclone IV GX EP4CGX75 PCIe x4 board | Quartus Prime 18.0 | A-E4GX V3.0 PCIe development board |
| `altera/boards/cyclone_iv_ep4ce6_io_board/` | EP4CE6 passive module carrier | KiCad 9 / board CAD | Passive adapter for SDRAM, SD card, UART, and VGA modules |
| `altera/boards/cyclone_iv_ep4cgx150_io_board/` | EP4CGX150 I/O daughterboard | KiCad 9 / board CAD | Rigid stacked I/O board for the QMTECH EP4CGX150 platform |
| `altera/_archive/Arria10GX_10AX115/` | Arria 10 GX development kit archive | Quartus Prime Pro 24.1std | Archived reference material and prior Arria 10 work |
| `xilinx/XCK70T/` | HVS HYVISION PCIE-OPT01 / XC7K70T | Vivado 2023.2 | Kintex-7 PCIe x4 target |

Each board or project directory has its own README with the hardware-specific
details: pinout, memory map, build flow, and bring-up notes.

## Shared Toolchain Setup

The common vendor path configuration lives in [inc/tools.mk](inc/tools.mk).
It defines the tool roots used by the board Makefiles, including:

- `ALTERA_HOME` and `QUARTUS_BIN`
- `XILINX_HOME` and `XILINX_VIVADO_HOME`
- shared open-source tool roots used by simulation and lint flows

That file also includes the shared FPGA tooling from the `iadtm_ip` workspace,
so the board projects and reusable IP library stay on the same build
conventions.

## Build Entry Points

Each board directory provides its own `Makefile` and vendor project files.
Common entry points are:

```bash
cd altera/cyclone_iv_ep4cgx75
make synth
make fit
make bit
make program
```

```bash
cd xilinx/XCK70T
make synth
make pnr
make bit
make sta
```

```bash
cd altera/cyclone_iv_ep4ce6
make verilator_smoke
make bit
```

```bash
cd altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_tg16
make tg16_gate_a
make tg16_gate_b
make bit
```

For Quartus projects, `make bit` runs analysis and synthesis, fitter,
assembler, and timing analysis. For Vivado projects, `make bit` runs the batch
build flow defined in the local `build.tcl`.

## Repository Notes

- The top-level FPGA projects are vendor-specific wrappers around a shared RTL
  and simulation strategy.
- The `altera/boards/` tree contains carrier-board and daughterboard CAD rather
  than FPGA RTL.
- Archived or experimental boards are kept under `altera/_archive/` so older
  reference material remains available.

## Suggested Next Places To Read

- [EP4CE6 platform README](altera/cyclone_iv_ep4ce6/README.md)
- [EP4CE6 NES bring-up notes](altera/cyclone_iv_ep4ce6_nes/README.md)
- [RZRD EP4CE6 SMS bring-up notes](altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms/README.md)
- [RZRD EP4CE6 TG16 bring-up notes](altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_tg16/README.md)
- [EP4CGX150 SoC README](altera/cyclone_iv_ep4cgx150/README.md)
- [EP4CGX75 board README](altera/cyclone_iv_ep4cgx75/README.md)
- [XCK70T board README](xilinx/XCK70T/README.md)
