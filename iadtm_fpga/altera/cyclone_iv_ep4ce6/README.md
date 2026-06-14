# EP4CE6 FPGA Platform (iadtm_fpga)

This directory contains the Cyclone IV EP4CE6 top-level platform used in IADTM.

Primary goals in this target are:

1. Keep RTL integration compile-clean.
2. Provide a deterministic Verilator smoke flow for SDRAM path checks.
3. Preserve Quartus build/program targets for board bring-up.

## Current Status

- Top-level design: [hdl/fpga_top.sv](hdl/fpga_top.sv)
- Top-level testbench: [hvl/fpga_top_tb.sv](hvl/fpga_top_tb.sv)
- Build entrypoint: [Makefile](Makefile)
- Boot ROM source generation flow: [sw/README.md](sw/README.md)

The EP4CE6 device is resource-constrained for a full MIPS32 complex (CP0/CP1/MMU/TLB). Front-end compile/simulation flow is the primary objective; full place-and-route closure is expected on larger parts.

## FPGA Design Architecture

The design is a single-core MIPS32 platform with split instruction/data AHB ports, a boot ROM path for instruction fetch, an SDRAM arbitration path, and an APB peripheral window on the data side.

```mermaid
flowchart LR
	CLK[Board clock/reset]
	CPU[MIPS32 core\nAHB i_ + d_ ports]
	ROM[boot_rom_ahb\n0x1FC0_0000 window]
	ARB[SDRAM command arbiter\ni_ priority over d_]
	SDRAMC[sdram_hy57v641620_controller]
	BR[ahb_to_apb_bridge]
	APB[apb_peripherals wrapper\n8 slot decode]

	VGA[apb_vga]
	PS2[apb_ps2_controller]
	UART[apb_uart]
	I2C0[apb_i2c bus 0]
	I2C1[apb_i2c bus 1]
	APSDRAM[apb_sdram]
	UNK[slots 6/7\nerror response]

	SDRAMPINS[External SDRAM pins]
	VGAPINS[VGA pins]
	UARTPINS[UART pins]
	I2CPINS[I2C0/I2C1 pins]
	PS2PINS[PS/2 pins]

	CLK --> CPU
	CLK --> SDRAMC
	CLK --> APB

	CPU -->|i_ fetch| ROM
	CPU -->|i_/d_ memory req| ARB
	ARB --> SDRAMC
	SDRAMC --> SDRAMPINS

	CPU -->|d_ peripheral window| BR
	BR --> APB

	APB --> VGA --> VGAPINS
	APB --> PS2 --> PS2PINS
	APB --> UART --> UARTPINS
	APB --> I2C0 --> I2CPINS
	APB --> I2C1 --> I2CPINS
	APB --> APSDRAM --> SDRAMPINS
	APB --> UNK
```

### Data/Instruction Routing

1. Instruction port reads select boot ROM when address hits the boot window; otherwise reads are serviced from the SDRAM readback path.
2. Data port accesses route to APB when the peripheral window is selected; all other d_ accesses route through the SDRAM path.
3. SDRAM requests from i_ and d_ share a single command path; current policy prioritizes i_ over d_ under contention.

### APB Peripheral Slot Map

The APB wrapper decodes slot index from `PADDR[8:6]` and maps 64-byte windows:

| Slot | Address Range | Peripheral |
|---|---|---|
| 0 | `0x1000_0000..0x1000_003F` | `apb_vga` |
| 1 | `0x1000_0040..0x1000_007F` | `apb_ps2_controller` |
| 2 | `0x1000_0080..0x1000_00BF` | `apb_uart` |
| 3 | `0x1000_00C0..0x1000_00FF` | `apb_i2c` bus 0 |
| 4 | `0x1000_0100..0x1000_013F` | `apb_i2c` bus 1 |
| 5 | `0x1000_0140..0x1000_017F` | `apb_sdram` |
| 6 | `0x1000_0180..0x1000_01BF` | reserved/error |
| 7 | `0x1000_01C0..0x1000_01FF` | reserved/error |

### Top-Level RTL Composition

- Board/platform wrapper: [hdl/fpga_top.sv](hdl/fpga_top.sv)
- APB cluster and peripheral integration: [hdl/apb_peripherals.sv](hdl/apb_peripherals.sv)
- Boot ROM image module: [hdl/boot_rom_ahb.sv](hdl/boot_rom_ahb.sv)
- Directed TB with SDRAM BFM: [hvl/fpga_top_tb.sv](hvl/fpga_top_tb.sv)

## Directory Layout

- [hdl](hdl): board top and wrappers
- [hvl](hvl): directed simulation testbench + SDRAM BFM
- [sw](sw): SDRAM monitor/boot ROM source generator
- [syn](syn): Quartus project collateral
- [doc](doc): platform-specific notes

## Prerequisites

### Quartus flow

- Intel/Altera Quartus installed (default path used by Makefile):
	- `/NAS/tools/altera/18.0/quartus/bin`

Override with:

```bash
make QUARTUS=/path/to/quartus/bin <target>
```

### Verilator flow

- Verilator available in `PATH`
- `clang++` available in `PATH`
- GNU Make

