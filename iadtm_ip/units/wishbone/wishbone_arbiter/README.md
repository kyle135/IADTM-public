# WhishboneArbiter

**Unit path:** `iadtm_ip/units/wishbone/units/WhisboneArbiter`

## Overview

A simple Wishbone address-space arbiter that decodes an incoming 32-bit address and
asserts one of two chip-enable outputs. Acts as a two-bank memory map decoder.

> **Note:** Directory name has a typo — `WhisboneArbiter` (missing `h`) instead of
> `WishboneArbiter`. Module name uses `arbiter`.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/wishbone_arbiter.sv` | `arbiter` | **Complete** | Simple `casez` decode; not a full Wishbone arbiter |

---

## Module: `arbiter`

Not a multi-master arbiter — this module is a **chip-select decoder** based on
the upper address bits.

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `memoryAddress_i[31:0]` | input | 32 | Wishbone address |
| `chipEnable_o[1:0]` | output reg | 2 | Active chip-select: `2'b01`=bank 0, `2'b10`=bank 1, `2'b00`=none |

### Address Decode Map

| Address range | `chipEnable_o` |
|--------------|----------------|
| `0x0???????` | `2'b01` (bank 0) |
| `0x8???????` | `2'b10` (bank 1) |
| All others | `2'b00` (disabled) |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Misleading naming: this is an address decoder, not a multi-master Wishbone arbiter. Consider renaming to `wishbone_address_decoder` or `wishbone_memory_decoder`.
- [ ] Fix directory/module name typo: `WhisboneArbiter` → `WishboneArbiter`.
- [ ] Write testbench: verify all three decode cases and boundary addresses.
- [ ] If a true multi-master Wishbone arbiter is needed, implement round-robin or priority grant logic.
