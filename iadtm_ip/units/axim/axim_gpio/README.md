# axim_gpio

**Unit path:** `iadtm_ip/units/axim/axim_gpio`

## Overview

AXI4-Lite slave GPIO controller (`gpio_controller`). Provides memory-mapped register access over AXI4-Lite to a set of general-purpose I/O pins. Supports configurable pin count and AXI data/address widths.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/gpio_controller.sv` | `gpio_controller` | **Complete** |

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N`       | 8       | GPIO pin count |
| `A`       | 32      | AXI address width in bits |
| `D`       | 32      | AXI data width in bits |

---

## Port Map

### Global Signals

| Port   | Dir | Width | Description |
|--------|-----|-------|-------------|
| `clk`  | in  | 1     | Clock |
| `rstn` | in  | 1     | Active-low synchronous reset |

### AXI4-Lite Write Address Channel

| Port            | Dir | Width     | Description |
|-----------------|-----|-----------|-------------|
| `s_axi_awvalid` | in  | 1         | Write address valid |
| `s_axi_awready` | out | 1         | Write address ready |
| `s_axi_awaddr`  | in  | `[A-1:0]` | Write address |

### AXI4-Lite Write Data Channel

| Port           | Dir | Width       | Description |
|----------------|-----|-------------|-------------|
| `s_axi_wvalid` | in  | 1           | Write data valid |
| `s_axi_wready` | out | 1           | Write data ready |
| `s_axi_wdata`  | in  | `[D-1:0]`   | Write data |
| `s_axi_wstrb`  | in  | `[D/8-1:0]` | Write byte strobes |

### AXI4-Lite Write Response Channel

| Port           | Dir | Width | Description |
|----------------|-----|-------|-------------|
| `s_axi_bvalid` | out | 1     | Write response valid |
| `s_axi_bready` | in  | 1     | Write response ready |
| `s_axi_bresp`  | out | 2     | Write response (`2'b00` = OKAY) |

### AXI4-Lite Read Address Channel

| Port            | Dir | Width     | Description |
|-----------------|-----|-----------|-------------|
| `s_axi_arvalid` | in  | 1         | Read address valid |
| `s_axi_arready` | out | 1         | Read address ready |
| `s_axi_araddr`  | in  | `[A-1:0]` | Read address |

### AXI4-Lite Read Data Channel

| Port           | Dir | Width     | Description |
|----------------|-----|-----------|-------------|
| `s_axi_rvalid` | out | 1         | Read data valid |
| `s_axi_rready` | in  | 1         | Read data ready |
| `s_axi_rdata`  | out | `[D-1:0]` | Read data |
| `s_axi_rresp`  | out | 2         | Read response (`2'b00` = OKAY) |

### GPIO

| Port       | Dir | Width     | Description |
|------------|-----|-----------|-------------|
| `gpio_in`  | in  | `[N-1:0]` | GPIO input pins |
| `gpio_out` | out | `[N-1:0]` | GPIO output values |
| `gpio_oe`  | out | `[N-1:0]` | GPIO output enable (`1` = drive output, `0` = input) |

---

## Register Map

| Offset | Name            | Access | Description |
|--------|-----------------|--------|-------------|
| `0x00` | `OUTPUT_DATA`   | R/W    | GPIO output data. Byte-lane strobes honoured on write. |
| `0x04` | `OUTPUT_ENABLE` | R/W    | GPIO direction register. `1` = output, `0` = input. |
| `0x08` | `INPUT_STATUS`  | RO     | Reads back current state of `gpio_in[N-1:0]`. Writes silently ignored. |

---

## Write Protocol

The AW and W channels are latched independently; the register write commits when both `aw_done` and `w_done` are set. `awready` and `wready` are re-asserted after the write response is accepted.

---

## Read Protocol

Single-cycle response: address accepted and data returned in one transaction. `arready` deasserts on acceptance and re-asserts after the read data handshake.

---

## Verification

| File | Status | Description |
|------|--------|-------------|
| `hvl/gpio_controller_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

### Test Cases

| Test | Description |
|------|-------------|
| **T1** | Reset — confirm `awready`/`wready` deasserted then reasserted after release |
| **T2** | Write `OUTPUT_DATA` (`0x00`) then read back; verify round-trip |
| **T3** | Write `OUTPUT_ENABLE` (`0x04`); verify `gpio_oe` reflects written value |
| **T4** | Write `OUTPUT_DATA`; verify `gpio_out` output pin drives the written value |
| **T5** | Drive `gpio_in`; read `INPUT_STATUS` (`0x08`); verify read-back matches |
| **T6** | Byte-strobe partial write (`wstrb=4'b0001`) to `OUTPUT_DATA`; verify only byte 0 changes |

---

## Known Issues / TODO

- [ ] `INPUT_STATUS` (`0x08`) reads `gpio_in` directly — no synchronizer. If `gpio_in` is asynchronous to `clk`, a two-stage synchronizer should be added upstream.
