# Avalon Memory-Mapped

**Unit path:** `iadtm_ip/units/avalon/units/avalon_memory_mapped`

## Overview

Avalon Memory-Mapped (Avalon-MM) interface unit. The directory structure for this unit
exists but no HDL source files were found — this appears to be a placeholder for a future
Avalon-MM master or slave implementation.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/` | — | **No HDL files found** |

---

## Intended Design

An Avalon Memory-Mapped interface module (master or slave) for use with Intel/Altera
Avalon-based SoC components. Expected interface signals:

| Signal | Direction | Description |
|--------|-----------|-------------|
| `clk` | input | Clock |
| `reset` | input | Reset |
| `address[A-1:0]` | master→slave | Address |
| `read` | master→slave | Read request |
| `write` | master→slave | Write request |
| `writedata[D-1:0]` | master→slave | Write data |
| `readdata[D-1:0]` | slave→master | Read data |
| `readdatavalid` | slave→master | Read data valid |
| `waitrequest` | slave→master | Back-pressure |

---

## Verification

No testbench exists.

---

## Known Issues / TODO

- [ ] Create HDL source file(s) for the Avalon-MM module.
- [ ] Clarify whether this should be a master, slave, or both.
- [ ] Write testbench after HDL is implemented.
