# SMS — Board Directory Under the QMTECH EP4CGX150 Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory holds the board-level simulation flow for the shared SMS core in
[`iadtm_ip/units/consoles/sms`](../../../../../iadtm_ip/units/consoles/sms/README.md) —
see that README for the console implementation, design docs, ROM tooling, and
verification status.

It sits under the QMTECH EP4CGX150 tree, but there is no EP4CGX150 SMS wrapper: the
SMS runs on the ZedBoard (`iadtm_fpga/xilinx/zedboard_xc7z020/sms`, Hardware Verified
2026-12-16), the ZedBoard is the consoles' sign-off board, and a QMTECH build is not required.

## What lives here

- The Basys 2 wrapper (`basys2_top.sv`) and its ISE project files moved to
  [`xilinx/basys2_xc3s100e/sms`](../../../../xilinx/basys2_xc3s100e/sms/syn/README.md)
  on 2026-12-08.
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
