# Wishbone

**Unit path:** `iadtm_ip/units/wishbone`

## Overview

Top-level Wishbone B3 library. Provides a shared SystemVerilog interface (`WishBone_if`)
used by the Wishbone sub-units. Two sub-units are present: a simple address-space arbiter
and a generic master BFM.

---

## Directory Structure

```
wishbone/
├── hvl/
│   └── Interfaces/
│       └── wish_bone_interface.sv   — Shared WishBone_if interface definition
└── units/
    ├── WhisboneArbiter/             — Address-based chip-select decoder
    └── WishboneGenericMaster/       — Parameterised Wishbone B3 master
```

---

## Shared Interface: `WishBone_if`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width |
| `A` | 32 | Address bus width |
| `B` | `D/8` | Byte select width |

Ports: `clk_i` (system clock), `rst_i` (active-high reset).
Signals: `clk_i`, `rst_i`, `adr_o`, `dat_i`, `dat_o`, `we_o`, `stb_o`, `cyc_o`, `ack_i`, `sel_o`.

> **Note:** `wish_bone_interface.sv` has a structural issue — signals are declared both
> inside and outside the port list. Cleanup needed.

---

## Known Issues / TODO

- [ ] Fix `wish_bone_interface.sv`: signals `clk_i` and `rst_i` are declared twice (in port list and body).
- [ ] Add Wishbone B3 protocol checker assertions to the interface.
