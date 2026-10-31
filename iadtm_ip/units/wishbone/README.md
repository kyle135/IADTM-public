# Wishbone

**Unit path:** `iadtm_ip/units/wishbone`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level Wishbone library. Provides a shared SystemVerilog interface (`WishBone_if`)
used by the Wishbone sub-units. Three sub-units are present: `wishbone_arbiter` (the
`wishbone_address_decoder` address-space chip-select decoder, with a legacy `arbiter`
wrapper), `wishbone_bus_arbiter` (an N-master shared-bus arbiter, round-robin or fixed
priority), and `wishbone_generic_master` (a full Wishbone B4
pipelined master with an AXI4-Lite slave request interface and optional `LOCK_O`,
`TGA_O` and `TGC_O`).

---

## Directory Structure

```
wishbone/
├── Makefile                         — Shared-source inspection entry point
├── NO_HDL.md                        — Verification-only root marker
├── inc/wishbone_filelist.mk         — Shared interface source manifest
├── hvl/
│   └── interfaces/
│       └── wish_bone_interface.sv   — Shared WishBone_if interface definition
├── wishbone_arbiter/                — Address-based chip-select decoder: `wishbone_address_decoder` + legacy `arbiter` wrapper (has README + TB)
├── wishbone_bus_arbiter/            — N-master shared-bus arbiter, round-robin or fixed priority (has README + TB)
└── wishbone_generic_master/         — Wishbone B4 pipelined master, AXI4-Lite slave request IF (has README + TB)
```

---

## Shared Interface: `WishBone_if`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width |
| `A` | 32 | Address bus width |
| `B` | `D/8` | Byte select width |

Ports: `clk_i` (system clock), `rst_i` (active-high reset).
Signals include `addr_o`, `dat_i`, `dat_o`, `we_o`, `stb_o`, `cyc_o`, `ack_i`, and `sel_o`.

Verify the shared source manifest without invoking a simulator:

```bash
make -C iadtm_ip/units/wishbone check-sources
```

---

## Known Issues / TODO

- Add Wishbone B4 protocol-checker assertions to the interface.
