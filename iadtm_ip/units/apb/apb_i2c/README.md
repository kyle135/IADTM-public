# APB I2C

**Unit path:** `iadtm_ip/units/apb/apb_i2c`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB-attached I²C master peripheral: an APB register front-end wrapping the shared
`peripheral/i2c` `i2c_master` core. The RTL is complete (register map, FIFOs, SCL clock
divider) and buildable through its Makefile.

## Verification

- HVL smoke test present: `hvl/apb_i2c_tb.sv`.
- Fast local sim: `cd iadtm_ip/units/apb/apb_i2c && make iverilog_all`.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_i2c ...`

## Known Issues / TODO

- Document the APB register map and interrupt behavior.
- Expand beyond smoke coverage into protocol-level bus tests.
