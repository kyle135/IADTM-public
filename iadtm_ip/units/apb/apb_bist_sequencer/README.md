# apb_bist_sequencer

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Free-running APB bus master that runs a fixed built-in self-test program against
an `apb_uart` x2 + `apb_i2c` peripheral cluster, for boards with no CPU core. It
was the ML505's bus master for that board's Gates 1-2; the ML505 now uses its CPU
instead, and nothing in the repository instantiates this unit. It has never run on
hardware.

- Core: `hdl/apb_bist_sequencer.sv`

## Test program

1. UART0 loopback (write `TEST_BYTE` to TXDATA, poll STATUS.rx_valid, read
   RXDATA back, compare). Needs a TXD->RXD loopback jumper on the board.
2. UART1 loopback (same, second `apb_uart` slot).
3. I2C EEPROM: write `TEST_BYTE` to `EEPROM_MEM_ADDR`, wait the EEPROM's
   internal write time, read it back with a repeated-start read, compare.

Results latch in `o_uartN_pass/fail` and `o_i2c_pass/fail` (sticky until
reset) and `o_done` goes high once the program finishes.

## Known Issues / TODO

`hvl/apb_bist_sequencer_tb.sv` runs the sequencer against a behavioural UART and I2C responder and checks runs R1 to R4 (`make verilator_all`, passes in Verilator 5.48). It found that `S_TXN_ACCESS` sampled PREADY in the setup cycle, so no access phase was ever driven; fixed 2026-12-08.
- The I2C phase assumes a single, always-ACKing EEPROM at `EEPROM_DEV_ADDR`;
  it does not retry on arbitration loss.
