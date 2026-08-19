# SHA-256 / HMAC

**Unit path:** `iadtm_ip/units/crypto/sha256_hmac`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Single-block SHA-256 implementation with an unrolled 64-round compression datapath. The
caller supplies one pre-padded 512-bit block; `done` marks the 256-bit digest on `hash`.
Despite the historical directory name, HMAC key processing is not yet implemented.

## HDL Files

| File | Module | Function | Status |
|------|--------|----------|--------|
| `hdl/sha256_hmac.sv` | `sha256_hmac` | Top-level compression core | Implemented |
| `hdl/sha256_hmac_w.sv` | `sha256_hmac_w` | 64-word message schedule | Implemented |
| `hdl/sha256_hmac_rnd.sv` | `sha256_hmac_rnd` | Compression round | Implemented |
| `hdl/sha256_hmac_k.sv` | `sha256_hmac_k` | Round constants | Implemented |
| `hdl/sha256_hmac_sigma0.sv` | `sha256_hmac_sigma0` | Upper sigma 0 | Implemented |
| `hdl/sha256_hmac_sigma1.sv` | `sha256_hmac_sigma1` | Upper sigma 1 | Implemented |

## Verification

`hvl/sha256_hmac_tb.sv` is a directed, self-checking regression using the empty-message
and `"abc"` SHA-256 vectors. It also checks `done` timing and back-to-back requests.
`inc/crypto_sha256_hmac_filelist.mk` provides the reusable source list.

## Known Issues / TODO

- Add HMAC-SHA-256 key normalization and the inner/outer padded hash sequence.
