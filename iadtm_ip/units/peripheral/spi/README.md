# peripheral/spi

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/spi`

Reusable protocol-level SPI components (bus-protocol agnostic wrappers consume these files).

Current content:
- `hdl/spi_master.sv`
- `inc/spi_filelist.mk`

## Clocking (`CPOL` / `CPHA`)

SCLK idles at `CPOL`. The *leading* edge is the first toggle away from idle and the
*trailing* edge the toggle back. Shifting and sampling are on opposite edges:

| `CPHA` | MOSI changes | MOSI sampled by slave | MISO sampled by master |
|--------|--------------|-----------------------|------------------------|
| `0`    | trailing edge (first bit is valid before the first leading edge) | leading | leading |
| `1`    | leading edge | trailing | trailing |

With `CPHA=1`, CS and MOSI are held one more half period after the last trailing edge.

## Verification

`hvl/spi_master_tb.sv` has two parts: a mode-0 directed bench (reset/idle, write, read,
command-only), and `spi_mode_harness`, a strict-timing slave for each of the four modes at
`CD=15` and `CD=2`. The slave drives MISO valid only in a window around its sample edge
and checks MOSI and CS setup/hold, so shifting or sampling on the wrong edge fails. It runs
write, read, command-only, command+address, command+data, and read-without-address
transactions in each mode. Run `make verilator_all`.
