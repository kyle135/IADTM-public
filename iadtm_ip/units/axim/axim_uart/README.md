# axim_uart

**Unit path:** `iadtm_ip/units/axim/axim_uart`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4 Memory-Mapped slave register file + UART (TX/RX) composition. `axim_uart.sv` is the
only HDL module in this unit; it directly instantiates shared `peripheral/uart` sub-IP
(`uart_timing_generator`, `uart_transmitter`, `uart_receiver`) rather than unit-local
`axim_uart_*` sub-modules (those described in earlier revisions of this README never
existed in `hdl/` and have been removed from this document).

**2026-10-07 rework:** the AXI4 slave register logic did not exist at all — the AW/W/B
and AR/R channel ports were declared but completely undriven, so any real AXI master
connected to this unit would hang forever. `axim_uart.sv` now implements a complete,
working AXI4 single-beat register-slave FSM (see register map below).

**2026-10-24 rework (BUG-011):** RX used `uart_rx_simple` at a fixed 9600 baud 8N1,
because the shared `uart_receiver` never exposed its byte. `uart_receiver` is now
redesigned and RX uses it on the same timing generator as TX, so `BAUD` and `CTRL`
configure both directions.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_uart.sv` | `axim_uart` | **Present, reworked** | Top-level AXI4 slave register file + TX/RX composition |
| `hdl/axim_uart_registers.sv` | n/a | **Unused, broken** | Uninstantiated copy-paste of an unrelated ADC/DAC register block (wrong port directions, undeclared signals); excluded from the build filelist. Left untouched — already tracked as a known issue in [iadtm_asic/README.md](../../../../iadtm_asic/README.md). Do not use as a reference. |

---

## Register Map (AXI4, single-beat only)

`AWLEN`/`ARLEN` must be `0`: the slave takes one W beat per AW, so a burst write leaves the master waiting on `WREADY` for its second beat, and a burst read returns one beat with `RLAST`. `WREADY` rises only after the address is taken. Addresses
outside the map below decode as `SLVERR` with no register side effect.

| Offset | Name | Access | Description |
|--------|------|--------|-------------|
| `0x00` | `TXDATA` | RW | Byte to transmit. Writing (with `r_tx_busy`==0) latches the byte and triggers a transmission. Reads return the last byte written. |
| `0x04` | `BAUD` | RW | Baud rate, bits `[31:0]` (bps), for TX and RX. Each `WSTRB` bit writes its own byte. |
| `0x08` | `CTRL` | RW | `[0]` oversampling_mode (0=16×, 1=13×); `[1]` stop_count (0=1 stop bit, 1=2 stop bits; RX checks only the first); `[3:2]` data_count (`00`=5 … `11`=8 data bits); `[4]` parity_en (1 = a parity bit follows the data bits); `[5]` parity_odd (0 = even, 1 = odd); `[9]` write 1 to clear RX overrun (self-clearing, no stored value). All fields apply to TX and RX. |
| `0x0C` | `STATUS` | R | `[0]` rx_valid; `[1]` clk_en (timing-generator tick strobe); `[2]` rx_overrun; `[3]` tx_ready (`~tx_busy`) |
| `0x10` | `RXDATA` | R | Last received data bits, right-aligned (bits above `data_count` read 0). Reading clears `rx_valid`. |

---

## Behavior

- **TX:** driven by `uart_timing_generator` + `uart_transmitter` (shared `peripheral/uart`
  IP); baud rate, oversampling, stop-bit count, data-bit count (5–8 bits), and parity
  (none, even, or odd) are all configurable via `BAUD`/`CTRL`. Parity is computed over the
  data bits actually sent.
- **RX:** driven by `uart_receiver` on the same timing generator, configured by the same
  `BAUD`/`CTRL` fields. There are no RX error status bits, so a frame with a low stop bit
  or a parity mismatch is dropped and never reaches `RXDATA`.
- `uart_timing_generator` keeps the average baud rate exact, with each bit within one
  clock of `CLK_FREQ / BAUD`. The fastest rate is a tick every two clocks,
  `CLK_FREQ / 32` at 16× or `CLK_FREQ / 26` at 13×; a higher `BAUD` runs at that rate.
- Back-to-back RX bytes without an intervening `RXDATA` read set `STATUS.rx_overrun`
  (cleared via `CTRL[9]`); the newer byte overwrites the stale one in `RXDATA`.

---

## Verification

`hvl/axim_uart_tb.sv` drives the DUT exclusively through its AXI4 slave port (as a real
AXI master would), using local single-beat `axi_write`/`axi_read` helper tasks. Covers:
reset defaults, `BAUD` write-readback (a rate above 65535, and byte writes), `CTRL`
write-readback (including the parity bits), a TXDATA-triggered transmission, RX capture and read-clears-valid, RX overrun set/clear, and
`SLVERR` on an out-of-range address.

RX is checked in every combination of 5–8 data bits and no/even/odd parity at 16×, plus
two frames at 13×, and frames with a low stop bit or wrong parity must be dropped.

TX framing is checked bit by bit: a monitor on `TxD` samples every bit at mid-bit and
checks start, data (LSB first), parity, stop bit(s), and the frame length (from the
transmitter's busy falling edge) for every combination of 5–8 data bits, 1 or 2 stop bits,
and no/even/odd parity (24 frames), plus two frames in the 13× oversampling mode.

The TX and RX tests run at `BAUD` 160000 (100 clocks per bit at the bench's nominal
16 MHz), a rate a 16-bit `BAUD` could not hold.

Run `make verilator_all` in this directory (202 checks). The
shared `peripheral/uart` benches check the bare transmitter and receiver separately.

---

## Known Issues / TODO

- Single-beat transfers only (see the register map); there is no protection against a burst.
- `RDATA` is captured when `RVALID` rises (2026-12-07: before that it was reloaded every clock and could change while the master stalled `RREADY`). A byte received between that capture and the `RXDATA` handshake is cleared with the old one unread.

- The banked/DLAB 16550-style register map sketched in `inc/axim_uart_registers.vh` /
  `hvl/axim_uart.rdl` was never wired up and was deliberately not adopted — this unit
  instead mirrors the simpler flat register map used by the sibling `apb_uart` unit.
- `hvl/c_model/uart.c` is a placeholder that stops any build linking it with `#error`; the
  Verilator flow leaves it out.
- `axim_uart_registers.sv` remains unused/broken and untouched (see HDL Files table).
