# NES — Digilent Basys 2 (XC3S250E) Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory is the Basys 2 board integration for the shared NES core in
[`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
staged bring-up ladder (Levels A-P).

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper that maps Basys 2 clock/button/
  switch/VGA pins onto the shared `fpga_top` core
- `syn/` — Xilinx ISE synthesis and place-and-route project for
  `XC3S250E-4CPG132`
- `Makefile` — drives the shared core's simulation/ROM/CI targets (pulling
  sources from `iadtm_ip/units/consoles/nes` via `IADTM_CONSOLE_DIR`) plus the
  local ISE build

## Quick start

```bash
cd iadtm_fpga/xilinx/basys2_xc3s250e/nes
make nes_hello        # build the bundled hello-world ROM
make nes_sim NES_ROM=/path/to/rom.nes
make nes_ci NES_ROM=/path/to/rom.nes   # ROM validation + full ISE build
```

Run `make help` for the full target list — it is unchanged from the shared
core's Make interface, just invoked from this board target.
