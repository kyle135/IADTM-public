# peripheral/uart

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/uart`

Reusable protocol-level UART components (bus-protocol agnostic wrappers consume these files).

Current content:
- `hdl/uart_timing_generator.sv` — turns `baud_rate` and `oversampling_mode` into the
  `tx_clk`/`rx_clk` oversample clocks (16 or 13 ticks per bit)
- `hdl/uart_transmitter.sv` (5–8 data bits, 1 or 2 stop bits, optional even/odd parity via
  `parity_en` / `parity_odd`)
- `hdl/uart_receiver.sv` — the matching receiver: 5–8 data bits, optional even/odd parity,
  framing- and parity-error flags. Runs entirely on `clk`, takes each rising edge of
  `rx_clk` as one tick, synchronises `RxD`, and samples every bit at its centre. A start
  edge needs the line high first, and a start bit that is high again half a bit later is
  rejected as a glitch. Only the first stop bit is checked, as in a 16550.
- `hdl/uart_parallel_to_serial.sv` (used by the transmitter), `hdl/uart_serial_to_parallel.sv`
- `hdl/uart_rx_simple.sv` — fixed-baud 8N1 receiver; `apb_uart` and `axim_uart` used it
  until `uart_receiver` worked and now use `uart_receiver`
- `inc/uart_filelist.mk`

`apb_uart` and `axim_uart` drive the transmitter and receiver from one timing generator,
so both directions share a baud rate and frame format.

## Verification

```bash
make verilator_all
```

Builds and runs the unit's three benches under Verilator:

- `hvl/uart_transmitter_tb.sv` — framing and payload of a transmitted frame (9 checks).
- `hvl/uart_receiver_tb.sv` — the receiver on a real `uart_timing_generator`, fed frames
  bit-banged at random phases against the oversample ticks (238 checks): no frame while
  the line is low from reset; every combination of 5–8 data bits, no/even/odd parity and
  1/2 stop bits at 16×; a 13× subset; framing and parity errors; a sub-half-bit glitch; a
  break (one framing-error frame, then recovery); back-to-back frames; a transmitter
  +2.5 % / −3.1 % off the receiver's rate; and loopback from `uart_transmitter`.
- `hvl/uart_serial_to_parallel_tb.sv` — byte assembly and the ready/valid handshake of
  `uart_serial_to_parallel`.

## Known Issues / TODO

- **Baud-rate accuracy (`BUG-017`).** `uart_timing_generator` truncates
  `CLK_FREQ / (oversample × baud)` to an integer and then rounds the tick period down to an
  even number of clocks, so the rate runs fast: at 25 MHz, 9600 baud is +0.47 %, but
  57600 is +4.3 % and 115200 is +13 %. Both directions inherit the error.
