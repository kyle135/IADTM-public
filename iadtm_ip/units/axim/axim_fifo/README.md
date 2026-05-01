# axim_fifo

**Unit path:** `iadtm_ip/units/axim/axim_fifo`

## Overview

AXI4 Memory-Mapped to FIFO interface. Bridges an AXI4 master to a generic FIFO,
translating AXI4 write and read transactions into FIFO push/pop operations.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_to_fifo.sv` | `axim_to_fifo` | **Present** (completeness uncertain) |

---

## Module: `axim_to_fifo`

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
| `AXD` | 64 | Data bus width |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |

### Interface

- AXI4 master-facing channels: AW, W, B (write path), AR, R (read path)
- FIFO-facing signals: write enable, read enable, data in/out, full/empty status

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit module body for completeness — verify both write and read paths are implemented.
- [ ] Write testbench with a FIFO model: verify AXI writes push to FIFO; AXI reads pop from FIFO; full/empty back-pressure is handled.
- [ ] Verify burst handling (INCR burst type vs. single transfers).
