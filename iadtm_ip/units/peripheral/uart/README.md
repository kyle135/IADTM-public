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