The local flow forces Verilator-generated C++ compilation through clang/C++20 for host compatibility.

## Quick Start

From this directory:

```bash
cd /NAS/users/kgilsdorf/IADTM/iadtm_fpga/altera/cyclone_iv_ep4ce6
```

### 1) Run simulation smoke test (recommended first)

```bash
make verilator_smoke
```

This runs:

1. `verilator_lint`
2. `verilator_sim` (compile + execute)

Expected terminal tail includes lines like:

- `PASS: byte_read_lane2_mask = 0x00cd0000`
- `PASS: half_read_upper_mask = 0xbeef0000`
- `All directed SDRAM arbitration/HSIZE tests passed.`

### 2) Quartus build

```bash
make bit
```

Equivalent stages:

1. `make synth`
2. `make fit`
3. `make asm`
4. `make sta`

### 3) Program board via JTAG

```bash
make program
```

Optional cable override:

```bash
make CABLE="USB-Blaster [X-Y]" program
```

## Make Targets

| Target | Description |
|---|---|
| `make synth` | Quartus Analysis & Synthesis |
| `make fit` | Quartus fitter/place-and-route |
| `make asm` | Quartus assembler (`.sof`) |
| `make sta` | Quartus static timing analysis |
| `make bit` | Full Quartus compile pipeline |
| `make program` | Program `.sof` over JTAG |
| `make verilator_lint` | Verilator lint (`top_tb`) |
| `make verilator_compile` | Build Verilator executable |
| `make verilator_sim` | Compile + run directed simulation |
| `make verilator_smoke` | Lint + simulation convenience target |
| `make clean` | Remove Quartus/Verilator generated artifacts |

## Software / Boot ROM Regeneration

The boot ROM image used by [hdl/boot_rom_ahb.sv](hdl/boot_rom_ahb.sv) is source-managed through the software tree.

Use:

```bash
cd sw
make gen
```

Reference details are documented in [sw/README.md](sw/README.md).

## NES Mapper-0 ROM Workflow

For the NES bring-up path (`nes_fpga_top` + `nes_cpu_map`), a mapper-0 iNES ROM
can be embedded directly into RTL PRG storage via generated include data.

Generate ROM artifacts:

```bash
make nes_rom NES_ROM=/absolute/path/to/rom.nes
```

Generated outputs:

- `hdl/nes_prg_rom_data.svh`
  - Macro-expanded PRG case items consumed by `nes_cpu_map.sv`.
- `sw/out/nes_rom_manifest.txt`
  - Manifest with ROM metadata, SHA-256, and NMI/RESET/IRQ vectors.

After generating ROM data, rebuild as usual:

```bash
make bit
```

Current NES visual test path:

- `hdl/nes_vga_bg_test.sv` generates a deterministic 640x480 color-bar pattern
  on VGA to validate raster output plumbing before full PPU rendering.

Reference details for tool usage live in [sw/nes_tools/README.md](sw/nes_tools/README.md).

## Simulation Notes

- Testbench module remains `top_tb` in [hvl/fpga_top_tb.sv](hvl/fpga_top_tb.sv) to match existing flow conventions.
- The testbench includes a pin-level SDRAM BFM and directed checks for:
	- instruction vs data arbitration behavior
	- byte/halfword write strobe/lane mapping
	- byte/halfword read masking/alignment

## Troubleshooting

### Verilator compile fails with `g++` coroutine/C++20 errors

This Makefile already forces clang for generated build steps. If environment overrides interfere, ensure `clang++` is visible and rerun:

```bash
make clean
make verilator_smoke
```

### Quartus JTAG cable not detected on Linux

Check USB-Blaster permissions/udev setup and verify cable name used in `CABLE`.

### Stale generated artifacts causing confusion

Run:

```bash
make clean
```

and regenerate as needed.

## External References

- Intel FPGA software downloads:
	- https://www.intel.com/content/www/us/en/collections/products/fpga/software/downloads.html
- USB-Blaster Linux permissions discussion:
	- https://community.intel.com/t5/Intel-Quartus-Prime-Software/Quartus-II-JTAG-Server-Error-Code-89/td-p/162221

## NES Bring-Up Docs

- [doc/NES_TEST_ROMS_AND_PLAN.md](doc/NES_TEST_ROMS_AND_PLAN.md)
- [doc/NES_BRINGUP_CHECKLIST.md](doc/NES_BRINGUP_CHECKLIST.md)
- [doc/NES_PPU_PHASE1_PLAN.md](doc/NES_PPU_PHASE1_PLAN.md)
- [doc/NES_UNDERGRAD_LESSON.md](doc/NES_UNDERGRAD_LESSON.md)
- [doc/NES_CPU_MAP_UNDERGRAD_WALKTHROUGH.md](doc/NES_CPU_MAP_UNDERGRAD_WALKTHROUGH.md)
- [doc/NES_BACKGROUND_PIPELINE_ACADEMIC_NOTES.md](doc/NES_BACKGROUND_PIPELINE_ACADEMIC_NOTES.md)
- [doc/NES_RTL_SIGNAL_FLOW_DIAGRAMS.md](doc/NES_RTL_SIGNAL_FLOW_DIAGRAMS.md)
