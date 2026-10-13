# peripheral/uart

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/uart`

Reusable protocol-level UART components (bus-protocol agnostic wrappers consume these files).

Current content:
- `hdl/uart_parallel_to_serial.sv`
- `hdl/uart_serial_to_parallel.sv`
- `hdl/uart_timing_generator.sv`
- `hdl/uart_transmitter.sv` (5–8 data bits, 1 or 2 stop bits, optional even/odd parity via
  `parity_en` / `parity_odd`)
- `hdl/uart_receiver.sv`
- `inc/uart_filelist.mk`

## Known Issues / TODO

- **`uart_receiver` sample enables.** `rx_clk_r` is clocked by `rx_clk` and holds 1 after the
  first edge, so `clk_positive_edge_detect`, and with it `enable_rx`, is never asserted again.
  Until `37f72ad5` the register was loaded from `rx_clk` itself, which Vivado rejects; it now
  loads the constant it always sampled, so behaviour is unchanged. The receive sampling needs a
  redesign.
