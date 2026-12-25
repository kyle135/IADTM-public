# Ethernet MAC

**Unit path:** `iadtm_ip/units/ethernet`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Synthesisable Ethernet MAC datapath with an 8-bit GMII-side interface and AXI-Stream
payload interfaces, and an IEEE 802.3 Clause 22 MDIO management master.

- **TX:** an AXI-Stream frame goes out as 7 preamble bytes, the SFD, the payload and,
  with `CRC_EN`, the 4-byte FCS, with `gmii_tx_en` high throughout. Back-to-back frames
  are 13 bytes apart (the 12-byte IFG and one idle cycle). With `CRC_EN` and `TX_PAD` a
  payload shorter than 60 bytes is padded with zero bytes to 60, and the FCS covers the
  padding, so every frame is at least 64 bytes. `axis_tx_tready` is high while the payload
  is sent; the source keeps `tvalid` high until `tlast`.
- **TX underrun:** if `tvalid` falls before `tlast`, the frame is cut: one more byte goes
  out with `gmii_tx_en` and `gmii_tx_er` high (the PHY sends an error symbol, so the
  receiver drops the frame), then `tx_en` falls. The MAC then takes and drops the rest of
  that frame from the source, up to its `tlast`, and waits the IFG before the next one.
- **RX:** after the preamble and SFD, frame bytes go through an `RX_FIFO_DEPTH`-entry FIFO
  to an AXI-Stream master. `tlast` marks the last byte and `axis_rx_tuser`, on that beat,
  marks a bad frame: a GMII receive error, a full FIFO, and with `CRC_EN` a wrong FCS or a
  frame shorter than 64 or longer than 1518 bytes (FCS included), or 1522 bytes for a
  VLAN-tagged frame (TPID `0x8100`, or `0x88A8` for a service tag, at bytes 12-13). With
  `CRC_EN` the FCS is stripped; without it, every frame byte passes through unchecked.
  The port is driven by a register that always holds the FIFO's oldest entry, so the FIFO's
  read mux is not in the output path; no latency is added.
- **Backpressure:** GMII cannot pause, so the FIFO absorbs short stalls. Under sustained
  backpressure a frame that overflows it arrives cut short with `tuser` set, and a frame
  that finds it full is dropped whole; a frame is never delivered corrupted with `tuser`
  clear. The FIFO keeps one entry free for the last beat, so a frame that has started is
  always ended.
- **MDIO:** a pulse on `mdio_start` while `mdio_busy` is low starts a Clause 22 frame:
  a write (`mdio_write` = 1) of `mdio_wdata` to register `mdio_reg_addr` of PHY
  `mdio_phy_addr`, or a read into `mdio_rdata`, valid when `mdio_busy` falls (about 8,300
  clocks per frame). The frame is 32 preamble ones, ST `01`, OP (`01` write, `10` read),
  PHYAD, REGAD, the turnaround and 16 data bits, MSB first. MDC is `clk` / 128 (0.98 MHz
  at 125 MHz; the limit is 2.5 MHz) and runs freely. `mdio_o` changes on MDC falling edges;
  `mdio_i` goes through a two-flop synchroniser and is sampled just before MDC rises. A read
  releases the pad from the first turnaround bit. A PHY that does not answer reads as
  `0xFFFF`.

## Parameters and ports

| Parameter | Default | Description |
|-----------|---------|-------------|
| `GMII` | `1` | Interface mode flag (unused by the datapath) |
| `CRC_EN` | `1` | FCS on: TX appends it; RX checks it, strips it and applies the frame-size limits |
| `RX_FIFO_DEPTH` | `64` | RX FIFO entries, a power of 2 of at least 4 |
| `TX_PAD` | `1` | With `CRC_EN`: pad TX payloads shorter than 60 bytes with zeros |

The AXI-Stream receive side is `axis_rx_tdata`, `axis_rx_tvalid`, `axis_rx_tready`,
`axis_rx_tlast` and `axis_rx_tuser` (bad frame, valid with `tlast`); the transmit side is
`axis_tx_tdata`, `axis_tx_tvalid`, `axis_tx_tready` and `axis_tx_tlast`.

`gmii_tx_ce` and `gmii_rx_ce` are GMII clock enables. The TX side moves one byte on each
clock with `gmii_tx_ce` high, and `axis_tx_tready` is high only on those clocks. The RX
side samples `gmii_rxd`, `gmii_rx_dv` and `gmii_rx_er` only when `gmii_rx_ce` is high.
**Tie both high for GMII.** A slower PHY pulses them once per byte. The RX side then also
needs a strobe with `gmii_rx_dv` low to end a frame, and the IFG becomes 12 TX strobes.
The 10BASE-T PHY in
[`peripheral/pmod/iCESugar_ethernet`](../peripheral/pmod/iCESugar_ethernet/README.md)
pulses both once every 800 ns. The RX FIFO's read side, the AXI-Stream receive port and
MDIO run on every clock.

