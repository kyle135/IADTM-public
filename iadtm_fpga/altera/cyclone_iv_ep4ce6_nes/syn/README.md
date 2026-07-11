# EP4CE6 Synthesis Notes

This directory contains Quartus project collateral for the EP4CE6 target.

## NES Bring-Up Scaffolding (Items 1, 2, 3)

The following HDL building blocks were added under `../hdl` to start a
minimal NES-oriented path on EP4CE6:

- `nes_cpu_map.sv`
  - 6502 CPU map skeleton for:
    - 2 KB RAM mirrored at `0x0000..0x1FFF`
    - PPU register window mirrored at `0x2000..0x3FFF`
    - Joypad registers at `0x4016` and `0x4017`
    - NROM PRG region at `0x8000..0xFFFF`
- `nes_ppu_regs.sv`
  - Basic CPU-visible PPU register bank for `$2000..$2007` behavior,
    including status read/latch clear and simple NMI gating from vblank.
- `nes_joypad.sv`
  - NES serial joypad shift interface with strobe/latch/read pulse behavior.

These blocks are intentionally minimal and compile-safe. They are intended as
an integration foundation, not full cycle-accurate NES compatibility.

## Current Integration State

- Existing top-level remains `fpga_top.sv`.
- Dedicated NES wrapper now exists as `nes_fpga_top.sv` and wires
  `mos_6502` directly into `nes_cpu_map` (including NMI).
- Quartus top-level in `fpga_top.qsf` can be set to `TOP_LEVEL_ENTITY nes_fpga_top`.
- The legacy platform top-level (`fpga_top`) is still available in the source
  list for fallback and comparison.

## Next Wiring Step

To activate this path, switch the QSF top-level assignment to `nes_fpga_top`:

```tcl
set_global_assignment -name TOP_LEVEL_ENTITY nes_fpga_top
```

The wrapper already connects:

- `mos_6502` bus signals (`o_adr`, `o_rd_wr_n`, `o_dat`, `i_dat`)
- NMI path (`i_nmi_n`) from `nes_cpu_map`
- Joypad button sources from board inputs
- VGA is driven by the staged renderer, and audio is now wired through the APU bring-up path

## Verification

The workspace Verilator smoke/lint flow remains available through:

```bash
make verilator_lint
```

Warnings are present elsewhere in the design, but no syntax errors were
introduced by these NES scaffold modules.

## ROM Manifest

NES mapper-0 ROM conversion emits a build manifest at:

- `sw/out/nes_rom_manifest.txt`

Generate it with:

```bash
make nes_rom NES_ROM=/absolute/path/to/rom.nes
```

For end-to-end ROM validation and compile checks:

```bash
make nes_ci NES_ROM=/absolute/path/to/rom.nes
```

The manifest records mapper/bank metadata, PRG SHA-256, and vector addresses
used by the embedded PRG image.

Current visual phase-1 path uses `hdl/nes_vga_bg_test.sv` (wired in
`nes_fpga_top.sv`) to generate a deterministic VGA background pattern while PPU
pixel pipeline work is in progress.

Known-good baseline run is documented in:

- `doc/NES_BRINGUP_CHECKLIST.md`

## Frozen Legal Baseline

This repository now includes a self-authored public-domain mapper-0 smoke ROM:

- `syn/public_domain_smoke.nes`

To regenerate the embedded PRG include and manifest from that ROM:

```bash
make nes_ci NES_ROM=syn/public_domain_smoke.nes
```

This keeps the committed NES baseline redistributable while preserving a
repeatable Quartus map/fit/asm/sta validation path.
