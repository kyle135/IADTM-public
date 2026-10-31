# i2c

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/i2c`

Reusable I2C protocol RTL extracted from `axim_i2c`:

- `hdl/i2c_master.sv`
- `hdl/i2c_slave.sv`

These modules are consumed by AXI and other wrappers, and intentionally keep
protocol behavior isolated from bus/register front-end logic.

## Known Issues / TODO

- `i2c_master` does not stop after a NACK: a transaction to an absent device still clocks
  every byte, and a read returns `rx_len` bytes of `0xFF`. `o_i2c_data_ack` keeps only the
  last byte's ACK bit. Tracked as `BUG-030` in [ISSUES.md](../../../../ISSUES.md).
