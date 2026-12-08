# VGA

**Unit path:** `iadtm_ip/units/display/vga`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Hardware status

**Hardware Verified** (`vga_syn_counters`): it times the ZedBoard board shell's 640 x 480 VGA output, test patterns shown on a monitor on 2026-12-04 ([ZedBoard README](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/README.md), CHANGELOG 2.50), and the ML505's CH7301C DVI transmitter (`ch7301c_dvi_tx`), which the NES and SMS images run on. `vga_controller` and `vga_pixel_ram` have not been recorded on hardware.

## Overview

VGA display controller. Contains a VGA sync counter module and a pixel RAM, plus a UVM
testbench package with a BMP sequence item. Core RTL is now implemented for
`vga_controller`, `vga_syn_counters`, and `vga_pixel_ram`.

---

## Block Diagram

```mermaid
graph TB
    CPU["CPU/DMA<br/>(Framebuffer Write)"] -->|i_fb_wr_en<br/>i_fb_wr_addr<br/>i_fb_wr_data| VGA["vga_controller<br/>(Top-level)"]
    RGB["RGB Input<br/>(Passthrough)"] -->|i_red, i_green<br/>i_blue| VGA
    CLK["i_clk<br/>i_rst_n"] -->|Clock & Reset| VGA
    
    VGA --> HC["vga_syn_counters<br/>(Sync Generator)"]
    HC -->|h_count, v_count| MUXLOG["Mux Logic<br/>& Registering"]
    HC -->|h_sync, v_sync<br/>active_video| MUXLOG
    
    VGA --> RAM["vga_pixel_ram<br/>(Dual-Port)"]
    MUXLOG -->|Read Address| RAM
    RAM -->|Registered<br/>RGB Data| MUXLOG
    
    MUXLOG -->|o_vga_r, o_vga_g, o_vga_b| VGAOUT["VGA Output"]
    MUXLOG -->|o_hsync, o_vsync<br/>o_vga_sync, o_vga_blank| VGAOUT
    MUXLOG -->|o_vga_clock| VGAOUT
    
    style HC fill:#e1f5ff
    style RAM fill:#fff3e0
    style VGAOUT fill:#f3e5f5
```

---

## Timing Diagram: Horizontal Sync & Blanking

```wavedrom
{
  signal: [
    { name: "Pixel Clock",     wave: "p................"},
    { name: "h_count",         wave: "x3.3.3.3.3.3.3.3.3", data: ["0-639","640-655","656-751","752-799","0-639"] },
    { name: "h_blank",         wave: "0.1.1.1.0.......", phase: 0 },
    { name: "h_sync_raw",      wave: "0.0.1.0.0.......", phase: 0 },
    { name: "h_sync(POL=0)",   wave: "1.1.0.1.1.......", phase: 0 },
    { name: "active_video",    wave: "1.0.0.0.1.......", phase: 0 }
  ],
  head: {
    text: "Horizontal Timing (640×480 @ 60 Hz): H_TOTAL=800",
    tick: 0
  },
  foot: {
    text: "Active=640 | FP=16 | Sync=96 | BP=48 pixels",
    tick: 0
  }
}
```

---

## Timing Diagram: Vertical Sync & Blanking

```wavedrom
{
  signal: [
    { name: "Line Clock",      wave: "p............."},
    { name: "v_count",         wave: "x4.4.4.4.4.....", data: ["0-479","480-489","490-491","492-524","0-479"] },
    { name: "v_blank",         wave: "0.1.1.1.0.....", phase: 0 },
    { name: "v_sync_raw",      wave: "0.0.1.0.0.....", phase: 0 },
    { name: "v_sync(POL=0)",   wave: "1.1.0.1.1.....", phase: 0 },
    { name: "active_video",    wave: "1.0.0.0.1.....", phase: 0 }
  ],
  head: {
    text: "Vertical Timing (640×480 @ 60 Hz): V_TOTAL=525",
    tick: 0
  },
  foot: {
    text: "Active=480 | FP=10 | Sync=2 | BP=33 lines",
    tick: 0
  }
}
```

---

## Timing Diagram: Framebuffer Read Path (Multi-Cycle Pipeline)

```wavedrom
{
  signal: [
    { name: "Pixel Clock",      wave: "p.........."},
    { name: "h_count/v_count",  wave: "x5.5.5.5.5.", data: ["Valid","Valid","Valid","Valid"] },
    { name: "w_fb_fetch_en",    wave: "0.1.1.1.0.", phase: 0 },
    { name: "w_fb_rd_addr",     wave: "x2.2.2.2.2.", data: ["Addr T","Addr T","Addr T"] },
    { name: "RAM rd_data",      wave: "x.2.2.2.2.", data: ["RGB(T-1)","RGB(T)","RGB(T+1)","RGB(T+2)"] },
    { name: "o_vga_r/g/b",      wave: "x.x2.2.2.2.", data: ["---","RGB(T)","RGB(T+1)","RGB(T+2)"] }
  ],
  head: {
    text: "Framebuffer Read Path: 2-Cycle Latency (addr→RAM out→output)",
    tick: 0
  },
  foot: {
    text: "T: addr valid | T+1: RAM output appears | T+2: output stage sees pixel",
    tick: 0
  }
}
```

