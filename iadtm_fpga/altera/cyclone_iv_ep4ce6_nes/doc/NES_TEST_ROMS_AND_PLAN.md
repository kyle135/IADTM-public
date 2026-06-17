# NES Test ROM Plan (EP4CE6)

This plan prioritizes deterministic validation before gameplay testing.

## Stage 1: CPU Baseline

1. Run a CPU-focused ROM through `make nes_ci`.
2. Confirm manifest vectors (`nmi_vector`, `reset_vector`, `irq_vector`) match ROM expectations.
3. Verify build passes map/fit/asm/sta with no new errors.

## Stage 2: PPU Register and NMI Behavior

1. Use a PPU status/vblank-oriented test ROM (mapper 0 only).
2. Confirm register access paths to `$2000-$2007` and NMI assertion paths are exercised.
3. Record pass/fail and observed behavior in bring-up notes.

## Stage 3: Controller I/O Sanity

1. Use a ROM that reads `$4016/$4017`.
2. Validate button visibility:
   - `seg[0]`: A
   - `seg[1]`: B
   - `seg[2]`: Select
   - `seg[3]`: Start
3. Confirm active-low segment behavior matches key presses.

## Stage 4: Intro Homebrew (Mapper 0)

1. Pick simple NROM homebrew after Stage 1-3 are stable.
2. Use `make nes_ci NES_ROM=/path/to/homebrew.nes`.
3. Track ROM hash and vectors from manifest for reproducibility.

## Command Summary

```bash
make nes_rom NES_ROM=/absolute/path/to/rom.nes
make nes_ci NES_ROM=/absolute/path/to/rom.nes
```

Artifacts:

- `hdl/nes_prg_rom_data.svh`
- `sw/out/nes_rom_manifest.txt`
