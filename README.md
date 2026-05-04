# IADTM — Master Work Tracking

This file is the single source of truth for outstanding work across the repository.
It is updated after each batch of commits and reflects the state **after** the most
recent set of commits (`questa_all` Makefile targets, CRLF/line-ending fixes, and
CI executable-bit hardening).

Legend: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Buggy

---

## Revision History

| Rev | Date | Author | Summary | Scope |
| --- | --- | --- | --- | --- |
| 0.1 | 2026-05-01 | — | Initial master work-tracking baseline; P0 compile errors catalogued | All units |
| 0.2 | 2026-05-01 | — | Added 4-core MIPS SoC prototype roadmap; board integration checklists for Xilinx XCK70T and Altera EP4CGX75; feature-addition priority matrix | `README.md`, SoC plan |
| 0.3 | 2026-05-04 | — | Add `questa_all` simulation target to 28 unit Makefiles | All unit Makefiles |
| 0.4 | 2026-05-04 | — | Fix CRLF corruption in shell scripts; enforce `eol=lf` in `.gitattributes` for build infrastructure; mark `check_sanity.sh` / `check_unit_contract.sh` executable | `.gitattributes`, `tools/*.sh`, `iadtm_ip/Makefile` |

> **How to update:** Add one row per commit-batch or milestone. Reference the PR/commit SHA in the Summary column when available.

---

## SoC Prototype — Project Overview

### Goal
Prototype a **4-core MIPS32 SoC** on two PCIe FPGA carrier cards simultaneously, then evolve that prototype into a full SoC with Ethernet, PCIe DMA, DDR, cryptographic accelerators, VGA, and DisplayPort.

### Target Platforms

| Board | Device | DDR | PCIe | Toolchain | Path |
|-------|--------|-----|------|-----------|------|
| HVS HYVISION PCIe-OPT01 | Xilinx Kintex-7 XC7K70T | DDR2 256 MB (32-bit, MIG) | Gen2 ×4 | Vivado 2023.2 | `iadtm_fpga/Xilinx/XCK70T/` |
| Cyclone IV GX EP4CGX75 | Intel/Altera EP4CGX75CF23I7N | DDR2 512 MB (64-bit, ALTMEMPHY) | Gen1 ×4 | Quartus Prime 18.0 | `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/` |

### CPU Complex
- **Core:** `mips32_1x4` — 4× MIPS32 5-stage pipelined cores sharing AHB-Lite arbitration
- **Instruction bus:** `i_*` AHB master → Boot ROM / DDR
- **Data bus:** `d_*` AHB master → DDR
- **Peripheral bus:** `p_*` AHB master → UART, Timer, GPIO, Interrupt Controller
- **Status:** RTL complete (Rev 0.5); integration-level simulation not yet run

### Phase Plan

| Phase | Scope | Status |
|-------|-------|--------|
| **Phase 1** | Stabilize shared IP for CPU/AHB/UART/DDR/FPU paths; repair regression script | ❌ |
| **Phase 2** | Board-agnostic SoC integration contract; vendor wrappers differ only at IP boundaries | ❌ |
| **Phase 3** | Boot ROM + bare-metal diagnostics firmware (UART console, DDR march, FPU smoke) | ❌ |
| **Phase 4** | DDR bridge validation + PCIe loopback completion on both boards | ❌ |
| **Phase 5** | Floating-point engine hardening (IEEE 754 compliance, exception policy) | ❌ |
| **Phase 6** | Timing/CDC closure; reproducible bitstream generation | ❌ |
| **Phase 7** | Board bring-up matrix: UART, DDR stress, PCIe loopback, FPU signatures | ❌ |
| **Phase 8** | Ethernet, crypto accelerators, VGA/DisplayPort integration | ❌ |

### SoC Memory Map (Baseline)

