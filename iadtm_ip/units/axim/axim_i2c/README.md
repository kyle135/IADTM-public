# axim_i2c

**Unit path:** `iadtm_ip/units/axim/axim_i2c`

## Overview

AXI4-Lite to I²C master bridge. Translates AXI4-Lite register writes/reads into I²C
SCL/SDA transactions. The HDL file is present; completeness of the I²C state machine
has not been fully audited.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_i2_c_master.sv` | `axim_i2_c_master` | **Present** (completeness uncertain) |

---

## Module: `axim_i2_c_master`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | AXI address width |
| `D` | 32 | AXI data width |
| `R` | 3 | AXI response width |
| `I2C_ADDR` | `0x00` | 7-bit I²C device address |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `scl` | output | I²C serial clock |
| `sda` | inout | I²C serial data (bidirectional) |
| AXI4-Lite slave | — | AW, W, B, AR, R channels |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit module body: verify START/STOP condition generation, data bit clocking, ACK/NACK handling, 7-bit addressing.
- [ ] Note: module name `axim_i2_c_master` has an unusual underscoring — confirm this is intentional.
- [ ] Write testbench with an I²C slave model: verify write transaction, read transaction, NACK handling, clock stretching.
- [ ] `sda` is an `inout` — testbench must use `wand` or tri-state resolution correctly.
