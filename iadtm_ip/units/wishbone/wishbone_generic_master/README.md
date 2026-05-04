# WishboneGenericMaster

**Unit path:** `iadtm_ip/units/wishbone/units/WishboneGenericMaster`

## Overview

A parameterised Wishbone B3 generic master. Supports BYTE (8-bit), WORD (16-bit),
DWORD (32-bit), and QWORD (64-bit) transfer widths, with optional burst support.
This is a BFM-style master intended for use in testbenches or as a DMA master.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/wishbone_generic_master.sv` | `wishbone_generic_master` | **Present** (completeness uncertain) |

---

## Module: `wishbone_generic_master`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width in bits (8, 16, 32, or 64) |
| `B` | `D/8` | Byte select width |
| `BURST_ENABLE` | 1 | Enables Wishbone burst transfers |
| Additional params | — | Address width, burst length, etc. |

### Wishbone B3 Interface Signals

| Signal | Direction | Description |
|--------|-----------|-------------|
| `CLK_I` | input | System clock |
| `RST_I` | input | Synchronous reset (active-high, Wishbone B3) |
| `ADR_O[A-1:0]` | output | Address |
| `DAT_O[D-1:0]` | output | Write data |
| `DAT_I[D-1:0]` | input | Read data |
| `WE_O` | output | Write enable |
| `SEL_O[B-1:0]` | output | Byte select |
| `STB_O` | output | Strobe |
| `CYC_O` | output | Cycle valid |
| `ACK_I` | input | Acknowledge |
| `ERR_I` | input | Error response |
| `RTY_I` | input | Retry response |

### Transfer Modes

- **BYTE(N)**: 8-bit transfer at address N
- **WORD(N)**: 16-bit transfer at address N
- **DWORD(N)**: 32-bit transfer at address N
- **QWORD(N)**: 64-bit transfer at address N (requires `D=64`)

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit module body for completeness of the read/write state machine.
- [ ] Verify `BURST_ENABLE` path implements correct Wishbone B3 burst CYC/STB/ACK handshake.
- [ ] Write testbench with a simple Wishbone slave stub: verify all four transfer widths, burst reads and writes, ERR/RTY handling.
- [ ] Confirm `SEL_O` encoding is correct for byte/word/dword aligned transfers.
