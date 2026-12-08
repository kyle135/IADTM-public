# Wishbone Address Decoder

**Unit path:** `iadtm_ip/units/wishbone/wishbone_arbiter`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Two-bank Wishbone address decoder, `wishbone_address_decoder` (historically named
`arbiter`). It is not a multi-master Wishbone arbiter: it decodes the high address nibble
and emits a two-bit chip enable. The unit directory keeps the name `wishbone_arbiter`.
The multi-master arbiter is [`wishbone_bus_arbiter`](../wishbone_bus_arbiter/README.md).

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/wishbone_address_decoder.sv` | `wishbone_address_decoder` | Implemented |
| `hdl/wishbone_arbiter.sv` | `wishbone_arbiter` (was `arbiter`) | Deprecated compatibility wrapper |

## Ports

| `wishbone_address_decoder` | Legacy `wishbone_arbiter` | Direction | Description |
|----------------------------|------------------|-----------|-------------|
| `i_adr[31:0]`              | `memoryAddress_i[31:0]` | in  | Wishbone address |
| `o_chip_en[1:0]`           | `chipEnable_o[1:0]`     | out | Bank chip enable |

`wishbone_arbiter` (named `arbiter` until 2026-12-08, renamed so it cannot collide with other designs' `arbiter`) instantiates `wishbone_address_decoder`, so existing instantiations (by name or
by position) keep working with identical behavior. New code should use
`wishbone_address_decoder`.

## Address Map

| Address range | `o_chip_en` |
|---------------|-------------|
| `0x0000_0000`–`0x0FFF_FFFF` | `2'b01` |
| `0x8000_0000`–`0x8FFF_FFFF` | `2'b10` |
| All other addresses | `2'b00` |

## Verification

`hvl/wishbone_arbiter_tb.sv` is a directed, self-checking regression that drives both the
decoder and the legacy `wishbone_arbiter` wrapper with the same vectors: both banks, unmapped
addresses, all range boundaries, and every high nibble. Run `make verilator_all`.

## Known Issues / TODO

None open. Multi-master arbitration (round-robin or fixed priority) is the separate
[`wishbone_bus_arbiter`](../wishbone_bus_arbiter/README.md) unit.
