# axim_fifo

**Unit path:** `iadtm_ip/units/axim/axim_fifo`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Read-only AXI4 Memory-Mapped master that moves a requested memory burst into a generic
FIFO. Control inputs provide the start address and burst length; the module drives the
AXI AR/R channels and writes each accepted read beat to the FIFO.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_fifo.sv` | `axim_fifo` | **Implemented** |

---

## Module: `axim_fifo`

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

- Control: `m_axim_read_addr`, `m_axim_read_length`, `m_axim_read_start`, `busy`, and `done`
- AXI4 master-facing channels: AR and R only
- FIFO-facing signals: `fifo_wena`, `fifo_wdata`, and `fifo_full`

---

## Verification

`hvl/axim_fifo_tb.sv` is a directed, self-checking regression. It connects an AXI BRAM
slave and behavioral FIFO, verifies reset behavior, issues an incrementing read burst,
and compares all FIFO data against the initialized memory image.

---

## Known Issues / TODO

No unit-specific open item is recorded. The module is intentionally a read-to-FIFO data
mover; it does not implement AXI write channels.
