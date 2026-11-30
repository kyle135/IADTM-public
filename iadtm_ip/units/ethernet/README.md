# Ethernet MAC

**Unit path:** `iadtm_ip/units/ethernet`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Synthesisable Ethernet MAC datapath with an 8-bit GMII-side interface and AXI-Stream
payload interfaces. A basic MDC clock output is also provided.

- **TX:** an AXI-Stream frame goes out as 7 preamble bytes, the SFD, the payload and,
  with `CRC_EN`, the 4-byte FCS, with `gmii_tx_en` high throughout. Back-to-back frames
  are 13 bytes apart (the 12-byte IFG and one idle cycle). `axis_tx_tready` is high only
  while the payload is sent; the source keeps `tvalid` high until `tlast` and supplies at
  least 60 bytes for a legal frame (the MAC does not pad).
- **RX:** after the preamble and SFD, frame bytes go through an `RX_FIFO_DEPTH`-entry FIFO
  to an AXI-Stream master. `tlast` marks the last byte and `axis_rx_tuser`, on that beat,
  marks a bad frame: a GMII receive error, a full FIFO, and with `CRC_EN` a wrong FCS or a
  frame shorter than 64 or longer than 1518 bytes (FCS included). With `CRC_EN` the FCS is
  stripped; without it, every frame byte passes through unchecked.
- **Backpressure:** GMII cannot pause, so the FIFO absorbs short stalls. Under sustained
  backpressure a frame that overflows it arrives cut short with `tuser` set, and a frame
  that finds it full is dropped whole; a frame is never delivered corrupted with `tuser`
  clear. The FIFO keeps one entry free for the last beat, so a frame that has started is
  always ended.

## Parameters and ports

| Parameter | Default | Description |
|-----------|---------|-------------|
| `GMII` | `1` | Interface mode flag (unused by the datapath) |
| `CRC_EN` | `1` | FCS on: TX appends it; RX checks it, strips it and applies the frame-size limits |
| `RX_FIFO_DEPTH` | `64` | RX FIFO entries, a power of 2 of at least 4 |

The AXI-Stream receive side is `axis_rx_tdata`, `axis_rx_tvalid`, `axis_rx_tready`,
`axis_rx_tlast` and `axis_rx_tuser` (bad frame, valid with `tlast`); the transmit side is
`axis_tx_tdata`, `axis_tx_tvalid`, `axis_tx_tready` and `axis_tx_tlast`.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ethernet_mac.sv` | `ethernet_mac` | Implemented MAC datapath |

No external PHY implementation is included. Vivado synthesis of the defaults: 216 LUTs (14
as distributed RAM for the FIFO) and 176 registers.

## Verification

`hvl/ethernet_mac_tb.sv` runs two environments, one with the FCS (64-entry FIFO) and one
without (16-entry FIFO). Each pairs the MAC with a GMII monitor and scoreboard, a GMII frame
driver, an AXI-Stream source and an AXI-Stream sink with programmable backpressure:

- TX frames at the length boundaries (1, 59, 60, 64, 1500, 1514 bytes) against a reference
  CRC-32, the 13-byte gap after back-to-back frames, and 30 random frames with the source
  idle between them;
- RX frames at the size boundaries (64, 65, 1517 and 1518 bytes with the FCS; 1, 60 and
  1514 without), runt and oversize frames, flipped payload and FCS bits, a GMII receive
  error, a preamble without an SFD, and back-to-back frames 12 bytes apart;
- RX under random backpressure (frames that fit the FIFO all arrive good), under sustained
  backpressure (`tready` one cycle in eight: frames that fit arrive good, every frame
  delivered with `tuser` clear equals the next sent ones in order, and the rest are marked
  bad), with `tready` held low (one frame marked bad, two dropped whole), and the recovery
  after each;
- throughout, an AXI-Stream protocol monitor (a beat offered and not taken stays offered and
  unchanged; `tuser` only with `tlast`) and `gmii_tx_er` low.

`make verilator_all`: 59 PASS, 0 FAIL (Verilator 5.052). Each of these RTL faults fails
checks: the last FCS byte sent with `tx_en` low, the gap counter left stale without the FCS
(33-byte gaps), the FCS check disabled, and the FIFO's reserved last-beat entry removed.

## Known Issues / TODO

- The MAC does not pad TX frames to the 64-byte minimum (`BUG-068`, which covers this
  list).
- A TX underrun (`tvalid` low before `tlast`) ends the frame without its FCS and without
  `gmii_tx_er`.
- RX applies the untagged 1518-byte limit, so a VLAN-tagged 1522-byte frame is marked bad.
- MDIO is not implemented beyond the free-running MDC output.