| Region | Base Address | Size | Owner |
|--------|-------------|------|-------|
| Boot ROM (kseg1 reset vector) | `0x1FC0_0000` | 64 KB | AHB decoder |
| Peripheral bus (UART, Timer, GPIO, IRQ) | `0x1000_0000` | 256 MB | `periph_top` |
| DDR data window | `0x8000_0000` | 256 MB (Xilinx) / 512 MB (Altera) | DDR arbiter |
| PCIe BAR0 (loopback / DMA target) | `0xC000_0000` | 64 MB | PCIe endpoint |

---

## 1. Empty / Skeleton Files — Need Implementation

| Priority | Unit | File | Notes |
|----------|------|------|-------|
| P2 | `axim/axim_gpio` | `gpio_controller.sv` | Empty skeleton — implement AXI4-Lite GPIO controller |
| P2 | `display/hdmi` | `hdmi.sv` | Empty — implement TMDS encoder + serialiser |
| P2 | `display/display_port` | `display_port.sv` | Empty skeleton |
| P2 | `display/vga` | `vga_controller.sv` | Empty skeleton |
| P2 | `display/vga` | `vga_syn_counters.sv` | Bare counter registers, no module wrapper or sync logic |
| P2 | `display/vga` | `vga_pixel_ram.sv` | Port list only, no body |
| P2 | `crypto/crc` | `crc.sv` | Empty — implement CRC (choose polynomial set) |
| P2 | `crypto/sha256_hmac` | `sha256_hmac.sv` | Port list mostly empty; no sub-module connections |
| P2 | `crypto/sha256_hmac` | `sha256_hmac_w.sv` (`SHA256MAC_W`) | Empty parameter list and port list — implement message schedule |
| P3 | `avalon/avalon_memory_mapped` | — | No HDL files exist at all |
| P3 | `avalon/avalon_stream` | — | No HDL files exist at all |
| P3 | `fifo/fifo_read_buffer` | — | Placeholder files removed; HDL implementation pending (directory + files deleted) |
| P3 | `ethernet` | — | No `hdl/` directory — HVL only, no RTL |

---

## 2. Testbenches Missing — HDL Appears Functional

| Priority | Unit | Notes |
|----------|------|-------|
| P1 | `basic_combinational_logic/code/gray_code` | Encoder/decoder look complete; write encode↔decode round-trip TB |
| P1 | `basic_synchronous_logic/toggle_dff` | HDL complete; write TB for reset, toggle, no-toggle |
| P1 | `basic_synchronous_logic/DFF` | HDL complete; write TB |
| P1 | `basic_synchronous_logic/shift_register` | HDL complete; write TB |
| P2 | `axim/axim_bram` | Write TB with BRAM model: write/read round-trips, byte strobes |
| P2 | `axim/axim_fifo` | Write TB with FIFO model: AXI writes push, AXI reads pop, full/empty back-pressure |
| P2 | `axim/axim_i2c` | Write TB with I²C slave model (note: `sda` is `inout` — needs `wand` resolution) |
| P2 | `axim/axim_gpio` | Implement HDL first; then write TB |
| P2 | `axim/axim_uart` | Write TX/RX loopback TB |
| P2 | `axim/axim_spi` | Write TB with SPI slave model |
| P2 | `axim/axim_sram` | Write TB with SRAM model |
| P2 | `axis/axis_buffer` | Write TB: full throughput, back-pressure, reset behaviour |
| P2 | `axis/axis_to_fifo` | Write TB: stream→FIFO, `fifo_full` back-pressure, `tlast` handling |
| P2 | `memory/simple_dual_port_memory` | Write TB: simultaneous read/write, address collision |
| P2 | `memory/true_dual_port_memory` | Write TB: both-port concurrent access |
| P2 | `display/seven_segment` | Write TB: verify 7-seg encoding 0–F, multiplexing frequency |
| P2 | `system_controller_unit/performance_counter` | Write TB: epoch rollover, zero-event epoch, continuous event |
| P2 | `crypto/units/common` | Write combined TB for `ch`, `maj`, `ror`, `shl`, `shr` against SHA-256 test vectors |
| P3 | `math/floating_point` | Audit all 4 ops; verify DPI-C linkage to SoftFloat compiles and `init()` is called |
| P3 | `wishbone/WishboneGenericMaster` | Audit state machine completeness; write TB with WB slave stub |
| P3 | `ahb/periph_top` | Write directed AHB TB: write/read each peripheral register, verify address decode boundaries |
| P3 | `display/hdmi` | Implement HDL first |
| P3 | `display/display_port` | Implement HDL first |
| P3 | `display/vga` | Complete HDL skeletons first |
| P3 | `crypto/sha256_hmac` | Complete implementation first; then verify against NIST SHA-256 vectors |
| P3 | `crypto/crc` | Implement first; then verify with CRC-32(`"123456789"`) = `0xCBF43926` |

