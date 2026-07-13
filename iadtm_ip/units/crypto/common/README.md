# Crypto — Common Primitives

**Unit path:** `iadtm_ip/units/crypto/common`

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

| File | Style | Description |
|------|-------|-------------|
| `hvl/common_tb.sv` | Directed, self-checking | Instantiates all five primitives (`ch`, `maj`, `ror`, `shl`, `shr`) and compares each actual output against a golden reference, raising `$error` on any mismatch |

---

## Known Issues / TODO

- [x] Combined testbench for `ch`, `maj`, `ror`, `shl`, `shr` — `hvl/common_tb.sv` checks each against a golden reference.
- [ ] Extend the testbench to use known SHA-256 test vectors (in addition to the golden-model self-check).
- [ ] Verify `ror` rotation amount is parameterised correctly (static or dynamic shift?).
