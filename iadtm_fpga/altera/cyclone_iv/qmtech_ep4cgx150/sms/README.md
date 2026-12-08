# SMS — Board Directory Under the QMTECH EP4CGX150 Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory holds the board-level simulation flow for the shared SMS core in
[`iadtm_ip/units/consoles/sms`](../../../../../iadtm_ip/units/consoles/sms/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
verification status.

It sits under the QMTECH EP4CGX150 tree, but there is no EP4CGX150 SMS wrapper
yet: the SMS's console boards are to be the QMTECH EP4CGX150 and the ZedBoard
(`HW-035`).

## What lives here

- `hdl/basys2_top.sv` — pin-level top wrapper for the Basys 2 XC3S250E
- `syn/`:
  - `basys2.prj` / `basys2.xst` — ISE project files for `XC3S250E-4CPG132`
    (top entity `basys2_top`). No target in this Makefile runs them. The
    2026-10-31 XC3S250E result was built outside the tree (`VER-003`), and
    the Basys 2 installed is an XC3S100E, which the SMS overfills.
- `Makefile` — drives the shared core's simulation/ROM/checker targets
  (pulling sources from `iadtm_ip/units/consoles/sms` via `IADTM_CONSOLE_DIR`);
  `make` alone prints the target list
- `iadtm_fpga/inc/usbblaster_select.c` (moved there 2026-12-08) — source of
  `libusbblaster_select.so`, which `iadtm_fpga/inc/openocd-usb-path` builds on first use
  and loads to pick a USB-Blaster by USB path

## Quick start

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms
make verilator_sim_map                          # map-level smoke test
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
make verilator_check_all                         # full checker regression
```

Run `make help` for the full target list.
