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
- Testbench: `hvl/apb_spi_tb.sv`

Register map mirrors `axim_spi` semantics:
- `0x00` CMD
- `0x04` ADR
- `0x08` WDATA
- `0x0C` RDATA
- `0x10` CTRL (`start`)
- `0x14` STATUS (`busy`)
- `0x18` CS_SEL
- `0x1C` PHASE_EN (`adr_en`, `dat_en`)
- `0x20` IRQ (`pending`, `enable`)
