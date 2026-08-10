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

