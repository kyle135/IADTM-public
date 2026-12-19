# NES ROM Tools

This directory contains the NES core's ROM, save-RAM and test tooling. The Gate X
public test ROM runner (`fetch_test_roms.py`, `run_gate_x.py`, `gate_x_roms.tsv`,
`gate_x_known_failures.tsv`) is described under Gate X in the
[NES README](../../README.md).

## Cartridge and Save Tools

`nes_ines_to_cart.py` converts iNES mappers 0, 1, 2, 3, 4, 5, 7, and 9 into the
generated cartridge configuration and PRG/CHR images. Unsupported mapper
numbers fail explicitly. Trainer data initializes PRG RAM at `$7000-$71FF`.
For battery-backed cartridges, pass an existing raw save at conversion time:

```bash
python3 nes_ines_to_cart.py game.nes --save-file game.sav \
  --output ../../hdl/nes_cart_data.svh \
  --manifest ../out/nes_rom_manifest.txt
```

The PRG images (`nes_prg_data.hex`, `nes_prg_ram_data.hex`) are written beside
`--output`, and `nes_cart_data.svh` names them without a directory, so the
tracked header is the same in every checkout. Keep `--output` in
`iadtm_ip/units/consoles/nes/hdl`: `nes_cart.sv` and `nes_prg_banks.sv` look for
the images in their own directory. Quartus does that by itself. Under
Verilator, which opens files relative to its working directory, they prefix the
directory of their own source file.

With `--absolute-paths` (Gate X's per-ROM builds) the images are named by absolute path
instead, and for a cartridge with CHR ROM the two pattern planes of the `NES_SYNC_CHR`
build are written too (`nes_chr_lo.hex`, `nes_chr_hi.hex`: the bytes with address bit 3
clear and set, each at the address without bit 3), named in `nes_chr_rom_data.svh` by
`NES_CHR_LO_HEX_FILE` and `NES_CHR_HI_HEX_FILE`. The ZedBoard flow writes its own copies
with `chr_init_to_hex.py`.

For mapper 4 the header also defines `NES_CART_MMC3_REVISION`, the MMC3 IRQ
counter revision `nes_mapper4` builds (its `REVISION` parameter): `"A"` (NEC
MMC3A: a reload to 0 sets the IRQ only when `$C001` requested it) for a NES 2.0
header with mapper 4 submapper 4, otherwise `"B"` (Sharp MMC3B/MMC3C). Plain
iNES headers do not record it; `--mmc3-revision A` (or `B`) overrides the
header, for a game whose cartridge is known to carry the other revision.

`compare_mame_frame.py` compares a frame of the ROM bench (`+fb_file`, in a
`NES_FRAME_BUFFER` build) with MAME's snapshot of the same ROM, pixel by pixel; its
header shows both commands.

`nes_save_ram.py` converts between raw 8 KiB `.sav` data and the exact-size
readmemh image used by the cartridge RTL:

```bash
python3 nes_save_ram.py encode game.sav nes_prg_ram_data.hex
python3 nes_save_ram.py decode nes_prg_ram_data.hex game.sav
```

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

`nes_nrom_to_svh.py` is no longer in this directory, so the command below does
not run. `make nes_rom NES_ROM=/path/to/rom.nes`, run from
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`, converts ROMs with
`nes_ines_to_cart.py` instead (see above). The original usage was:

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

For an end-to-end check, run the ROM in simulation:

```bash
make nes_sim NES_ROM=/path/to/rom.nes
```
