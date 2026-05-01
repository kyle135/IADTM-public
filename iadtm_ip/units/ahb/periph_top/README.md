# AHB — periph_top

**Unit path:** `iadtm_ip/units/ahb/periph_top`

## Overview

`periph_top` is an AHB-Lite slave that acts as a peripheral subsystem top-level.
It receives the CPU's AHB master port and decodes it to individual peripheral slave
registers within a 64 KB window (mapped at `0x1000_0000..0x1000_FFFF`).

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/periph_top.sv` | `periph_top` | **Complete** |

---

## Module: `periph_top`

### Address Map

| Offset range | Peripheral | Size |
|-------------|-----------|------|
| `0x0000..0x003F` | GPIO | 64 B |
| `0x0040..0x007F` | UART0 | 64 B |
| `0x0080..0x00BF` | Timer0 | 64 B |
| `0x00C0..0xFFFF` | Reserved | — |

### AHB Pipeline

- **Address phase:** `HSEL`, `HADDR`, `HWRITE`, `HTRANS` sampled and registered.
- **Data phase:** `HWDATA` valid; registered address/write used to commit.
- `HREADY = 1` always (single-cycle register access, no wait states).

### Ports (partial — see source for full list)

| Port | Direction | Description |
|------|-----------|-------------|
| `HCLK` | input | AHB clock |
| `HRESETn` | input | AHB reset (active-low) |
| `HSEL` | input | Slave select |
| `HADDR[31:0]` | input | Address bus |
| `HTRANS[1:0]` | input | Transfer type |
| `HWRITE` | input | Write enable |
| `HWDATA[31:0]` | input | Write data |
| `HRDATA[31:0]` | output | Read data |
| `HREADY` | output | Transfer ready (tied high) |
| `HRESP` | output | Error response |

---

## Verification

| File | Status |
|------|--------|
| `hvl/` | **No testbench** — no HVL directory found |

---

## Known Issues / TODO

- [ ] Add a directed AHB testbench: write/read each peripheral register; verify address decode boundaries; check reserved address behaviour.
- [ ] Verify `HTRANS` decode handles IDLE and BUSY correctly (no spurious writes).
