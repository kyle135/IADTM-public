# APB SDRAM

**Unit path:** `iadtm_ip/units/apb/apb_sdram`

## Overview

APB-connected SDRAM controller: an APB register front-end wrapping the
`peripheral/sdram` HY57V641620 SDR SDRAM controller core. The RTL is complete with a
full register map and now has a synthesis-ready Makefile (`ORFS_TOP := apb_sdram`,
pulling in the `peripheral/sdram` filelist); a testbench is still pending (`NO_HVL.md`).

## Verification

No HVL testbench directory is present yet.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_sdram ...`

## Known Issues / TODO

- Define the APB-visible register map and SDRAM-facing control contract.
- Add unit-level HVL coverage for APB transactions and CDC mode combinations.