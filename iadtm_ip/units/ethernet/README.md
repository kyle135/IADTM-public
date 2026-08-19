# Ethernet MAC

**Unit path:** `iadtm_ip/units/ethernet`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Synthesisable Ethernet MAC datapath with an 8-bit GMII-side interface and AXI-Stream
payload interfaces. The transmitter emits preamble, SFD, payload, and optional FCS; the
receiver recognizes preamble/SFD, forwards payload data, and drops frames marked with a
GMII receive error. A basic MDC clock output is also provided.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ethernet_mac.sv` | `ethernet_mac` | Implemented behavioral MAC |

The `GMII` and `CRC_EN` parameters select the interface mode flag and FCS generation.
No external PHY implementation is included.

## Verification

`hvl/ethernet_mac_tb.sv` is a directed, self-checking regression covering idle reset,
TX preamble/SFD/payload, RX frame recognition, receive-error dropping, and TX ready
behavior. The current regression sets `CRC_EN=0`.

## Known Issues / TODO

- Expand the regression with FCS enabled, CRC/error checking, minimum/maximum frame
  sizes, inter-packet gap, and sustained AXI-Stream backpressure before claiming IEEE
  802.3 MAC compliance.
