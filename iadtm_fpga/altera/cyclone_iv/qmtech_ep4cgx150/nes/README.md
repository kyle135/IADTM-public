# NES — Board Directory Under the QMTECH EP4CGX150 Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory holds the board-level simulation flow for the shared NES core in
[`iadtm_ip/units/consoles/nes`](../../../../../iadtm_ip/units/consoles/nes/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
staged bring-up ladder (Levels A-Q, Gates R-W).

It sits under the QMTECH EP4CGX150 tree (moved from the retired Cmod A7 tree on
2026-12-05). The EP4CGX150 with its I/O board is one of the NES's two boards, with
the [ZedBoard](../../../../xilinx/zedboard_xc7z020/nes/README.md), but there is no
EP4CGX150 NES wrapper yet, so no NES board image builds from this directory
(`HW-026`). The RZRD EP4CE6 Quartus project that used to live in `syn/`, and its
`nes_ci` target, were removed on 2026-12-06: the EP4CE6 is too small for the NES.

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper for the Basys 2 XC3S250E. No
  flow in this directory reads it. The Basys 2 board installed is an XC3S100E,
  and its Makefile has no console targets (`VER-003`).
- `rom/public_domain_smoke.nes` — the self-authored public-domain smoke ROM
  (`nes_compat_check`)
- `Makefile` — drives the shared core's simulation, ROM and check targets
  (pulling sources from `iadtm_ip/units/consoles/nes` via `IADTM_CONSOLE_DIR`),
  including `nes_sim_all`, `nes_public_rom_check` (Verilator) and
  `nes_public_rom_questa` (Questa) for the Gate X public test ROMs

## Quick start

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_hello        # build the bundled hello-world ROM
make nes_sim NES_ROM=/path/to/rom.nes
make nes_sim_all      # every board-level check, with a summary
```

Run `make help` for a target list.
