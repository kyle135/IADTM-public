# peripheral/spi

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Unit path: `iadtm_ip/units/peripheral/spi`

Reusable protocol-level SPI components (bus-protocol agnostic wrappers consume these files).

Current content:
- `hdl/spi_master.sv`
- `inc/spi_filelist.mk`
- `hvl/spi_master_tb.sv`, `hvl/spi_nor_model.sv` (the bench and its flash model)

## Clocking (`CPOL` / `CPHA`)

SCLK idles at `CPOL`. The *leading* edge is the first toggle away from idle and the
*trailing* edge the toggle back. Shifting and sampling are on opposite edges:

| `CPHA` | MOSI changes | MOSI sampled by slave | MISO sampled by master |
|--------|--------------|-----------------------|------------------------|
| `0`    | trailing edge (first bit is valid before the first leading edge) | leading | leading |
| `1`    | leading edge | trailing | trailing |

With `CPHA=1`, CS and MOSI are held one more half period after the last trailing edge.

SCLK runs at `AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ` divided into half periods of
`CD = (AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ) / 2` clocks, rounded down. `CD` must be at least 2
(a ratio of at least 4): with `CD = 1` the counter compares are zero-width casts and the
module does not elaborate.

For timing, the half-period counter's terminal count and each phase's last-bit compare
(command, address and data, in single and quad form) are flags registered a cycle ahead
with their counters, and the shift register and counters load on phase entries decoded
from `r_state` and those flags, not from the next state. In `axim_spi` on an Artix-7 `-1`
part this reaches about 240 MHz
([axim_spi README §9.3](../../axim/axim_spi/README.md#93-fpga-place-and-route)).

## Quad I/O, dummy clocks and CS hold

These run-time inputs serve extended-SPI flash reads. With all of them at 0 the core
behaves exactly as a single-lane master, which is what `axim_spi` ties them to.

| Input | Effect |
|-------|--------|
| `i_spi_adr_quad` | Address on IO0..IO3, 4 bits per clock, IO3 most significant (1-4-4 reads) |
| `i_spi_dat_quad` | Read data on IO0..IO3, 4 bits per clock (1-1-4 and 1-4-4 reads). Write data always goes out on IO0 |
| `i_spi_dummy[4:0]` | Dummy clocks between the address (or the command, with the address skipped) and the data phase |
| `i_spi_cs_hold` | Keep CS asserted after the data phase (`o_spi_held` high). A start while held clocks one more data word in the same direction and lane mode, with no command, address or dummy clocks, so a read can stream any number of words. Clearing it while held releases CS |

The command always goes out on IO0. The lanes come out as `o_spi_io` / `o_spi_io_oe` /
`i_spi_io`, one tristate per lane at the pads; `o_spi_mosi` is IO0 and `i_spi_miso` is the
single-lane read input. Who drives each lane:

| Phase | IO0 | IO1 | IO2 (WP#) | IO3 (HOLD#) |
|-------|-----|-----|-----------|-------------|
| Idle, command, single-lane address and data | MOSI | input | 1 | 1 |
| Quad address | address | address | address | address |
| Dummy clocks | 1 | input (1 after a quad address) | 1 | 1 |
| Last dummy clock of a quad read, data, until a cycle after CS rises | released | released | released | released |

The 1s on the dummy clocks are the mode bits, so a flash never sees a 0 XIP confirmation
bit. For `CPHA=1` the lanes are released at the leading edge of the last dummy clock, so
that the trailing edge on which the slave samples has no change on the lanes.

Constraints: quad needs `SA` and `SD` to be multiples of 4; a quad read needs at least one
dummy clock (the release happens on the last one); the lanes are driven again one `i_clk`
cycle after CS rises, which must be longer than the slave's output disable time
(tSHQZ); and `i_spi_cs_sel` and the quad and dummy inputs must not change while CS is
held.

## Verification

`hvl/spi_master_tb.sv` has two parts: a mode-0 directed bench (reset/idle, write, read,
command-only), and `spi_mode_harness`, a strict-timing slave for each of the four modes at
`CD=15` and `CD=2`. The slave drives MISO valid only in a window around its sample edge
and checks MOSI and CS setup/hold, so shifting or sampling on the wrong edge fails. It runs
write, read, command-only, command+address, command+data, and read-without-address
transactions in each mode. `spi_quad_harness` runs the quad options against
`spi_nor_model`, a pin-level flash, in SPI modes 0 and 3 at both clock ratios:

- 1-1-1, fast 1-1-1, 1-1-4 and 1-4-4 reads, with 1, 3, 8 and 10 dummy clocks;
- held bursts in each lane mode, up to 12 words;
- a quad read without an address, and single-lane commands after quad reads;
- writes with a burst, with dummy clocks, and with the quad data input set.

Each transaction checks the data, the command, address and clock counts the flash saw,
and one CS assertion per burst. The model also flags:

- contention, and sampling an undriven lane;
- W#/HOLD# not driven high in a single-lane phase;
- a dummy clock without 1s, or a lane still driven at a quad read's last dummy clock;
- setup/hold violations. Its read data is valid only around the rising edge.

All 629 checks pass, and each of 22 single-change mutants of the quad, dummy and hold
logic fails the bench. Run `make verilator_all`.
