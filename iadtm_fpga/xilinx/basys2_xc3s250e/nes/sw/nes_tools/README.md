# NES ROM Tools (EP4CE6)

This directory contains helper tooling for the EP4CE6 NES bring-up path.

## Tool: nes_nrom_to_svh.py

`nes_nrom_to_svh.py` converts an iNES mapper-0 ROM into a generated
SystemVerilog include consumed by `nes_cpu_map.sv`:

- Input: `.nes` file (iNES format)
- Output 1: `hdl/nes_prg_rom_data.svh` (macro with PRG case items)
- Output 2: `sw/out/nes_rom_manifest.txt` (ROM metadata and vectors)

### Supported ROM constraints

- Mapper: 0 (NROM) only
- PRG size: 16 KB or 32 KB
- 16 KB PRG ROMs are mirrored to 32 KB (`$8000-$FFFF`)

### Command line usage

From `iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`:

```bash
python3 sw/nes_tools/nes_nrom_to_svh.py /path/to/rom.nes \
  --output hdl/nes_prg_rom_data.svh \
  --manifest sw/out/nes_rom_manifest.txt
```

### Generated manifest fields

The manifest captures key build/debug facts:

- source file path
- mapper / PRG / CHR bank counts
- trainer and mirroring flags
- PRG byte count and SHA-256
- NMI/RESET/IRQ vectors from `$FFFA-$FFFF`
- generated SV include path

## Makefile shortcut

Use the top-level target instead of calling the script directly:

```bash
make nes_rom NES_ROM=/path/to/rom.nes
```

This updates both generated outputs in one step.

For an end-to-end validation build:

```bash
make nes_ci NES_ROM=/path/to/rom.nes
```

This runs ROM conversion, manifest sanity checks, and Quartus map/fit/asm/sta.
