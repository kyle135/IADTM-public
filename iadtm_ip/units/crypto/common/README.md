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
| `hvl/common_tb.sv` | Directed + randomized, self-checking | Verifies `ch`, `maj`, `ror`, `shl`, and `shr` using SHA-style known vectors, rotation/shift sweeps, parameterization checks (`N=32` and `N=16` rotate), and randomized golden-model comparisons |

---

## Known Issues / TODO

- [x] Combined testbench for `ch`, `maj`, `ror`, `shl`, `shr` — `hvl/common_tb.sv` checks each against a golden reference.
- [x] Extend the testbench to use known SHA-256 test vectors (in addition to the golden-model self-check).
- [x] Verify `ror` rotation amount is parameterised correctly (dynamic sweep and cross-width check).

## Run

```bash
cd iadtm_ip/units/crypto/common
make clean
make iverilog_all
```
