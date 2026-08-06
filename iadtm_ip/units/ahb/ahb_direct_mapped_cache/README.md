# AHB Direct-Mapped Cache

**Unit path:** `iadtm_ip/units/ahb/ahb_direct_mapped_cache`

## Overview

This unit provides a first-pass AHB-Lite wrapper around the protocol-agnostic direct-mapped cache controller. The implementation is intentionally simple: it supports a single outstanding request per AHB transaction, routes requests into the cache controller, and bridges memory responses back to the AHB master side.

## Current Status

- AHB-Lite slave-side request capture is implemented.
- AHB-Lite master-side memory bridge is implemented.
- The direct-mapped write-back cache controller is instantiated and exercised by a smoke testbench.
- The smoke testbench now covers hit behavior, same-line access, distinct-entry access, miss fill behavior, dirty-line replacement, and a timing regression for HREADY handshaking plus a follow-on transaction.

## Verification

A simple directed smoke testbench is available at `hvl/ahb_direct_mapped_cache_tb.sv`.

Run with Icarus Verilog:

```bash
cd iadtm_ip/units/ahb/ahb_direct_mapped_cache
iverilog -g2012 -o /tmp/ahb_direct_mapped_cache_tb.vvp \
  hvl/ahb_direct_mapped_cache_tb.sv \
  hdl/ahb_direct_mapped_cache.sv \
  ../../cache/direct_mapped_cache_controller/packages/direct_mapped_cache_controller_pkg.sv \
  ../../cache/direct_mapped_cache_controller/hdl/direct_mapped_cache_controller.sv
vvp /tmp/ahb_direct_mapped_cache_tb.vvp
```

## Known Limitations

- The current smoke testbench is still intentionally lightweight; it does not yet model the full AHB timing contract or back-to-back transaction pipeline behavior.
- The next practical hardening step is to exercise more complex miss/write-back sequences and to broaden the timing model around back-to-back transfer pipelining.
