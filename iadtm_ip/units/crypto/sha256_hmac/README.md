# SHA-256 / HMAC

**Unit path:** `iadtm_ip/units/crypto/units/sha256_hmac`

## Overview

SHA-256 hash and HMAC-SHA-256 implementation. The design is broken into sub-modules:
top-level hash core (`SHA256MAC`), round function (`sha256_hmac_rnd`), message schedule
(`SHA256MAC_W`), round constants (`sha256_hmac_k`), and the two Σ functions
(`sha256_hmac_sigma0`, `sha256_hmac_sigma1`). Several files are incomplete or use
inconsistent naming conventions.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/sha256_hmac.sv` | `SHA256MAC` | **Incomplete** | Port list is mostly empty; no connections |
| `hdl/sha256_hmac_rnd.sv` | `sha256_hmac_rnd` | **Present** | Single SHA-256 compression round; inputs a–h, k, w |
| `hdl/sha256_hmac_k.sv` | `sha256_hmac_k` | **Present** | 64-entry round constant ROM |
| `hdl/sha256_hmac_w.sv` | `SHA256MAC_W` | **Incomplete** | Empty parameter list and port list |
| `hdl/sha256_hmac_sigma0.sv` | `sha256_hmac_sigma0` | **Present** | Σ0: `S(x,2) ^ S(x,13) ^ S(x,22)` |
| `hdl/sha256_hmac_sigma1.sv` | `Sigma1` | **Present** (naming inconsistent) | Σ1: `S(x,6) ^ S(x,11) ^ S(x,25)` — module name `Sigma1` does not follow naming convention |

---

## Module: `sha256_hmac_rnd`

One round of SHA-256 compression.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 32 | Word width |
| `R` | 64 | Number of rounds |

| Port | Direction | Description |
|------|-----------|-------------|
| `a`–`h` | input `[N-1:0]` | SHA-256 working variables |
| `k[N-1:0]` | input | Round constant |
| `w[N-1:0]` | input | Message schedule word |
| `a_o`–`h_o` | output `[N-1:0]` | Updated working variables |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`sha256_hmac.sv`**: Complete the top-level port list and instantiate sub-modules in a round loop.
- [ ] **`SHA256MAC_W`**: Implement the message schedule (W[t] expansion for t=16..63).
- [ ] **`Sigma1` module name**: Rename to `sha256_hmac_sigma1` for naming consistency.
- [ ] HMAC wrapping (inner/outer hash with key padding) is not yet implemented.
- [ ] Write testbench with NIST SHA-256 test vectors (e.g., SHA-256("abc") = `ba7816bf...`).
