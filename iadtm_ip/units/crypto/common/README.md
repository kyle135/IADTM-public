# Crypto — Common Primitives

**Unit path:** `iadtm_ip/units/crypto/units/common`

## Overview

Shared combinational building blocks used by the SHA-256/HMAC implementation.
All modules are purely combinational (no clocks, no state). These include the `ch`
(Choose), `maj` (Majority), `ror` (Rotate Right), `shl` (Shift Left), and `shr`
(Shift Right) primitives from the SHA-256 specification.

---

## HDL Files

| File | Module | Status | Description |
|------|--------|--------|-------------|
| `hdl/ch.sv` | `ch` | **Present** | SHA-256 "choose" function: `(x & y) ^ (~x & z)` |
| `hdl/maj.sv` | `maj` | **Present** | SHA-256 "majority" function: `(x & y) ^ (x & z) ^ (y & z)` |
| `hdl/ror.sv` | `ror` | **Present** | Parameterised right rotate by `Ns` bits over `N`-bit word |
| `hdl/shl.sv` | `shl` | **Present** | Parameterised left shift by `R` bits over `N`-bit word |
| `hdl/shr.sv` | `shr` | **Present** | Parameterised right shift by `R` bits over `N`-bit word |

---

## Shared Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 32 | Datapath width in bits |
| `Ns` | `$clog2(N)` | Shift/rotate amount width (`ror`) |
| `R` | `$clog2(N)` | Shift amount width (`shl`, `shr`) |

---

## Verification

No dedicated testbench found for the common primitives.

---

## Known Issues / TODO

- [ ] Write a combined testbench for `ch`, `maj`, `ror`, `shl`, `shr` — use reference C functions or known SHA-256 test vectors to verify.
- [ ] Verify `ror` rotation amount is parameterised correctly (static or dynamic shift?).
