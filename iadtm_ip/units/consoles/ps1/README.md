# PlayStation (PS1) — Placeholder

**Status:** not started. This is a placeholder directory reserving the unit's
location and naming so board targets can be scaffolded against it later.

## Planned layout

Follows the same shape as the other consoles in this category (see
[`../CATEGORY.md`](../CATEGORY.md)):

- `hdl/` — board-independent core RTL; top-level module will be `ps1`
  (`hdl/ps1.sv`)
- `hvl/` — testbenches
- `sw/` — ROM/BIOS tooling, test images
- `doc/` — design notes, block diagrams

## Reference specs (Sony PlayStation, SCPH-1000/1001)

| Sub-system | Specification |
|---|---|
| CPU | MIPS R3000A-compatible (LSI CoreWare CW33300) @ 33.8688 MHz |
| GPU | Custom 2D/3D rasterizer, 1 MB VRAM |
| SPU | 24-channel ADPCM, 512 KB sound RAM |
| Main RAM | 2 MB |
| BIOS | 512 KB mask ROM |
| CD-ROM | Sony custom controller, ~2x (300 KB/s) |
| I/O | 2x controller/memory-card ports, serial I/O |

No RTL exists yet. When work starts, follow the `nes`/`sms`/`tg16` pattern:
shared core here, board-specific top wrappers and synthesis projects under
`iadtm_fpga/xilinx/<board>/ps1/`.

This has everything
https://psx.arthus.net/sdk/Psy-Q/DOCS/
