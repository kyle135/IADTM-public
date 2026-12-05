# SMS — Board Directory Under the QMTECH EP4CGX150 Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory holds the board-level simulation flow and an RZRD EP4CE6
Quartus project for the shared SMS core in
[`iadtm_ip/units/consoles/sms`](../../../../../iadtm_ip/units/consoles/sms/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
verification status.

It sits under the QMTECH EP4CGX150 tree (moved from the retired Cmod A7 tree on
2026-12-05), but there is no EP4CGX150 SMS wrapper yet: the Quartus project in
`syn/` still targets the RZRD EP4CE6. The EP4CE6 project last completed `make bit`
on 2026-07-04, before the Z80 rework of 2026-11-07 (`HW-008`). The SMS runs on
the [ML505](../../../../xilinx/ml505_xc5vlx50t/sms/README.md).

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper for the Basys 2 XC3S250E
- `syn/`:
  - `fpga_top.qpf` / `fpga_top.qsf` / `fpga_top.sdc` — Quartus project for
    the RZRD EP4CE6 board (top entity `sms`)
  - `basys2.prj` / `basys2.xst` — ISE project files for `XC3S250E-4CPG132`
    (top entity `basys2_top`). No target in this Makefile runs them. The
    2026-10-31 XC3S250E result was built outside the tree (`VER-003`), and
    the Basys 2 installed is an XC3S100E, which the SMS overfills.
- `Makefile` — drives the shared core's simulation/ROM/checker targets
  (pulling sources from `iadtm_ip/units/consoles/sms` via `IADTM_CONSOLE_DIR`)
  plus the EP4CE6 Quartus flow (`make bit`)
- `debug_ep4ce6_chain.tcl`, `runme.sh`, `usbblaster_select.c` — JTAG/OpenOCD
  board bring-up tooling

## Quick start

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms
make verilator_sim_map                          # map-level smoke test
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
make verilator_check_all                         # full checker regression
```

Run `make help` for the full target list.