---

## Control Flow: Active Video Window

```mermaid
flowchart LR
    H_CNT["h_count ∈ [0, H_ACTIVE)"] -->|AND| ACTIVE["active_video = 1"]
    V_CNT["v_count ∈ [0, V_ACTIVE)"] -->|AND| ACTIVE
    
    H_OOB["h_count ≥ H_ACTIVE"] -->|Set| H_BLANK["h_blank = 1"]
    V_OOB["v_count ≥ V_ACTIVE"] -->|Set| V_BLANK["v_blank = 1"]
    
    H_BLANK -->|OR| INACTIVE["active_video = 0"]
    V_BLANK -->|OR| INACTIVE
    
    H_SYNC_ZONE["h_count ∈ [H_SYNC_START, H_SYNC_END)"] -->|Generate| H_SYNC["h_sync pulse"]
    V_SYNC_ZONE["v_count ∈ [V_SYNC_START, V_SYNC_END)"] -->|Generate| V_SYNC["v_sync pulse"]
    
    style ACTIVE fill:#c8e6c9
    style INACTIVE fill:#ffccbc
    style H_SYNC fill:#bbdefb
    style V_SYNC fill:#f8bbd0
```

---



| Signal | Driven by | Description |
|--------|-----------|-------------|
| `h_count` | `vga_syn_counters` | Horizontal pixel counter; increments each clock until `H_TOTAL-1`, then wraps to 0 |
| `v_count` | `vga_syn_counters` | Vertical line counter; increments once per line when `h_count` wraps, then wraps at `V_TOTAL-1` |
| `h_sync` | `vga_syn_counters` | Horizontal sync pulse; active between `H_SYNC_START` and `H_SYNC_END` (polarity set by `H_POL`) |
| `v_sync` | `vga_syn_counters` | Vertical sync pulse; active between `V_SYNC_START` and `V_SYNC_END` (polarity set by `V_POL`) |
| `h_blank` | `vga_syn_counters` | High when `h_count ≥ H_ACTIVE` (outside active pixel area) |
| `v_blank` | `vga_syn_counters` | High when `v_count ≥ V_ACTIVE` (outside active line area) |
| `active_video` | `vga_syn_counters` | High only when both `h_blank=0` and `v_blank=0` (pixel is in active display region) |

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/vga_controller.sv` | `vga_controller` | **Implemented** | Instantiates sync counters + framebuffer RAM, outputs timed VGA signals |
| `hdl/vga_syn_counters.sv` | `vga_syn_counters` | **Implemented** | H/V counters with sync, blanking, and active-video outputs |
| `hdl/vga_pixel_ram.sv` | `vga_pixel_ram` | **Implemented** | Dual-port pixel RAM with write port and registered read port |

---

## Module: `vga_pixel_ram`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `MAX_WIDTH` | 640 | Frame width in pixels |
| `MAX_HEIGHT` | 480 | Frame height in pixels |

Ports: `clk`, `rst_n`, `wr_en`, `wr_addr`, `wr_data`, `rd_addr`, `rd_data`.

---

## Intended VGA Timing (640×480 @ 60 Hz)

| Parameter | Value |
|-----------|-------|
| Pixel clock | 25.175 MHz |
| H total | 800 pixels |
| H sync pulse | 96 pixels |
| H back porch | 48 pixels |
| H active | 640 pixels |
| V total | 525 lines |
| V sync pulse | 2 lines |
| V back porch | 33 lines |
| V active | 480 lines |

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/sequence_items/bit_map_sequence_item.svh` | **Fixed** | UVM sequence item for BMP headers; rewritten with correct fields, `ifndef` guard, 8+ constraints, `do_copy`/`do_compare`/`convert2string` |
| `hvl/vga_hvl_pkg.sv` | Present | UVM package for VGA verification environment |
| `hvl/vga_controller_tb.sv` | Present (state unknown) | `vga_controller` testbench |
| `hvl/vga_syn_counters_tb.sv` | **Passing** | The bench `make verilator_all` runs: `vga_syn_counters` after reset, counter wrap, horizontal and vertical blanking and sync windows, `active_video` at the window edges, and the counters clearing on reset (25 checks under Verilator 5.052). Ends with `$fatal` on a failure or timeout. |

