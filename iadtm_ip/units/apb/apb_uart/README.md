# apb_uart

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB wrapper for the generic UART protocol engine.

- Wrapper: `hdl/apb_uart.sv`
- Shared core: `iadtm_ip/units/peripheral/uart/hdl/*.sv` (`uart_timing_generator`,
  `uart_transmitter`, `uart_receiver`)
- Testbench: `hvl/apb_uart_tb.sv` (directed, self-checking)

TX and RX share one `uart_timing_generator`, so BAUD and CTRL apply to both
directions. Parity is not exposed: both directions run without a parity bit.

Register map:

| Offset | Register | Access | Fields |
| --- | --- | --- | --- |
| `0x00` | TXDATA | RW | `[7:0]` write: byte to transmit (ignored while TX is busy); read: last byte written |
| `0x04` | BAUD | RW | `[31:0]` baud rate in bits per second (reset 9600); each `PSTRB` bit writes its own byte |
| `0x08` | CTRL | RW | `[0]` oversampling (0 = 16x, 1 = 13x); `[1]` stop bits (0 = 1, 1 = 2; RX checks only the first); `[3:2]` data bits (`00` = 5 … `11` = 8, reset 8); `[9]` write 1 to clear RX overrun |
| `0x0C` | STATUS | R | `[0]` rx_valid; `[1]` clk_en (timing-generator tick); `[2]` rx_overrun; `[3]` tx_ready |
| `0x10` | RXDATA | R | `[7:0]` last received data bits, right-aligned; reading clears rx_valid |

A received frame whose stop bit is low is dropped. A frame that arrives while
rx_valid is still set overwrites RXDATA and sets rx_overrun.

`uart_timing_generator` keeps the average baud rate exact, with each bit within one
clock of `CLK_FREQ / BAUD`. The fastest rate is a tick every two clocks,
`CLK_FREQ / 32` at 16x or `CLK_FREQ / 26` at 13x; a higher BAUD runs at that rate.

## Verification

```bash
make verilator_all
```

`apb_uart_tb` checks register readback (BAUD above 65535, and byte writes to
BAUD), TX start, the SLVERR response, RX at BAUD 100000, with 7 data bits, at 13x,
with a framing error, and with an overrun, and the length of a TX data bit at BAUD
100000 (18 checks).
