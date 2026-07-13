# APB I2C

**Unit path:** `iadtm_ip/units/apb/apb_i2c`

## Overview

APB-attached I²C master peripheral: an APB register front-end wrapping the shared
`peripheral/i2c` `i2c_master` core. The RTL is complete (register map, FIFOs, SCL clock
divider) and buildable through its Makefile; a dedicated testbench is still pending
(tracked by the `NO_HVL.md` marker).

## Verification

No HVL testbench directory is present yet.

## Known Issues / TODO

- Document the APB register map and interrupt behavior.
- Add HVL coverage after the programming model is finalized.
