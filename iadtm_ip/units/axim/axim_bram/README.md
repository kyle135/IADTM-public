# axim_bram

**Unit path:** `iadtm_ip/units/axim/axim_bram`

## Overview

AXI4-Lite Memory-Mapped to BRAM interface. Bridges an AXI4-Lite master to a synchronous
block RAM, handling the write address, write data, write response, read address, and read
data channels.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_bram.sv` | `axim_bram` | **Present** (completeness uncertain — full body not audited) |

---

## Module: `axim_bram`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI` | 1 | AXI ID width |
| `AXA` | 32 | Address bus width |
| `AXL` | 8 | Burst length width |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width |
| `AXC` | 3 | Cache flags width |
| `AXD` | — | Data bus width |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |
| `BRAM_DEPTH` | — | Number of BRAM elements |

### Interface

AXI4-Lite write path (AW, W, B channels) and read path (AR, R channel) plus BRAM
port signals (address, data in/out, write enable, read enable, clock).

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit the full module body to confirm write/read state machines are complete.
- [ ] Write a testbench with a BRAM model: verify write-then-read round-trips, byte strobes, out-of-bounds address handling.
- [ ] Confirm `BRAM_DEPTH` has a default value set in the parameter list.
