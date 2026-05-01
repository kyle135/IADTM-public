# Hand-Shake Synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/Synchronizer/hand_shake_synchronizer`

## Overview

A clock-domain crossing (CDC) handshake synchronizer that coordinates a request/acknowledge
handshake between a source clock domain and a destination clock domain. The current implementation
contains multiple bugs and will not compile.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/hand_shake_synchronizer.sv` | `hand_shake_synchronizer` | **Buggy** | See issues below |

---

## Intended Design

Ports (as declared in module header):

| Port | Direction | Description |
|------|-----------|-------------|
| `src_clk` | input | Source domain clock |
| `src_rstn` | input | Source domain reset (active-low) |
| `src_req` | input | Source domain request pulse |
| `src_ack` | output | Acknowledge back to source domain |
| `dst_clk` | input | Destination domain clock |
| `dst_rstn` | input | Destination domain reset (active-low) |
| `dst_req` | output | Request forwarded to destination domain |
| `dst_ack` | input | Acknowledge from destination domain |

---

## Verification

| File | Status |
|------|--------|
| `hvl/` | **No testbench** — module must be fixed before a testbench can be written |

---

## Known Issues / TODO

- [ ] **Port vs. body mismatch**: Module ports declare `src_rstn`/`dst_rstn` (active-low), but the internal logic references `src_rst`/`dst_rst` (undeclared signals). Rename consistently throughout.
- [ ] **Undefined parameter `N`**: Body uses `N` for vector widths, but `N` is not declared as a parameter in the port list. Add `parameter int N = 1` (or appropriate width).
- [ ] **Undefined `src_val`**: Body references `src_val` which does not appear in the port list. Add it or remove the reference.
- [ ] **`assign dst_ack` conflicts with `output reg dst_ack`**: Cannot drive a `reg` with a continuous assignment while also having it as an output reg driven procedurally. Choose one style.
- [ ] Once bugs are fixed, write a directed testbench with two independent clock domains to verify:
  - Request in source domain is acknowledged after 2-3 destination clock cycles
  - No spurious requests or acknowledgements
  - Correct behaviour when reset is asserted mid-handshake
