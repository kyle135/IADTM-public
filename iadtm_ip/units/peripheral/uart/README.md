# peripheral/uart

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/uart`

Reusable protocol-level UART components (bus-protocol agnostic wrappers consume these files).

Current content:
- `hdl/uart_timing_generator.sv` — turns `baud_rate` (32 bits, bits per second) and
  `oversampling_mode` into the `tx_clk`/`rx_clk` oversample clocks (16 or 13 ticks per
  bit). A phase accumulator sets the rate, so the average baud rate is exact and every
  tick period is `CLK_FREQ / (oversample × baud)` rounded down or up: a frame is never
  more than one clock off. A new rate applies on the next clock. The tick rate tops out
  at one tick every two clocks, and `baud_rate` 0 stops the clocks.
- `hdl/uart_transmitter.sv` (5–8 data bits, 1 or 2 stop bits, optional even/odd parity via
  `parity_en` / `parity_odd`). After `transmit` the line stays high until the next `tx_clk`
  tick, then the start bit lasts exactly one bit period (16 or 13 ticks) like every other
  bit, so a frame begins up to one tick after the trigger.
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

Builds and runs the unit's four benches under Verilator:

- `hvl/uart_timing_generator_tb.sv` — five generators side by side (1, 20, 25, 50 and
  100 MHz) at ten baud rates from 1200 to 2^27, 16× and 13× (207 checks): every tick
  period rounds the ideal one, ten bits are within one clock of `10 × CLK_FREQ / baud`,
  rates above the limit give a tick every two clocks, `baud_rate` 0 stops the clocks,
  and `clk_en` marks every clock edge. 115200, 921600, 3000000 and 2^27 need more than
  16 bits; at 2^27 the 16× step is 2^32, which a 32-bit step would wrap to 0. The
  generator that `BUG-017` describes fails 90 checks, and the 16-bit one before
  `FEAT-037` fails 22.
- `hvl/uart_transmitter_tb.sv` — framing and payload of a transmitted frame, and the start
  bit timed at four phases of `transmit` against `tx_clk` in 16× and 13× mode (17 checks);
  the transmitter that started the start bit on the trigger fails the 8 timing checks
  (605 to 635 ns against 640 ns, 485 to 515 ns against 520 ns).
- `hvl/uart_receiver_tb.sv` — the receiver on a real `uart_timing_generator`, fed frames
  bit-banged at random phases against the oversample ticks (238 checks): no frame while
  the line is low from reset; every combination of 5–8 data bits, no/even/odd parity and
  1/2 stop bits at 16×; a 13× subset; framing and parity errors; a sub-half-bit glitch; a
  break (one framing-error frame, then recovery); back-to-back frames; a transmitter
  +2.5 % / −3.1 % off the receiver's rate; and loopback from `uart_transmitter`.
- `hvl/uart_serial_to_parallel_tb.sv` — byte assembly and the ready/valid handshake of
  `uart_serial_to_parallel`.

## Known Issues / TODO

- None open.
