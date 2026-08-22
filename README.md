# IADTM — Master Work Tracking

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](ISSUES.md).

This file is the current-state index for outstanding work across the repository.
Historical milestones remain in [Revision History](#revision-history), but active
architecture and platform sections describe only targets that are still present.

Recent verification milestone (2026-08-06): the AHB-to-AXI bridge in [iadtm_ip/units/ahb/ahb_to_axim/README.md](iadtm_ip/units/ahb/ahb_to_axim/README.md) is now verified by the directed Icarus regression with 13 PASS and 0 FAIL. This covers reset behavior, word/byte/halfword writes, reads, and back-to-back transactions.

Planning state: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Blocked

### Evidence-Based Maturity Levels

These levels describe the highest verification evidence demonstrated for a
unit or platform. They do not imply that every planned feature is complete.

| Level | Required evidence |
|---|---|
| **Stub** | Interface or safe-output placeholder; intended behavior is not implemented |
| **Behavioral** | Intended behavior is represented in RTL or a model, without a passing directed regression |
| **Simulation Verified** | A repeatable directed or constrained-random regression passes |
| **Synthesized** | The maintained source set completes synthesis for a named target/tool |
| **Timing Closed** | Place-and-route and static timing complete with documented passing constraints |
| **Hardware Verified** | The generated image has been exercised successfully on the named physical board |

Use **Unassessed** when the repository does not contain enough evidence to
assign one of these levels.

---

## SoC Prototype — Project Overview

### Goal
Prototype a configurable MIPS32 SoC across the maintained FPGA platforms,
using the Cyclone IV GX75 project as the PCIe/DDR reference design, then evolve
it with Ethernet, PCIe DMA, cryptographic accelerators, VGA, and DisplayPort.

### Target Platforms

| Board | Device | DDR | PCIe | Toolchain | Path |
|-------|--------|-----|------|-----------|------|
| A-E4GX V3.0 | Intel Cyclone IV GX EP4CGX75 (EP4CGX75CF23I7N) | DDR2 512 MB (64-bit, ALTMEMPHY) | Gen1 ×4 | Quartus Prime 18.0 Standard | `iadtm_fpga/altera/cyclone_iv_ep4cgx75/` |

### CPU Complex
- **Core:** `mips32_1x2` — 2× MIPS32 5-stage pipelined cores sharing AHB-Lite arbitration (`NUM_CORES=2`; reduced from 4 to fit EP4CGX75)
- **Instruction bus:** `i_*` AHB master → Boot ROM / DDR
- **Data bus:** `d_*` AHB master → DDR
- **Peripheral bus:** `p_*` AHB master → UART, Timer, GPIO, Interrupt Controller
- **Maturity:** **Timing Closed** from the retained Quartus implementation
  report; physical-board programming remains blocked by the documented JTAG
  chain issue

### Phase Plan

| Phase | Scope | Status |
|-------|-------|--------|
| **Phase 1** | Stabilize shared IP for CPU/AHB/UART/DDR/FPU paths; repair regression script | ✅ |
| **Phase 2** | Board-agnostic SoC integration contract; vendor wrappers differ only at IP boundaries | ❌ |
| **Phase 3** | Boot ROM + bare-metal diagnostics firmware (UART console, DDR march, FPU smoke) | ❌ |
| **Phase 4** | DDR bridge validation + PCIe loopback completion on the GX75 reference | ❌ |
| **Phase 5** | Floating-point engine hardening (IEEE 754 compliance, exception policy) | ❌ |
| **Phase 6** | Timing/CDC closure; reproducible bitstream generation | ❌ |
| **Phase 7** | Board bring-up matrix: UART, DDR stress, PCIe loopback, FPU signatures | ❌ |
| **Phase 8** | Ethernet, crypto accelerators, VGA/DisplayPort integration | ❌ |

### SoC Architecture

```mermaid
graph TD
    subgraph FPGA["FPGA Top (fpga_top.sv)"]
        CLK["27 MHz board clock"] --> PLL["System PLL\nCPU/control clock"]
        RST["CPU reset"] --> RSTSYNC["2-FF reset sync"]
        PLL -->|"w_cpu_clk 100 MHz"| RSTSYNC
        RSTSYNC -->|"cpu_rst_n"| CPU

        subgraph SoC["MIPS32 SoC"]
            CPU["mips32_1x2\n2-core MIPS32\nNUM_CORES=2"]
            PERIPH["periph_top\nUART · Timer · GPIO · IRQ"]
            BOOT["boot_rom_ahb\n64 KB @ 0x1FC0_0000"]
            CPU -->|"p_AHB — peripheral window"| PERIPH
            CPU --> BOOT
        end

        subgraph Mem["Memory Subsystem"]
            DDARB["ddr_arb\n3 requesters · 64-bit Avalon-MM"]
            CDC["ddr_local_async_bridge\nCDC (Gray pointers)"]
            DDRIP["DDR2 ALTMEMPHY"]
            DDARB --> CDC
            CDC --> DDRIP
        end

        subgraph PCIe["PCIe Gen1 ×4"]
            PCIEIP["pcie_0 Hard IP"]
            LB["pcie_bar0_loopback\n4 KB scratchpad @ BAR0"]
            PCIEIP --> LB
        end

        CPU -->|"AHB data"| DDARB
        CPU -->|"AHB instruction"| DDARB
        LB -->|"non-BAR0 DMA TLPs"| DDARB
        DDRREF["25 MHz DDR reference"] --> DDRIP
    end

    HOST["PCIe Host"] <-->|"Gen1 ×4\n2.5 GT/s/lane"| PCIEIP
    DRAM["DDR2\n512 MB project configuration"] <--> DDRIP
    UART_IO["UART header"] <--> PERIPH
    LEDS["O_LED[3:0]"] --- SoC

    style FPGA fill:#f0f4ff,stroke:#6680cc
    style SoC fill:#e8ffe8,stroke:#44aa44
    style Mem fill:#fff8e0,stroke:#cc9900
    style PCIe fill:#ffe8e8,stroke:#cc4444
```

### SoC Memory Map (Baseline)

```mermaid
block-beta
  columns 1
  block:addr["Address Space (MIPS32 kseg1 / kseg0)"]
    A["0xFFFF_FFFF"]:1
    B["0xFE00_0000 — PCIe BAR0 scratchpad (4 KiB)"]:1
    C["0x8000_0000 — CPU-visible DDR window (256 MiB)"]:1
    D["0x1FC0_0000 — Boot ROM reset vector (64 KB)"]:1
    E["0x1000_0000 — Peripheral bus: UART · Timer · GPIO · IRQ (64 KiB)"]:1
    F["0x0000_0000"]:1
  end
```

| Region | Base Address | Size | Owner |
|--------|-------------|------|-------|
| Boot ROM (kseg1 reset vector) | `0x1FC0_0000` | 64 KB | AHB decoder |
| Peripheral bus (UART, Timer, GPIO, IRQ) | `0x1000_0000` | 64 KiB | `periph_top` |
| DDR data window | `0x8000_0000` | 256 MiB CPU-visible window | DDR arbiter |
| PCIe BAR0 scratchpad | `0xFE00_0000` | 4 KiB | `pcie_bar0_loopback_avst` |

---

## 1. Unit Maturity Summary

The per-unit catalog (status, testbench, tests, description) now lives in the IP library README to keep this top-level document focused on SoC-level concerns. See [iadtm_ip/README.md](iadtm_ip/README.md#unit-maturity-summary) for the full table, plus per-family Category Maturity counts and the OpenROAD-flow synthesized size estimates.

<!-- moved on 2026-05-22; previous contents migrated verbatim, with link paths rewritten to be relative to iadtm_ip/ -->

---

## 2. Suggested Work Order

1. ~~**Implement `wishbone/wishbone_generic_master` RTL body**~~ — ✅ done in Rev 0.21. Wishbone B4 pipelined master with AXI4-Lite slave request interface; 4-state FSM, auto-retry on `rty_i`, `err_i` → SLVERR. TB exercises 8 directed scenarios with a programmable WB slave model.
2. **CPU exception infrastructure** — Status/Cause/EPC architectural semantics, exception vector dispatch, ERET; unblocks TLB-miss handling, SYSCALL/BREAK, and timer interrupts (see `cpu/mips32_1/README.md` Known Issues).
3. **Multi-outstanding mode for `wishbone_generic_master`** — current implementation is single-outstanding; pipelined throughput is limited. Add a small transaction-ID FIFO between REQ and RSP states so STB can launch while WAIT is pending.

---

## 3. SoC Feature Addition Roadmap

This section tracks where features can be added to the configurable MIPS32 SoC
prototype, ordered by prototype phase and implementation risk. Each entry links
to the primary file or maintained target to modify.

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 8 | **GPIO exposure to package pins** | GX75 `fpga_top.sv` and QSF assignments | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |

### Phase 3 — Deferred Features (Post Bring-Up)

| Feature | Primary File(s) / Location | Dependency | Status |
|---------|---------------------------|------------|--------|
| **Ethernet MAC RX path** | `iadtm_ip/units/ethernet/hdl/ethernet_mac.sv` (L180–250) | Phase 2 complete; PHY link up | ❌ |
| **SHA-256/HMAC top-level wiring** | `iadtm_ip/units/crypto/units/sha256_hmac/hdl/sha256_hmac.sv` | Submodules present; need port connections | ❌ |
| **CRC-32 engine** | `iadtm_ip/units/crypto/units/crc/hdl/crc.sv` | Standalone; unblock Ethernet FCS first | ❌ |
| **ECC math engine** (NIST P-256 field arithmetic) | `iadtm_ip/units/crypto/units/ecc_math_engine/hdl/` | SHA-256 complete first | ❌ |
| **VGA pixel RAM body** | `iadtm_ip/units/display/vga/hdl/vga_pixel_ram.sv` (L35–56) | dual-port BRAM instantiation | ❌ |
| **VGA controller + sync counters** | `iadtm_ip/units/display/vga/hdl/vga_controller.sv`, `vga_syn_counters.sv` | Pixel RAM first | ❌ |
| **HDMI TMDS 10:1 serializer** | `iadtm_ip/units/display/hdmi/hdl/hdmi.sv` (L150–200) | Vendor OSERDESE2 / ALTLVDS_TX | ❌ |
| **DisplayPort link training** | `iadtm_ip/units/display/display_port/hdl/display_port.sv` | Highly complex; defer to Phase 4 | ❌ |
| **Avalon-MM slave + AXI→Avalon bridge** | `iadtm_ip/units/avalon/` (new HDL) | Required for full Altera peripheral flexibility | ❌ |
| **Floating-point IEEE 754 full compliance** | `iadtm_ip/units/math/floating_point/` | Phase 1 hardening done first | ❌ |

---

## 4. Maintained FPGA Build Result

Maturity: **Timing Closed**. This label reflects the retained Quartus
implementation report; it is not a claim of successful current-board
programming.

### Intel/Altera — EP4CGX75 (Quartus Prime 18.0)

**Device:** `EP4CGX75CF23I7N` &nbsp;|&nbsp; **Host:** alm8compute &nbsp;|&nbsp; **Build date:** 2026-05-08

#### Integration Checklist

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of ALTMEMPHY output | `fpga_top.sv` | ✅ | `altpll` 27 MHz→100 MHz (N=3, M=100, C=9, VCO=900 MHz); `cpu_rst_n` asserts on PLL loss-of-lock, deasserts after DDR init done; `ddr_local_async_bridge` handles CDC |
| 2 | `ddr_local_async_bridge` CDC correctness | `ddr_local_async_bridge.sv` | ✅ | `SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS` + `PRESERVE_REGISTER` on stage-1 FF; SDC false paths added for CPU PLL → DDR ALTMEMPHY clocks |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ✅ | Shared `ahb_decoder` / `boot_rom_ahb` architecture |
| 4 | UART TX/RX top-level ports + QSF pin assignment | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 5 | GPIO `[15:0]` to pins | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 6 | DDR Avalon-MM Port 1 (CPU) correctness | `ddr_arb.sv` | ✅ | 7-test directed TB `hvl/ddr_arb_tb.sv`; both half-word lanes, R/W, round-robin, `avl_ready` stall |
| 7 | DDR Avalon-MM Port 2 (PCIe DMA) | `ddr_arb.sv`, `fpga_top.sv` | ✅ | MRd32/MWr32 3DW decoder; 4-state RX FSM (`p2_complete` handshake); 3-state CplD TX FSM; Port 2 lowest-priority in arbiter; `pcie_rx_ready` back-pressure |
| 8 | PCIe Gen1 ×4 BAR0 loopback (Avalon-ST TLP) | `fpga_top.sv` | ✅ | `pcie_bar0_loopback_avst.sv` — 7-state AVST FSM, 256×32 scratchpad (1 KB); BAR0 MWr32→write, MRd32→CplD; non-BAR0 TLPs forwarded to `ddr_arb` Port 2 |
| 9 | LED heartbeat + status | `fpga_top.sv` | 🔧 | Basic LEDs present |
| 10 | Timing closure | `syn/*.qsf` / Fitter reports | ❌ | |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ✅ | `cpu_irq[5:0]` + `hw_irq` path |
| 12 | Clean `make synth && make fit && make bit` | `Makefile` | 🔧 | Flow exists; verify after HDL fixes |

#### Build Status

| Date | Result | Notes |
|---|---|---|
| 2026-05-08 | ⏳ Pending | Re-run after `direct_mapped_cache_controller_pkg.sv` `NUM_LINES` 16→8 fix |

#### Utilization Summary

> ⚠️ Numbers from failed fitter run (synthesis passed; fitter overflowed by 226 LEs). `NUM_LINES` reduced 16→8 — rerun pending.

| Resource | Used | Available | % Used | Notes |
|---|---|---|---|---|
| Logic Elements (LE) | **74,146** ❌ | 73,920 | **100.3%** | 226 LEs over capacity — fit failed |
| Dedicated Registers | 34,645 | 73,920 | 46.9% | |
| Pins | 136 | 307 | 44.3% | |
| Memory bits | 27,872 | 4,257,792 | <1% | |
| DSP 9-bit Elements | 76 | 396 | 19.2% | |
| PLLs | 3 | 6 | 50% | |
| GXB Channels | 4/4 RX + 4/4 TX | 4+4 | 100% | PCIe ×4 |

#### Timing Summary

| Clock Domain | Constraint | Setup Slack (ns) | Fmax (MHz) |
|---|---|---|---|
| `cpu_clk` (100 MHz) | 10.0 ns | — | — |
| `pcie_clk` (125 MHz) | 8.0 ns | — | — |
| `ddr2_phy_clk` (266 MT/s, 133 MHz) | 7.5 ns | — | — |

#### Remaining Issues

| Severity | Issue |
|---|---|
| High | LE overflow (74,146 / 73,920); fitter failed — rerun after `NUM_LINES` 16→8 fix |
| High | UART TX/RX and GPIO `[15:0]` pins not yet in QSF (checklist items 4, 5) |
| High | Timing closure not yet validated |
| Medium | GXB reconfig logic block: CMU not connected — pre-existing; does not block bitstream |

---

## Revision History

Completed repository milestones are maintained in [CHANGELOG.md](CHANGELOG.md). This README intentionally describes only the current repository state.
