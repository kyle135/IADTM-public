# EP4CE6 Software Tree

This directory contains software/firmware sources for the Cyclone IV EP4CE6 top.

## Purpose

The SDRAM boot monitor (small BIOS/OS layer) is now managed as source code in this `sw` tree rather than only as a generated case table inside `hdl/boot_rom_ahb.sv`.

## Layout

- `sdram_os/monitor_generator.py`
  - Builds stage-2 monitor code (runs from SDRAM at `0x0000_0000`).
  - Builds stage-1 loader code (runs from boot ROM at `0x1FC0_0000`).
  - Emits generated artifacts into `sw/out`.
- `sdram_os/host_tool.py`
  - Host helper for UART monitor commands (`R`, `W`, `J`, `L`).
- `out/`
  - Generated outputs (`boot_rom_ahb.sv`, stage word dump files).
- `nes_tools/`
  - `nes_nrom_to_svh.py` converter for mapper-0 iNES ROMs.
  - Generates PRG include data for RTL and a ROM manifest file.

## Regeneration

From this directory:

```bash
python3 sdram_os/monitor_generator.py \
  --boot-rom-out ../../hdl/boot_rom_ahb.sv \
  --out-dir ../out
```

That command refreshes `hdl/boot_rom_ahb.sv` from source and writes debug artifacts to `sw/out`.

## NES ROM Generation

The repository supports direct source compilation to iNES ROM via cc65 (`cl65`).
`cc65`, `ca65`, and `ld65` are required on `PATH`.

Build a ROM from a C or 6502 assembly source file:

```bash
make nes_build NES_SRC=/absolute/path/to/program.c
```

or

```bash
make nes_build NES_SRC=/absolute/path/to/program.s NES_SRC_OUT=sw/out/my_game.nes
```

Build from source and immediately generate FPGA PRG include data:

```bash
make nes_from_src NES_SRC=/absolute/path/to/program.c
```

Build the included minimal hello-world example:

```bash
make nes_hello
```

This compiles `sw/nes_examples/hello_nes.c` into `sw/out/hello_nes.nes`, then
generates `hdl/nes_prg_rom_data.svh` and `sw/out/nes_rom_manifest.txt`.

To feed mapper-0 homebrew/test ROMs into the EP4CE6 NES flow:

```bash
cd ..
make nes_rom NES_ROM=/absolute/path/to/rom.nes
```

This emits:

- `../hdl/nes_prg_rom_data.svh`
- `out/nes_rom_manifest.txt`

Manifest includes mapper and bank metadata, SHA-256 of the expanded 32 KB PRG
image, and NMI/RESET/IRQ vectors extracted from ROM bytes `$FFFA-$FFFF`.

To run conversion + Quartus map/fit/asm/sta with manifest checks in one step:

```bash
make nes_ci NES_ROM=/absolute/path/to/rom.nes
```
