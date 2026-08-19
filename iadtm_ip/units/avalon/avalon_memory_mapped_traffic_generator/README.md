# Avalon Memory-Mapped Traffic Generator

**Unit path:** `iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A configurable traffic generator for the Avalon Memory-Mapped (Avalon-MM) protocol,
intended for stress-testing Avalon-MM slaves and memory controllers (particularly DDR
controllers with a burst limit of 128).

**Maturity:** **Behavioral**. Transaction-generation RTL and a directed
testbench are present, but the performance counter currently ties its count and
average outputs to zero.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/avalon_memory_mapped_traffic_generator.sv` | `avalon_memory_mapped_traffic_generator` | Behavioral transaction generator |
| `hdl/performance_counter.sv` | `performance_counter` | Stubbed outputs |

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

A directed testbench is present at
`hvl/avalon_memory_mapped_traffic_generator_tb.sv`. Its current result was
not re-run during the repository repair.

---

## Known Issues / TODO

- Implement the performance counter instead of tying both outputs to zero.
- Re-run and document the directed testbench result.
- Audit all transaction modes and back-pressure behavior.
- Document supported `cfg_transaction` encoding values.
