# axim_spi

**Unit path:** `iadtm_ip/units/axim/axim_spi`

## Overview

AXI4-Lite to SPI master bridge. Implements an SPI state machine for command, address,
and data transfer phases. Per the module description, write/read operations are **not
fully implemented**.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_spi_master.sv` | `axim_spi_master` | **Incomplete** | Self-documented: "Write/read operations not fully implemented" |

---

## Module: `axim_spi_master`

### Parameters (selected)

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI_CLK_IN_MHZ` | 300 | AXI clock frequency |
| `SPI_CLK_IN_MHZ` | 10 | SPI clock frequency |
| Additional AXI/SPI width params | — | Standard AXI + SPI bus sizing |

### Ports

| Port group | Description |
|-----------|-------------|
| AXI4-Lite slave (AW, W, B, AR, R) | Register-mapped control/data |
| `sclk` | SPI clock output |
| `mosi` | Master out, slave in |
| `miso` | Master in, slave out |
| `cs_n` | Chip select (active-low) |

### SPI Modes

Supports configurable clock polarity (CPOL) and phase (CPHA) — audit needed.
Includes 3-wire SPI direction support.

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **Incomplete implementation**: Write/read operations are not fully implemented per the module's own description. Identify and complete the missing state machine states.
- [ ] Audit support for all four SPI modes (CPOL/CPHA combinations).
- [ ] Write testbench with an SPI slave model after implementation is complete.
- [ ] Verify clock divider correctly generates `SPI_CLK` from `AXI_CLK`.