The MDIO pad is split into `mdio_i`, `mdio_o` and `mdio_oe` for a tri-state buffer at the
top level, with a pull-up on the board or in the pad:

```systemverilog
assign mdio   = mdio_oe ? mdio_o : 1'bz;   // inout to the PHY
assign mdio_i = mdio;
```

The management controls are `mdio_start`, `mdio_write`, `mdio_phy_addr[4:0]`,
`mdio_reg_addr[4:0]` and `mdio_wdata[15:0]` (sampled with `mdio_start`), and `mdio_rdata`
and `mdio_busy`. (Before `BUG-068` the port was a single `inout mdio`, never driven.)

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ethernet_mac.sv` | `ethernet_mac` | Implemented MAC datapath |

No external PHY implementation is included. Vivado synthesis of the defaults before
`BUG-068` (no padding, underrun handling or MDIO master): 216 LUTs (14 as distributed RAM
for the FIFO) and 176 registers. Not re-synthesised since: by count, the new logic adds
about 100 registers (the 64-bit MDIO shift register, read data, counters and flags).

## Verification

`hvl/ethernet_mac_tb.sv` runs two environments, one with the FCS (64-entry FIFO) and one
without (16-entry FIFO). Each pairs the MAC with a GMII monitor and scoreboard, a GMII frame
driver, an AXI-Stream source and an AXI-Stream sink with programmable backpressure:

- TX frames at the length boundaries (1, 59, 60, 64, 1500, 1514 bytes) against a reference
  CRC-32, with CRC_EN the short ones padded to 60, the 13-byte gap after back-to-back
  frames, and 30 random frames with the source idle between them;
- TX underruns after 15 bytes and after 1: the frame so far and one `tx_er` byte, the rest
  never sent, the next frame whole;
- RX frames at the size boundaries (64, 65, 1517 and 1518 bytes with the FCS; 1, 60 and
  1514 without), runt and oversize frames, VLAN-tagged 1522-byte frames (good) against a
  1523-byte tagged and a 1522-byte untagged one (bad), flipped payload and FCS bits, a
  GMII receive error, a preamble without an SFD, and back-to-back frames 12 bytes apart;
- RX under random backpressure (frames that fit the FIFO all arrive good), under sustained
  backpressure (`tready` one cycle in eight: frames that fit arrive good, every frame
  delivered with `tuser` clear equals the next sent ones in order, and the rest are marked
  bad), with `tready` held low (one frame marked bad, two dropped whole), and the recovery
  after each;
- MDIO against a Clause 22 PHY model that answers after MDC rising edges with a random
  delay: a write read back, a preset register, an absent PHY (`0xFFFF`), a start while busy
  ignored and 12 random operations, with no bus contention, `mdio_o` never changing as MDC
  rises, 64-clock MDC half periods and every frame well formed;
- throughout, an AXI-Stream protocol monitor (a beat offered and not taken stays offered and
  unchanged; `tuser` only with `tlast`), and `gmii_tx_er` only with `gmii_tx_en`.

`make verilator_all`: 59 PASS, 0 FAIL (Verilator 5.052) before `BUG-068`; the padding,
underrun, VLAN and MDIO checks (T14-T16, T2's padding) have not been run yet. A Python cycle
model of the new TX and MDIO logic ([`tools/mac_cycle_model.py`](tools/mac_cycle_model.py)) (400 frames per configuration with random underruns; 60
MDIO frames against a Clause 22 PHY with random response delays) matches independent
expectations, and catches seeded faults in the padding threshold and CRC, the `tx_er` byte,
the discard, the turnaround release and the MDC edge used. Each of these RTL faults fails
checks: the last FCS byte sent with `tx_en` low, the gap counter left stale without the FCS
(33-byte gaps), the FCS check disabled, and the FIFO's reserved last-beat entry removed.

`make xilinx_all` (Vivado 2024.2 xsim), 2026-12-05: **87 PASS, 0 FAIL**, both
before and after the GMII clock enables were added (the bench ties them high). This run
includes the padding, underrun, VLAN and MDIO checks. The enables themselves, at one
strobe per 80 clocks, are exercised by the iCESugar_ethernet bench, and by its board
test.

**On hardware:** on 2026-12-05 the MAC carried ARP, ping and UDP traffic between a PC
and the ZedBoard through the 10BASE-T PHY in `iCESugar_ethernet`: 150 / 150 pings of up
to 1514-byte frames, with no bad frames at either end.

## Known Issues / TODO

- After a TX underrun the MAC waits for the frame's `tlast`; a source that never sends it
  holds the transmitter.
- MDIO is Clause 22 only (no Clause 45 frames) and MDC is fixed at `clk` / 128.
- No TX or RX statistics counters, pause frames or address filtering.
