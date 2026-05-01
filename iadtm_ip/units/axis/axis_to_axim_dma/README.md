# axis_to_axim_dma

**Unit path:** `iadtm_ip/units/axis/axis_to_axim_dma`

## Overview

An AXI-Stream to AXI4 Memory-Mapped DMA bridge. Accepts streaming data on an AXI-Stream
slave interface and writes it in bursts to memory via an AXI4 master interface.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_axim_dma.sv` | `AXISToAXIM` | **Present** (alias `axis_to_axim_dma` also used in testbench) |

---

## Module: `AXISToAXIM` / `axis_to_axim_dma`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI` | 1 | AXI ID width |
| `AXA` | 32 | AXI address width |
| `AXL` | 8 | Burst length width |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width |
| `AXC` | 3 | Cache flags width |
| `AXD` | — | Data width (set at instantiation) |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |

### Interface

- **AXI-Stream slave** (`s_axis_*`): clk, rstn, tdata, tvalid, tready, tlast
- **AXI4 master** (`m_axim_*`): full AW/W/B/AR/R channel signals

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/axis_to_axim_dma_tb.sv` | **Complete** | Fixed during this audit; adds AXI4 slave model, 4-burst DMA test with back-pressure-aware AXI-Stream feeding |

Testbench covers:
- 4-burst DMA sequence with streaming input data
- AXI4 slave model (AW/W/B channel handshake)
- Back-pressure testing via `m_axim_wready`
- Pass/fail $display messages

---

## Known Issues / TODO

- [ ] Add directed test for `tlast` handling — verify DMA completes when stream ends.
- [ ] Verify module name consistency: file vs. module declaration uses `AXISToAXIM` while testbench comments reference `axis_to_axim_dma`.
- [ ] Add `AR`/`R` channel test if the DUT supports read-back.
