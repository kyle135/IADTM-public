# TG16 — Digilent Cmod A7-35T Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory is the Cmod A7-35T board integration for the shared TG16 core in
[`iadtm_ip/units/consoles/tg16`](../../../../iadtm_ip/units/consoles/tg16/README.md) —
see that README for the console implementation, verification gates, and open
items.

## What lives here

- `hdl/cmod_a7_top.sv` — pin-level top wrapper (`cmod_a7_top`) that maps the
  12 MHz clock, reset button, two external CKEY switches, two LEDs and the
  8-bit VGA Pmod on JA onto the shared `tg16` core

The constraints (`cmod_a7.xdc`), the Vivado scripts (`tcl/`) and the
`Makefile` are in the parent directory. Build output goes to `build/` here.

## Build

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t
make tool-check
make TARGET=tg16 bit
```

The bitstream is written to `tg16/build/cmod_a7.bit`.

No result of this build is recorded: there are no fit, utilization or timing
numbers for it, and it has not been run on a board (`HW-025`). See the
[console status](../../../../iadtm_ip/units/consoles/CATEGORY.md#console-status).