---

## 3. Unit Maturity Summary

| Tier | Unit | State |
|------|------|-------|
| ✅ A — Usable | `cpu/mips32_1` | Active development, UVM passing |
| ✅ A — Usable | `ahb/ahb_arbiter` | Full UVM scaffolding |
| ✅ A — Usable | `fifo/fifo_asynchronous` | Filelist fixed, functionally complete |
| ✅ A — Usable | `basic_synchronous_logic/dff` | Complete — behavioral + structural, TB registered |
| ✅ A — Usable | `basic_synchronous_logic/counter` | Complete — `counter`, `binary_behavioral_counter`, `binary_counter`, `binary_structural_counter`, `gray_code_counter`; TB present |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/two_stage_synchronizer` | Complete + TB |
| ✅ A — Usable | `basic_synchronous_logic/synchronizer/hand_shake_synchronizer` | Complete |
| ✅ A — Usable | `basic_synchronous_logic/edge_detect` | Complete + TB |
| ✅ A — Usable | `axis/axis_to_axim_dma` | TB complete |
| 🔧 B — Functional, debt | `axim/axim_uart` | HDL fixed; TB needed |
| 🔧 B — Functional, debt | `axim/axim_sram` | HDL fixed; TB needed |
| 🔧 B — Functional, debt | `axim/axim_spi` | HDL fixed; TB needed |
| 🔧 B — Functional, debt | `axim/axim_bram` | HDL present, no TB |
| 🔧 B — Functional, debt | `axim/axim_fifo` | HDL present, no TB |
| 🔧 B — Functional, debt | `axim/axim_i2c` | HDL present, no TB |
| 🔧 B — Functional, debt | `axis/axis_buffer` | HDL present, no TB |
| 🔧 B — Functional, debt | `axis/axis_to_fifo` | HDL present, no TB |
| 🔧 B — Functional, debt | `fifo/fifo_to_axis` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_bram` | HDL present, TB registered |
| 🔧 B — Functional, debt | `fifo/fifo_to_axim` | HDL present, TB registered |
| 🔧 B — Functional, debt | `memory/simple_dual_port_memory` | HDL present, no TB |
| 🔧 B — Functional, debt | `memory/true_dual_port_memory` | HDL present, no TB |
| 🔧 B — Functional, debt | `math/floating_point` | 4 ops present, DPI-C unverified |
| 🔧 B — Functional, debt | `display/seven_segment` | HDL present, no TB |
| 🔧 B — Functional, debt | `basic_synchronous_logic/toggle_dff` | HDL complete; TB needed |
| 🔧 B — Functional, debt | `basic_synchronous_logic/shift_register` | HDL complete; TB needed |
| 🔧 B — Functional, debt | `system_controller_unit` | Compile fixed; Makefile stub; subdirectory TBs needed |
| 🔧 B — Functional, debt | `system_controller_unit/clock_generator` | HDL fixed; no TB |
| 🔧 B — Functional, debt | `crypto/units/common` | All 5 primitives present, no TB |
| 🔧 B — Functional, debt | `wishbone/WishboneGenericMaster` | HDL present, completeness uncertain |
| ❌ D — Placeholder | `axim/axim_gpio` | Empty skeleton |
| ❌ D — Placeholder | `display/hdmi` | Empty |
| ❌ D — Placeholder | `display/display_port` | Empty skeleton |
| ❌ D — Placeholder | `display/vga` | Skeletons only |
| ❌ D — Placeholder | `crypto/crc` | Empty |
| ❌ D — Placeholder | `crypto/sha256_hmac` (top + W) | Empty port lists |
| ❌ D — Placeholder | `avalon/avalon_memory_mapped` | No HDL at all |
| ❌ D — Placeholder | `avalon/avalon_stream` | No HDL at all |
| ❌ D — Placeholder | `fifo/fifo_read_buffer` | Placeholder files removed; HDL implementation pending |
| ❌ D — Placeholder | `graphics/sprite_engine` | HDL stub only (`sprite_engine.sv` empty); TB present |
| ❌ D — Placeholder | `ethernet` | No `hdl/` directory |

