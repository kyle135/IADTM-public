# IADTM FPGA Platform Support

This directory contains the FPGA board projects for the IADTM workspace.
It includes the vendor-specific top levels, shared build tooling, board-carrier
projects, and archived experiments for the Intel/Altera and Xilinx targets.

## Directory Map

- `altera/` - Quartus-based Cyclone IV projects, board carriers, and archives
- `xilinx/` - Vivado-based Kintex-7 projects
- `inc/` - shared toolchain setup, helper scripts, and common make fragments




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


## Board / Project Index

- **Altera**
  - **[Cyclone 4 EP4CE6 (RZD)]()**
    - FPGA:
    - On-Board Peripherals:
      - 3-bit VGA Port
    - Plug-In Peripherals:
      - OMDAZZ VGA/SD Card
    - Images:
  - **[Cyclone 4 EP4CE6E22C8N]()**
    - FPGA: EP4CE6
      | LE's (K) | M9K memory blocks | Embedded memory (Kb\]) | 18x18 multipliers | Global clock networks | PLLs |
      | -------- | ------------------| -------------------- | ----------------- | --------------------- | ---- |
      |  6       | 30                | 270                  | 15                | 10                    | 2    |
    - On-Board Peripherals:
      - 50 MHz/27 MHz Clocks
      - USB-to-Serial Interface (CH340)
      - 4x User Buttons
      - 5x LEDs
      - Winbond W25Q64JVSIQ (64 Mbit / 8 MB Serial NOR Flash)
    - Plug-In Peripherals:
    - Images:
  - **[Cyclone 4 EP4CGX150](altera/cyclone_iv_ep4cgx150/README.md)**
    - FPGA: EP4CGX150
      | LE's (K) | M9K memory blocks | Embedded memory (Kb) | 18x18 multipliers | Global clock networks | PLLs |
      | -------- | ------------------| -------------------- | ----------------- | --------------------- | ---- |
      | 150      | 720               | 6,480                | 360               | 30                    | 8    |
    - On-Board Peripherals:
      - 32MB SDRAM
    - Plug-In Peripherals:
      - 64MB SDRAM
    - Images:
      - SGI 4D/240
        - CPU: [4-Core R3000 MIPS @ 40MHz]((../iadtm_ipunits/cpu/))
- **Xilinx**
  - **[BAYSYS2 Board]()**
    - FPGA: Xilinx Spartan3E-100 CP132
        | CLB Rows | CLB Columns | CLB Total  | Slices  | LUTs/Flip-Flops | Equivalent Logic Cells | RAM16/SRL16 | Distributed RAM Bits |
        | -------- | ----------- | ---------- | ------- | --------------- | ---------------------- | ----------- | -------------------- |
        | 22       | 16          | 240        | 960     | 1,920           | 2,160                  | 960         | 15,360               
    - On-Board Peripherals:
      - Atmel AT90USB2 Full-speed USB2 port providing board power and programming/data transfer interface
      - Xilinx Platform Flash ROM to store FPGA configurations
      - ? LEDs
      - 4-digit 7-segment display
      - 4 buttons
      - 8 slide switches
      - 1 PS/2 port 
      - 8-bit VGA port
      - User-settable clock (25/50/100MHz), plus socket for 2nd clock
      - 4 x 6-pin header expansion connectors
    - Plug-In Peripherals
    - Images:
      - Sega Master System (SMS)
        - CPU: zil_z80 (Zilog Z80)
        - Memory:
      - Turbo Graphics 16 (TG16)
        - CPU: huc_6280 (Hudson Soft HuC6280)
        - Memory:
        - I/O:
      - Nintendo Entertainment System (NES)
        - CPU: mos_6502 (MOS Technology 6502)
        - Memory:


## Repository Notes

- The top-level FPGA projects are vendor-specific wrappers around a shared RTL
  and simulation strategy.
- Archived or experimental boards are kept under `altera/_archive/` so older
  reference material remains available.

## Suggested Next Places To Read

- [EP4CE6 platform README](altera/cyclone_iv_ep4ce6/README.md)
- [EP4CE6 NES bring-up notes](altera/cyclone_iv_ep4ce6_nes/README.md)
- [RZRD EP4CE6 SMS bring-up notes](altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms/README.md)
- [RZRD EP4CE6 TG16 bring-up notes](altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_tg16/README.md)


