# APB SDRAM

**Unit path:** `iadtm_ip/units/apb/apb_sdram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB-connected SDRAM controller: an APB register front-end wrapping the
`peripheral/sdram` HY57V641620 SDR SDRAM controller core. The RTL is complete with a
full register map and now has a synthesis-ready Makefile (`LIBRELANE_TOP := apb_sdram`,
pulling in the `peripheral/sdram` filelist) plus a unit-level APB smoke testbench.

## Verification

- HVL smoke test present: `hvl/apb_sdram_tb.sv`.
- Fast local sim: `cd iadtm_ip/units/apb/apb_sdram && make iverilog_all`.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_sdram ...`

## Known Issues / TODO

- Define the APB-visible register map and SDRAM-facing control contract.
- Add unit-level HVL coverage for APB transactions and CDC mode combinations.
