# EP4CE6 SMS Synthesis Notes

This directory contains Quartus project collateral for the staged Sega Master
System bring-up target.

## Current Top-Level

- `TOP_LEVEL_ENTITY` is set to `sms_fpga_top`
- Top module source lives at `../hdl/sms_fpga_top.sv`

## Included RTL (initial)

- SMS target RTL:
  - `../hdl/sms_fpga_top.sv`
  - `../hdl/sms_cpu_map.sv`
- Reused IP:
  - Z80 core blocks from `iadtm_ip/units/cpu/zil_z80/hdl`
  - VGA timing counters from `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`

## Build Entry

From `iadtm_fpga/altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms`:

```bash
make bit
```

## First Simulation Target

A focused decode testbench is available in:

- `../hvl/sms_cpu_map_tb.sv`

Run with:

```bash
make verilator_sim_map
```
