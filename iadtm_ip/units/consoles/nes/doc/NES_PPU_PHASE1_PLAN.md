# NES PPU Phase-1 Plan (Background First)

This plan defines the first real rendering milestone beyond register stubs.

## Goal

Render a deterministic background pattern driven by PPU address/data writes,
without sprites or APU dependencies.

Current status:

- A deterministic VGA color-bar bring-up path is implemented in
   `hdl/nes_vga_bg_test.sv` and wired through `nes_fpga_top.sv`.
- This validates raster timing/output plumbing before full PPU pixel logic.

## Scope

1. Keep mapper support at NROM only.
2. Implement CPU-visible behavior for:
   - `$2000` (PPUCTRL)
   - `$2001` (PPUMASK)
   - `$2002` (PPUSTATUS)
   - `$2005` (PPUSCROLL)
   - `$2006` (PPUADDR)
   - `$2007` (PPUDATA)
3. Implement a minimal nametable + palette RAM path.
4. Drive a stable VGA-compatible raster output path.

## Deferred

1. Sprite evaluation and OAM DMA behavior.
2. Pixel-perfect NES timing parity.
3. APU/audio mixing.
4. Non-NROM mappers.

## Exit Criteria

1. CPU writes via `$2006/$2007` alter visible background output.
2. Vblank status and NMI behavior remain stable.
3. `make nes_sim_all` stays green (this plan once named `make nes_ci`, the EP4CE6 Quartus build removed on 2026-12-06).
