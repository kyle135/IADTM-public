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
  Only `HTRANS[1] = 1` (NONSEQ/SEQ) with `HSEL = 1` is a transfer; IDLE and BUSY
  cycles are ignored (no write commit, no read side effect, `HRDATA = 0`).
- **Data phase:** `HWDATA` valid; registered address/write used to commit.
- `HREADY` stays high for writes and for ignored cycles. A read inserts one wait
  state (`HREADY = 0` for one cycle); the master holds the transfer until `HREADY`
  returns high, then samples `HRDATA`. The address phase is taken only while `HREADY` is
  high and held through the wait state, so the next master's address, or none, may be on
  the bus by then.
- `HADDR[31:16]` is not decoded; the window is selected by `HSEL`.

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
| `HREADY` | output | Transfer ready (low for one cycle on each selected read) |
| `HRESP` | output | Error response |

---

## Verification

| File | Status |
|------|--------|
| `hvl/periph_top_tb.sv` | **Directed, self-checking** — reset, GPIO, UART, timer, SEQ/BUSY/IDLE/deselected transfers, reserved-window and block-boundary addresses |

| Test | Coverage |
|------|----------|
| T1–T6 | Reset, GPIO write/read-back and `GPIO_DATA_IN`, `UART_DIV`, timer interrupt, timer disable and frozen count |
| T7 | SEQ transfers are accepted like NONSEQ (write and read) |
| T8 | BUSY, IDLE, and `HSEL = 0` writes to every register change nothing; a NONSEQ write right after is accepted |
| T9 | BUSY, IDLE, and `HSEL = 0` reads return 0 with no wait state and do not consume a received UART byte |
| T10 | Reserved window (`0x00C0`–`0xFFFC`): writes ignored, reads return 0 |
| T11 | Unmapped words and block edges (`0x003C`/`0x0040`, `0x007C`/`0x0080`, `0x00BC`/`0x00C0`) do not alias; `GPIO_DATA_IN` is read-only |
| T12 | `HADDR[31:16]` ignored, so full `0x1000_xxxx` addresses reach the same registers |
| T13 | The master drops the address during a read's wait state, as `ahb_arbiter` does; the read data and the UART receive flag are still right |

Run with `make verilator_all` from this directory; a pass ends with `[TEST] PASSED`.

---

## Known Issues / TODO

No known functional issues.
