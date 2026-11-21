# NES — Board Directory Under the Cmod A7 Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory holds the board-level simulation flow and an RZRD EP4CE6
Quartus project for the shared NES core in
[`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
staged bring-up ladder (Levels A-Q, Gates R-W).

It sits under the Cmod A7 tree, but the NES is not ported to the Cmod A7:
there is no Cmod A7 wrapper, and `make TARGET=nes bit` in the parent directory
stops with an error (`HW-027`). No NES board image builds from this directory
(`HW-026`).

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper for the Basys 2 XC3S250E. No
  flow in this directory reads it. The Basys 2 board installed is an XC3S100E,
  and its Makefile has no console targets (`VER-003`).
- `syn/` — Quartus project (`fpga_top.qpf`, `fpga_top.qsf`, `fpga_top.sdc`)
  for the RZRD EP4CE6 (`EP4CE6E22C8`, top entity `nes`), plus the
  public-domain smoke ROM `public_domain_smoke.nes`
- `Makefile` — drives the shared core's simulation, ROM and check targets
  (pulling sources from `iadtm_ip/units/consoles/nes` via `IADTM_CONSOLE_DIR`)
  and `nes_ci`, which runs Quartus map, fit, asm and sta on the EP4CE6 project

## Quick start

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t/nes
make nes_hello        # build the bundled hello-world ROM
make nes_sim NES_ROM=/path/to/rom.nes
make nes_ci NES_ROM=/path/to/rom.nes   # ROM validation + EP4CE6 Quartus compile
```

Run `make help` for a target list. It also lists Quartus and Verilator
targets that this Makefile does not define (`quartus_all`, `quartus_smoke`,
`synth`, `synth_check`, `fit`, `asm`, `sta`, `bit`, `sim`, `quartus_sim` and
the `verilator_*` targets); `make` reports "No rule to make target" for each.
