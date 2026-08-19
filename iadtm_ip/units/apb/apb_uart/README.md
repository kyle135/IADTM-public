# apb_uart

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB wrapper for the generic UART protocol engine.

- Wrapper: `hdl/apb_uart.sv`
- Shared core: `iadtm_ip/units/peripheral/uart/hdl/*.sv`
- Testbench: `hvl/apb_uart_tb.sv`

Register map:
- `0x00` TXDATA (`[7:0]`)
- `0x04` BAUD (`[15:0]`)
- `0x08` CTRL (`[0]=oversampling_mode, [1]=stop_count, [3:2]=data_count, [8]=tx_start`)
- `0x0C` STATUS (`[0]=reserved, [1]=clk_en pulse indicator`)
