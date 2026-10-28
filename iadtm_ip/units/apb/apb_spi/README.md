# apb_spi

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB slave SPI controller wrapper for the shared generic SPI protocol core.

Shared core architecture:

- Generic SPI protocol core: `iadtm_ip/units/peripheral/spi/hdl/spi_master.sv`
- AXI wrapper: `iadtm_ip/units/axim/axim_spi/hdl/axim_spi.sv`
- APB wrapper: `iadtm_ip/units/apb/apb_spi/hdl/apb_spi.sv`

Unit files:

- Wrapper: `hdl/apb_spi.sv`
- Testbench: `hvl/apb_spi_tb.sv` (with `peripheral/spi/hvl/spi_nor_model.sv`)

Register map. `0x00`-`0x20` mirror `axim_spi`; `0x24` and `STATUS[1]` are `apb_spi` only:
- `0x00` CMD
- `0x04` ADR
- `0x08` WDATA
- `0x0C` RDATA
- `0x10` CTRL (`start`)
- `0x14` STATUS (`[0]` busy, `[1]` CS held)
- `0x18` CS_SEL
- `0x1C` PHASE_EN (`adr_en`, `dat_en`)
- `0x20` IRQ (`pending`, `enable`)
- `0x24` QSPI (`[0]` ADR_QUAD, `[1]` DAT_QUAD, `[2]` CS_HOLD, `[7:3]` DUMMY); resets to 0,
  which is single-lane SPI

QSPI selects `spi_master`'s quad I/O options (see the
[`peripheral/spi` README](../../peripheral/spi/README.md)):

- **ADR_QUAD**: address on IO0..IO3.
- **DAT_QUAD**: read data on IO0..IO3.
- **DUMMY**: dummy clocks before the data phase.
- **CS_HOLD**: keeps CS asserted after a transaction. While it is held, each CTRL start
  clocks one more data word, with no command, address or dummy clocks.

Connect a quad flash's IO0..IO3 to `o_spi_io` / `o_spi_io_oe` / `i_spi_io`, one tristate per
pad; `o_spi_mosi` / `i_spi_miso` remain for single-lane slaves. The direction rule is
`spi_master`'s: CMD `0x01` writes and every other command reads, and writes stay on IO0.

A burst read from a quad flash: write QSPI with the lane modes, the flash's dummy count
for that command, and CS_HOLD; write CMD, ADR and PHASE_EN = 3; then, for each word, CTRL =
1, wait for STATUS busy = 0, and read RDATA (first byte in `[31:24]`). Finally clear CS_HOLD
to release CS. A 1-4-4 burst of N 32-bit words takes 8 + SA/4 + DUMMY + 8N clocks. With
SA = 32, single-lane reads take 72N clocks as one-word transactions, or 40 + 32N as a
held burst.

`apb_spi_tb` checks the registers on a two-chip-select instance. A second instance with the
GX150 board's flash parameters (PCLK:SCLK = 4, SA = 32) reads `spi_nor_model` through
APB:

- a single-lane read;
- a held 8-word 1-4-4 burst, checking STATUS and the CS count;
- a 1-1-4 read;
- a single-lane command after the quad reads.

48 checks pass.