---

## Pixel Clock Source Strategy

`vga_controller` accepts an external `clk` input — it does **not** instantiate a PLL.
The correct pixel clock must be generated upstream and routed in:

| Resolution | Refresh | Required pixel clock | FPGA strategy |
|------------|---------|----------------------|---------------|
| 640×480    | 60 Hz   | **25.175 MHz**       | Xilinx MMCM/PLL: use `CLKOUT0` with `CLKFBOUT_MULT=20`, `CLKOUT0_DIVIDE=40` off a 50 MHz ref (exact: 25.000 MHz; ≈0.7% error — within monitor tolerance) |
| 800×600    | 60 Hz   | **40.000 MHz**       | PLL divide of 100 MHz ref ÷ 2.5 — use MMCM fractional divider |
| 1024×768   | 60 Hz   | **65.000 MHz**       | PLL: 650 MHz VCO ÷ 10 off 100 MHz ref |

**Decision (IADTM boards):**
- **Xilinx XC7K70T** (Kintex-7): Use `MMCME2_BASE` or `PLLE2_BASE`; feed 200 MHz system clock, configure for 25.175 MHz pixel clock output. Connect `CLKOUT0` → `vga_controller.clk`.
- **Altera EP4CGX75** (Cyclone IV GX): Use Altera PLL (`altpll`); configure for 25.175 MHz output. Connect PLL `c0` → `vga_controller.clk`.

A PLL wrapper for each board target is to be instantiated at the top level, not inside `vga_controller`, so the controller stays board-agnostic.

---

## Synthesis Results (Sky130 HD, Typical Corner)

**Technology:** `sky130_fd_sc_hd` (StandardCell Library, High Density)  
**Corner:** Typical (`tt_025C_1v80`)  
**Tool:** legacy ASIC flow with Yosys 0.64 + ABC

### Synthesis Utilization (Post-ABC)

| Metric | Value |
|--------|-------|
| **Total Cells** | 140 |
| **Sequential Cells (DFF/LATCH)** | 23 (`dfrtp_1`: 22, `dfstp_2`: 1) |
| **Combinational Cells** | 117 |
| **Total Area (µm²)** | 1168.6208 |
| **Sequential Area (µm²)** | 576.8032 (49.36%) |

---

## Static Timing Analysis (STA)

**Clock:** `i_clk`  
**Frequency:** 25.175 MHz (1 / 39.721 ns)  
**Tool:** OpenROAD STA (OpenSTA engine)

### Timing Summary

| Path Type | Slack (ns) | TNS (ns) | Status |
|-----------|-----------|---------|--------|
| Setup (Max Delay) | 37.89 | 0.00 | MET |
| Hold (Min Delay) | -0.30 | -6.65 | VIOLATED (asynchronous reset removal path) |

Notes:
- STA run used `i_clk` period = 39.721 ns (25.175 MHz), library corner `tt_025C_1v80`.
- Intra-clock `i_clk` min path is positive (0.329 ns slack). The reported min violation is on asynchronous reset removal, not on the synchronous data path.

---

## Revision History

All issues have been resolved. See revision history below for implementation details.

| Hash | Date | Issues Resolved | Notes |
|------|------|-----------------|-------|
| `cdc4571e` | 2026-10-13 | Block-RAM inference | `vga_pixel_ram.sv`: neither the memory nor its read register is reset any more, so Vivado and Quartus map the framebuffer to block RAM; with the asynchronous reset it became 9.2 million registers at 640x480. Reset now only qualifies the write enable. `vga_controller` gates the pixel outputs with its own delayed active-video flag, so its outputs are unchanged. |
| `48aa80ae` | 2026-06-15 | T1, T2, T5, T6 | Add `vga_hvl_pkg.sv` (UVM package integration) and `vga_controller_tb.sv` (framebuffer testbench with write/read/sync/reset tests). Closes all remaining known issues. |
| `6edb21ed` | 2026-04-30 | T1, T2, T3 | Implement VGA sync counters, pixel RAM, and controller HDL modules. All core RTL complete with CODING_STANDARDS compliance. |
| `f746aaf5` | 2026-04-30 | T4 | Rewrite `bitmap_sequence_item.svh` with proper BMP constraints, do_copy/do_compare/convert2string UVM methods. |
| `a8aa2938` | 2026-04-01 | Refactor | Lowercase directory/file names for display units (part of codebase standardization). |

**Legend:**
- **T1:** Framebuffer write interface and RAM integration
- **T2:** Framebuffer read path and pixel output routing
- **T3:** Sync pulse generation and timing verification
- **T4:** UVM sequence items and verification infrastructure
- **T5:** Active video blanking region logic
- **T6:** Reset and initialization behavior