---

## 4. Suggested Work Order

1. **Add missing testbenches for Tier B units** (Section 2, P2) — highest ROI
2. **Implement empty P2 display/VGA HDL** (Section 1) — visual demonstration value
3. **Complete `crypto/sha256_hmac`** — algorithm completeness
4. **Fill P3 placeholder units** as bandwidth allows

---

## 5. SoC Feature Addition Roadmap

This section tracks where features **can and should be added** for the 4-core MIPS SoC prototype, ordered by prototype phase and implementation risk. Each entry links to the primary file(s) to modify.

### Phase 1 — Must-Have (Bring-Up Blockers)

| Priority | Feature | Primary File(s) | Why Now | Effort | Risk | Status |
|----------|---------|----------------|---------|--------|------|--------|
| 1 | **Boot ROM: map MIPS reset vector** `0x1FC0_0000` | `iadtm_ip/units/cpu/mips32_1x4/hdl/ahb_decoder.sv` | CPU faults on reset before any code executes | ~2 h | Low | ❌ |
| 2 | **Boot ROM: replace NOP stub with UART banner + DDR probe** | `iadtm_fpga/Xilinx/XCK70T/hdl/fpga_top.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/fpga_top.sv` | No external visibility of CPU execution without this | ~4 h | Low | ❌ |
| 3 | **UART TX/RX wired to top-level ports** | Both `fpga_top.sv` above; `syn/*.xdc` / `syn/*.qsf` for pin assignments | `uart0_txd`/`uart0_rxd` exist in `periph_top` but never exit the chip | ~2 h | Low | ❌ |
| 4 | **UART RX path completion + interrupt wiring** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | RX stored but disconnected; no interactive console without this | ~3 h | Low | ❌ |
| 5 | **DDR Port 1 (CPU D-bus) stress validation** | `iadtm_fpga/Xilinx/XCK70T/hdl/ddr_arb.sv`, `iadtm_fpga/Altera/Cyclone_IV_EP4CGX75/hdl/ddr_arb.sv` | 256→32 bit width conversion corner cases untested | ~6 h | Med | ❌ |
| 6 | **Clock/reset synchronizer documentation + synchronizer insertion** | Both `fpga_top.sv` | CPU and PCIe run in independent domains; hidden metastability risk | ~3 h | Med | ❌ |

### Phase 2 — Should-Have (Full SoC Functionality)

| Priority | Feature | Primary File(s) | Why | Effort | Risk | Status |
|----------|---------|----------------|-----|--------|------|--------|
| 7 | **Interrupt controller** (timer, UART RX → CPU CP0) | New module; `iadtm_fpga/*/hdl/fpga_top.sv` | `timer0_irq` exists in `periph_top` but is unrouted to CPU | ~8 h | High | ❌ |
| 8 | **GPIO exposure to package pins** | Both `fpga_top.sv`; XDC/QSF pin files | `gpio_in` tied to 0; no debug I/O | ~3 h | Low | ❌ |
| 9 | **PCIe loopback TLP decoder + completion generator** | Both `fpga_top.sv`; `ddr_arb.sv` Port 2 | PCIe DMA port fully stubbed; needed for host-driven testing | ~14 h | High | ❌ |
| 10 | **Timer auto-reload + programmable baud rate register** | `iadtm_ip/units/ahb/periph_top/hdl/periph_top.sv` | Interval timing and alternative baud rates needed for diagnostics | ~3 h | Low | ❌ |
| 11 | **Reset sequencing controller** (MIG → PCIe → CPU) | Both `fpga_top.sv` | No explicit power-on sequencing; DDR calibration may silently fail | ~4 h | Med | ❌ |
| 12 | **AHB-to-APB bridge** | `iadtm_ip/units/apb/` (new module) | Required if >3 low-speed peripherals need APB | ~6 h | Med | ❌ |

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

