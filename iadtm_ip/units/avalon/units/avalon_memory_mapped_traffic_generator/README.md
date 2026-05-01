# Avalon Memory-Mapped Traffic Generator

**Unit path:** `iadtm_ip/units/avalon/units/avalon_memory_mapped_traffic_generator`

## Overview

A configurable traffic generator for the Avalon Memory-Mapped (Avalon-MM) protocol,
intended for stress-testing Avalon-MM slaves and memory controllers (particularly DDR
controllers with a burst limit of 128).

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/avalon_memory_mapped_traffic_generator.sv` | `avalon_memory_mapped_traffic_generator` | **Present** (completeness uncertain) |

---

## Module: `avalon_memory_mapped_traffic_generator`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `dataWidth` | 512 | Data bus width in bits |
| `addressWidth` | 32 | Address bus width in bits |
| `maxBurstCount` | 128 | Maximum burst length (matches DDR controller limit) |

| Port group | Description |
|-----------|-------------|
| `clock_10ns` | Statistics clock |
| `cfg_enable`, `cfg_transaction[2:0]`, `cfg_burst_count[7:0]` | Runtime configuration |
| Avalon-MM master ports | Address, data, control, burst, and response signals |

---

## Verification

No testbench found in the directory.

---

## Known Issues / TODO

- [ ] Audit `hdl/avalon_memory_mapped_traffic_generator.sv` for completeness — verify the full port list and all state machine states are implemented.
- [ ] Write a testbench with a simple Avalon-MM slave model to verify generated transactions.
- [ ] Document supported `cfg_transaction` encoding values.
