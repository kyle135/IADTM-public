# axim_uart

**Unit path:** `iadtm_ip/units/axim/axim_uart`

## Overview

AXI4 Memory-Mapped to UART bridge. A full UART implementation broken into sub-modules:
top-level register file, transmitter, receiver, parallel-to-serial and serial-to-parallel
converters, and a baud-rate timing generator.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_uart.sv` | `axim_uart` | **Present** | Top-level; includes AXI4 slave + UART subsystem |
| `hdl/axim_uart_registers.sv` | `axim_uart_registers` | **Buggy** | Missing `module` keyword — starts with just the module name `axim_uart_registers`, causing a parse error |
| `hdl/axim_uart_transmitter.sv` | `axim_uart_transmitter` | **Present** | Implements UART TX state machine |
| `hdl/axim_uart_receiver.sv` | `axim_uart_receiver` | **Present** | Implements UART RX with oversampling |
| `hdl/axim_uart_parallel_to_serial.sv` | `axim_uart_parallel_to_serial` | **Present** | Converts parallel data to serial bitstream |
| `hdl/axim_uart_serial_to_parallel.sv` | `axim_uart_serial_to_parallel` | **Present** | Converts serial bitstream to parallel data |
| `hdl/axim_uart_timing_generator.sv` | `axim_uart_timing_generator` | **Present** | Generates baud-rate tick from system clock |

---

## Sub-Module Descriptions

### `axim_uart_timing_generator`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CLK_FREQ` | 100_000_000 | System clock frequency in Hz |

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System clock |
| `rstn` | input | Active-low reset |
| `baud_rate[15:0]` | input | Baud rate selection |
| `oversampling_mode` | input | `0`=16× oversampling, `1`=13× oversampling |
| Baud tick outputs | output | Clocking pulses for TX and RX |

### `axim_uart_transmitter` / `axim_uart_receiver`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CLK_FREQ` | 100_000_000 | System clock frequency |
| `D` | 8 | Data bus width |

Configurable: baud rate, oversampling mode, stop bit count, data bit count (5–8 bits).

### `axim_uart_parallel_to_serial`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 8 | Data width |

Ready/valid handshake on the parallel side; serial output bit.

### `axim_uart_serial_to_parallel`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 8 | Data width |
| `C` | `$clog2(D)` | Bit counter width |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`axim_uart_registers.sv`**: Missing `module` keyword. First line should be `module axim_uart_registers`. Also missing commas between parameter declarations.
- [ ] Audit `axim_uart.sv` top-level instantiation connections for correctness.
- [ ] Write testbench: verify UART TX produces correct start/data/parity/stop bits at configured baud rate; verify RX correctly decodes the same sequence.
- [ ] Test configurable data widths (5, 6, 7, 8 bits) and stop bit counts.
