# Wishbone Address Decoder

**Unit path:** `iadtm_ip/units/wishbone/wishbone_arbiter`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Two-bank address decoder historically named `arbiter`. It is not a multi-master Wishbone
arbiter: it decodes the high address nibble and emits a two-bit chip enable.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/wishbone_arbiter.sv` | `arbiter` | Implemented |

## Address Map

| Address range | `chipEnable_o` |
|---------------|----------------|
| `0x0000_0000`–`0x0FFF_FFFF` | `2'b01` |
| `0x8000_0000`–`0x8FFF_FFFF` | `2'b10` |
| All other addresses | `2'b00` |

## Verification

`hvl/wishbone_arbiter_tb.sv` is a directed, self-checking regression for both banks,
unmapped addresses, and all range boundaries.

## Known Issues / TODO

- Rename module/file identifiers to `wishbone_address_decoder` in a compatibility-
  preserving change.
- Implement a separate priority or round-robin unit if true multi-master Wishbone
  arbitration is required.
