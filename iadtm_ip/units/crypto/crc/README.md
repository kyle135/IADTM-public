# CRC

**Unit path:** `iadtm_ip/units/crypto/units/crc`

## Overview

Cyclic Redundancy Check (CRC) computation unit. The HDL file `crc.sv` is present but
appears to be empty or contains no meaningful content — this is a placeholder.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/crc.sv` | — | **Empty** |

---

## Intended Design

A parameterised CRC generator/checker supporting common polynomials (CRC-8, CRC-16,
CRC-32, etc.). Expected interface:

| Parameter | Description |
|-----------|-------------|
| `N` | Data bus width |
| `POLY[N:0]` | CRC polynomial |
| `INIT[N:0]` | Initial CRC value |
| `REF_IN` | Reflect input bits |
| `REF_OUT` | Reflect output bits |
| `XOROUT[N:0]` | Final XOR value |

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | Clock |
| `rstn` | input | Reset |
| `data_in[N-1:0]` | input | Input data stream |
| `data_valid` | input | Input data valid |
| `crc_out[N:0]` | output | Computed CRC |
| `crc_valid` | output | CRC output valid |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`crc.sv`**: File is empty. Implement CRC computation (serial or parallel).
- [ ] Decide on supported polynomials and interface style (byte-serial vs. parallel).
- [ ] Write testbench using known-good CRC test vectors (e.g., CRC-32 of `"123456789"` = `0xCBF43926`).
