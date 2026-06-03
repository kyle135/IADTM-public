# i2c

Unit path: `iadtm_ip/units/peripheral/i2c`

Reusable I2C protocol RTL extracted from `axim_i2c`:

- `hdl/i2c_master.sv`
- `hdl/i2c_slave.sv`

These modules are consumed by AXI and other wrappers, and intentionally keep
protocol behavior isolated from bus/register front-end logic.
