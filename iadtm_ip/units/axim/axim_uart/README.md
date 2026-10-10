# axim_uart

**Unit path:** `iadtm_ip/units/axim/axim_uart`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4 Memory-Mapped slave register file + UART (TX/RX) composition. `axim_uart.sv` is the
only HDL module in this unit; it directly instantiates shared `peripheral/uart` sub-IP
(`uart_timing_generator`, `uart_transmitter`, `uart_rx_simple`) rather than unit-local
`axim_uart_*` sub-modules (those described in earlier revisions of this README never
existed in `hdl/` and have been removed from this document).

**2026-10-07 rework:** the AXI4 slave register logic did not exist at all — the AW/W/B
and AR/R channel ports were declared but completely undriven, so any real AXI master
connected to this unit would hang forever. `axim_uart.sv` now implements a complete,
working AXI4 single-beat register-slave FSM (see register map below). The RX path also
previously used the (non-functional — never exposes a parallel data output) shared
`uart_receiver` module; it has been replaced with `uart_rx_simple` (fixed 9600 baud 8N1),
the same workaround already proven by the sibling `apb_uart` unit.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_uart.sv` | `axim_uart` | **Present, reworked** | Top-level AXI4 slave register file + TX/RX composition |
| `hdl/axim_uart_registers.sv` | n/a | **Unused, broken** | Uninstantiated copy-paste of an unrelated ADC/DAC register block (wrong port directions, undeclared signals); excluded from the build filelist. Left untouched — already tracked as a known issue in [iadtm_asic/README.md](../../../../iadtm_asic/README.md). Do not use as a reference. |

---

## Register Map (AXI4, single-beat only)

`AWLEN`/`ARLEN` must be `0` (single beat); `AW` is assumed to arrive before `W`. Addresses
outside the map below decode as `SLVERR` with no register side effect.

| Offset | Name | Access | Description |
|--------|------|--------|-------------|
| `0x00` | `TXDATA` | RW | Byte to transmit. Writing (with `r_tx_busy`==0) latches the byte and triggers a transmission. Reads return the last byte written. |
| `0x04` | `BAUD` | RW | TX baud rate, bits `[15:0]` (bps). **TX only** — RX is fixed at 9600 bps regardless of this register. |
| `0x08` | `CTRL` | RW | `[0]` oversampling_mode (TX only, 0=16×, 1=13×); `[1]` stop_count (TX only, 0=1 stop bit, 1=2 stop bits); `[3:2]` data_count (TX only, `00`=5 … `11`=8 data bits); `[4]` parity_en (TX only, 1 = send a parity bit after the data bits); `[5]` parity_odd (TX only, 0 = even, 1 = odd); `[9]` write 1 to clear RX overrun (self-clearing, no stored value) |
| `0x0C` | `STATUS` | R | `[0]` rx_valid; `[1]` clk_en (UART timing generator enabled); `[2]` rx_overrun; `[3]` tx_ready (`~tx_busy`) |
| `0x10` | `RXDATA` | R | Last received byte. Reading clears `rx_valid`. |

---

## Behavior

- **TX:** driven by `uart_timing_generator` + `uart_transmitter` (shared `peripheral/uart`
  IP); baud rate, oversampling, stop-bit count, data-bit count (5–8 bits), and parity
  (none, even, or odd) are all configurable via `BAUD`/`CTRL`. Parity is computed over the
  data bits actually sent. TX is fully configurable but RX is not, so a TX-to-RX loopback
  only works in the 8N1 format.
- **RX:** driven by `uart_rx_simple` (shared `peripheral/uart` IP) — **fixed 9600 baud,
  8N1 only**. This is a deliberate, documented limitation (see `axim_uart.sv`'s header
  comment): `uart_receiver`, the configurable RX sub-IP, never exposes its assembled byte
  and cannot source a real `RXDATA` register.
- Back-to-back RX bytes without an intervening `RXDATA` read set `STATUS.rx_overrun`
  (cleared via `CTRL[9]`); the newer byte overwrites the stale one in `RXDATA`.

---

## Verification

`hvl/axim_uart_tb.sv` drives the DUT exclusively through its AXI4 slave port (as a real
AXI master would), using local single-beat `axi_write`/`axi_read` helper tasks. Covers:
reset defaults, `BAUD`/`CTRL` write-readback (including the parity bits), a
TXDATA-triggered transmission, RX capture and read-clears-valid, RX overrun set/clear, and
`SLVERR` on an out-of-range address.

TX framing is checked bit by bit: a monitor on `TxD` samples every bit at mid-bit and
checks start, data (LSB first), parity, stop bit(s), and the frame length (from the
transmitter's busy falling edge) for every combination of 5–8 data bits, 1 or 2 stop bits,
and no/even/odd parity (24 frames), plus two frames in the 13× oversampling mode.

Run `make iverilog_all` in this directory (169 checks). The shared
`peripheral/uart/hvl/uart_transmitter_tb.sv` checks the bare transmitter separately.

---

## Known Issues / TODO

- RX is fixed at 9600 baud / 8N1 only; full 16550-style compatibility (variable RX baud,
  parity, 5–7 data bits) is out of scope for this unit as currently implemented. The
  banked/DLAB register map sketched in `inc/axim_uart_registers.vh` / `hvl/axim_uart.rdl`
  was never wired up and was deliberately not adopted — this unit instead mirrors the
  simpler, already-proven flat register map used by the sibling `apb_uart` unit.
- `axim_uart_registers.sv` remains unused/broken and untouched (see HDL Files table).
