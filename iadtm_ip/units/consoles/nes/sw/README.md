# NES Software Tree

ROM tooling and example programs for the NES core. The `make` targets named
below are in the board-level Makefile,
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes/Makefile`.

## Layout

- `nes_examples/` — example and fixture ROM sources (C and 6502 assembly)
- `nes_tools/` — ROM conversion (`nes_ines_to_cart.py`), save RAM
  (`nes_save_ram.py`), frame conversion (`ppm_to_png.py`) and the Gate X public
  test ROM runner (`fetch_test_roms.py`, `run_gate_x.py`); see its README
- `test_roms/` — the Gate X public test ROMs, fetched by `fetch_test_roms.py`
  (not committed)
- `out/` — generated ROMs, logs and Gate X results

The EP4CE6 SDRAM boot monitor that used to be copied here (`sdram_os/` and its
`Makefile`) was removed on 2026-12-06; it belongs to the EP4CE6 board and stays
in `iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/sw/sdram_os`.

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

To feed homebrew or test ROMs into the NES simulation flow:

```bash
cd ..
make nes_rom NES_ROM=/absolute/path/to/rom.nes
```

This emits:

- `../hdl/nes_prg_rom_data.svh`
- `out/nes_rom_manifest.txt`

Manifest includes mapper and bank metadata, SHA-256 of the expanded 32 KB PRG
image, and NMI/RESET/IRQ vectors extracted from ROM bytes `$FFFA-$FFFF`.