## 6. Board Integration Checklist

Status key: ✅ Complete &nbsp;|&nbsp; 🔧 Partial &nbsp;|&nbsp; ❌ Not started

### Xilinx — XC7K70T (Vivado 2023.2)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of MIG `ui_clk` (MMCM) | `fpga_top.sv` | ❌ | CPU currently locked to DDR PHY clock |
| 2 | Reset synchronizer on all clock domain boundaries | `fpga_top.sv` | ❌ | |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ❌ | |
| 4 | UART TX/RX top-level ports + XDC pin assignment | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 5 | GPIO `[15:0]` to pins (debug LEDs / buttons) | `fpga_top.sv`, `syn/*.xdc` | ❌ | |
| 6 | DDR Port 1 (CPU) read/write correctness | `ddr_arb.sv` | 🔧 | Wired but untested; 256→32-bit corner cases |
| 7 | DDR Port 2 (PCIe DMA) TLP decoder | `ddr_arb.sv`, `fpga_top.sv` | ❌ | Fully stubbed |
| 8 | PCIe BAR0 memory-read/write loopback | `fpga_top.sv` | ❌ | |
| 9 | LED heartbeat + DDR/PCIe/CPU status | `fpga_top.sv` | 🔧 | Basic LEDs present; no CPU activity LED |
| 10 | Timing closure (no unconstrained clocks) | `syn/*.xdc` | ❌ | Validate after CDC insertion |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ❌ | |
| 12 | Clean `make synth && make pnr && make bit` | `Makefile`, `build.tcl` | 🔧 | Flow exists; verify after HDL fixes |

### Altera — EP4CGX75 (Quartus Prime 18.0)

| # | Item | File | Status | Notes |
|---|------|------|--------|-------|
| 1 | CPU clock independent of ALTMEMPHY output | `fpga_top.sv` | ❌ | CPU locked to DDR PHY; needs PLL stage |
| 2 | `ddr_local_async_bridge` CDC correctness | `ddr_local_async_bridge.sv` | 🔧 | Exists; formal CDC review needed |
| 3 | Boot ROM mapped at `0x1FC0_0000` | `ahb_decoder.sv` | ❌ | Same decoder as Xilinx target |
| 4 | UART TX/RX top-level ports + QSF pin assignment | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 5 | GPIO `[15:0]` to pins | `fpga_top.sv`, `syn/*.qsf` | ❌ | |
| 6 | DDR Avalon-MM Port 1 (CPU) correctness | `ddr_arb.sv` | 🔧 | 64→32-bit + 2× CDC crossings; needs stress test |
| 7 | DDR Avalon-MM Port 2 (PCIe DMA) | `ddr_arb.sv`, `fpga_top.sv` | ❌ | Fully stubbed |
| 8 | PCIe Gen1 ×4 BAR0 loopback (Avalon-ST TLP) | `fpga_top.sv` | ❌ | |
| 9 | LED heartbeat + status | `fpga_top.sv` | 🔧 | Basic LEDs present |
| 10 | Timing closure | `syn/*.qsf` / Fitter reports | ❌ | |
| 11 | Interrupt routing (timer, UART RX → CP0) | `fpga_top.sv`, new IRQ ctrl | ❌ | |
| 12 | Clean `make synth && make fit && make bit` | `Makefile` | 🔧 | Flow exists; verify after HDL fixes |
