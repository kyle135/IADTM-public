# AHB — periph_top

**Unit path:** `iadtm_ip/units/ahb/periph_top`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

`periph_top` is an AHB-Lite slave that acts as a peripheral subsystem top-level.
It receives the CPU's AHB master port and decodes it to individual peripheral slave
registers within a 64 KB window (mapped at `0x1000_0000..0x1000_FFFF`).

```mermaid
graph TD
    CPU["CPU\n(mips32_1x2)\np_AHB master"]
    PT["periph_top\n0x1000_0000 – 0x1000_FFFF"]
    GPIO["GPIO\n0x0000 – 0x003F\n(OUTPUT_DATA, OE, INPUT_STATUS)"]
    UART["UART0\n0x0040 – 0x007F\n(TX, RX, DIV, CTRL)"]
    TIMER["Timer0\n0x0080 – 0x00BF\n(LIMIT, CTRL, COUNT, auto-reload)"]
    IRQ["IRQ aggregator\n(uart0_irq | timer0_irq)\n→ cpu_irq[5:0]"]
    RSVD["Reserved\n0x00C0 – 0xFFFF"]

    CPU -->|"HSEL · HADDR · HTRANS\nHWRITE · HWDATA"| PT
    PT -->|"HRDATA · HREADY · HRESP"| CPU
    PT --> GPIO
    PT --> UART
    PT --> TIMER
    PT --> RSVD
    GPIO -->|"gpio_irq"| IRQ
    UART -->|"uart0_irq"| IRQ
    TIMER -->|"timer0_irq"| IRQ
    IRQ -->|"cpu_irq[5:0]"| CPU

    style PT    fill:#ffd,stroke:#aa8800
    style IRQ   fill:#fee,stroke:#cc4444
    style CPU   fill:#e0f0ff,stroke:#336699
```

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
| `hvl/periph_top_tb.sv` | **Directed, self-checking** — reset, GPIO, UART, timer, and IDLE/NONSEQ transfer coverage |

---

## Known Issues / TODO

- Extend the directed regression with `HTRANS=BUSY` and reserved/boundary-address cases.
