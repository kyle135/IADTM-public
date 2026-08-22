# SMS — Digilent Basys 2 (XC3S250E) Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory is the Basys 2 / EP4CE6 board integration for the shared SMS
core in
[`iadtm_ip/units/consoles/sms`](../../../../iadtm_ip/units/consoles/sms/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
verification status.

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper around the shared `sms` core
- `syn/` — both synthesis flows for this target:
  - `fpga_top.qpf` / `fpga_top.qsf` / `fpga_top.sdc` — Quartus flow targeting
    the RZRD EP4CE6 board directly (top entity `sms`)
  - `basys2.prj` / `basys2.xst` — Xilinx ISE flow for `XC3S250E-4CPG132`
    (top entity `basys2_top`)
- `Makefile` — drives the shared core's simulation/ROM/checker targets
  (pulling sources from `iadtm_ip/units/consoles/sms` via `IADTM_CONSOLE_DIR`)
  plus both local synthesis flows
- `debug_ep4ce6_chain.tcl`, `runme.sh`, `usbblaster_select.c` — JTAG/OpenOCD
  board bring-up tooling

## Quick start

```bash
cd iadtm_fpga/xilinx/basys2_xc3s250e/sms
make verilator_sim_map                          # map-level smoke test
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
make verilator_check_all                         # full checker regression
```

Run `make help` for the full target list — it is unchanged from the shared
core's Make interface, just invoked from this board target.
