# EP4CE6 SMS Synthesis Notes

This directory contains Quartus project collateral for the staged Sega Master
System bring-up target.

## Current Top-Level

- `TOP_LEVEL_ENTITY` is set to `sms` (`fpga_top.qsf`)
- The top module and the SMS RTL live in `iadtm_ip/units/consoles/sms/hdl`

## Included RTL (initial)

- SMS RTL (`iadtm_ip/units/consoles/sms/hdl`), including `sms_cpu_map.sv`
- Reused IP:
  - Z80 core blocks from `iadtm_ip/units/cpu/zil_z80/hdl`
  - VGA timing counters from `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`

## Build Entry

From `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms`:

```bash
make bit
```

## First Simulation Target

A focused decode testbench is available in:

- `iadtm_ip/units/consoles/sms/hvl/sms_cpu_map_tb.sv`

Run with:

```bash
make verilator_sim_map
```
