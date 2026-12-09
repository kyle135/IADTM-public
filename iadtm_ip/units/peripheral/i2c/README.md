# i2c

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/i2c`

Reusable I2C protocol RTL extracted from `axim_i2c`:

- `hdl/i2c_master.sv`
- `hdl/i2c_slave.sv`

These modules are consumed by AXI and other wrappers, and intentionally keep
protocol behavior isolated from bus/register front-end logic.

## Pin Synchronization

`i2c_master` and `i2c_slave` pass SCL and SDA through two synchronizing flops
(`ASYNC_REG`) before any logic uses them, since the bus pins are asynchronous to
`i_clk` (2026-12-08; `make verilator_all` here, in `apb/apb_i2c` and in `axim/axim_i2c`, whose T20 measures the SCL half-periods, all pass). In the master, the SCL high half
counts two fewer ticks to make up for the delay, so it stays `SCL_DIV_HIGH` clocks
long (at least 3), and address and data ACKs are taken at the end of the SCL high half
instead of at its start. The slave detects edges, START and STOP on the synchronized
levels; both lines see the same delay.

## NACK Behavior

`i2c_master` ends a transaction on a slave NACK (UM10204 §3.1.6): after a NACK on an
address byte (the 7-bit address, either 10-bit address byte, or the read address after a
repeated START) or on a written data byte, it sends a STOP and returns to idle.

- `o_i2c_addr_ack` is the last address ACK (`0` = ACK, `1` = NACK) and `o_i2c_data_ack`
  the last written byte's; as the NACK stops the transaction, nothing overwrites it, and
  the next start clears both. In a read phase `o_i2c_data_ack` is the master's own ACK /
  NACK of the last byte (`1`).
- A write stops with the NACKed byte already popped (`o_tx_pop` pulses at the end of each
  byte, before its ACK), so the unsent bytes stay in the wrapper's TX FIFO. A
  write-then-read that is NACKed in its write phase sends no repeated START, and a read
  from an absent device pushes nothing (`o_rx_push` stays low).

Verification: `hvl/i2c_master_tb.sv` (`make verilator_all`) covers an address NACK on a
write and on a read, a data NACK on the 2nd of 3 bytes, a data NACK and a read-address NACK
in a write-then-read, and a following transaction that starts clean (42 checks; 9 fail on
the previous core). The 10-bit address NACKs are covered through `axim_i2c`.

## Known Issues / TODO

No known functional issues.
