# TG16 — Digilent Basys 2 / RZRD EP4CE6 Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory is the Basys 2 / EP4CE6 board integration for the shared TG16
core in
[`iadtm_ip/units/consoles/tg16`](../../../../iadtm_ip/units/consoles/tg16/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
bring-up phase status.

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper around the shared `tg16` core
- `syn/` — Quartus project, constraints, reports, and SOF for the RZRD EP4CE6
  target (top entity `tg16`)
- `Makefile` — drives the shared core's simulation/lint/ROM targets (pulling
  sources from `iadtm_ip/units/consoles/tg16` via `IADTM_CONSOLE_DIR`) plus
  the local Quartus build

## Quick start

```bash
cd iadtm_fpga/xilinx/basys2_xc3s250e/tg16
make verilator_sim              # tg16_system smoke test
make verilator_lint_top         # lint the full board-top hierarchy
make bit                        # full Quartus build
```

Run `make` with no target for `verilator_sim`, or see the `tg16_gate_*`
targets for the staged bring-up ladder.
