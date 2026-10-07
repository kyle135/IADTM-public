# Repository Issue Index

This is the repository-wide source of truth for open work. Every entry is classified as
one of **Bug**, **Feature**, **Verification**, or **Hardware**, and ordered by repository
priority. Unit and board READMEs retain the technical context but link back here for
status and triage.

**Last audited:** 2026-08-19

## Priority and Category Rules

| Priority | Meaning |
|----------|---------|
| **P0** | Blocks a maintained build, trustworthy release, or current board bring-up |
| **P1** | Correctness, protocol, CDC, or major verification gap in implemented work |
| **P2** | Planned capability or implementation-quality work with a usable fallback |
| **P3** | Optional optimization, diagnostics, or longer-term expansion |

| Category | Use for |
|----------|---------|
| **Bug** | Implemented behavior or build entry point that is incorrect or unsafe |
| **Feature** | New behavior, protocol capability, or architectural expansion |
| **Verification** | Missing tests, assertions, reproducibility evidence, or coverage |
| **Hardware** | Pinout, vendor implementation, programming, timing, or physical validation |

All rows below are open. When an item closes, remove it from this index and record the
resolution in the affected README revision history or the repository changelog.

## P0 — Bring-Up and Release Blockers

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `VER-001` | Verification | Repository | Establish a tool-equipped regression baseline for the maintained HDL closures; the 2026-08-19 documentation audit host had no Verilator, Icarus, Yosys, Quartus, Vivado, Questa, or VCS installation. | [Root README](README.md) |
| `HW-001` | Hardware | Cyclone IV GX75 | Re-run fitting after the cache-line reduction and confirm the image no longer exceeds the EP4CGX75 logic-element budget. | [GX75 README](iadtm_fpga/altera/cyclone_iv_ep4cgx75/README.md) |
| `HW-002` | Hardware | Cyclone IV GX75 | Assign and validate package pins for UART TX/RX and GPIO `[15:0]`. | [GX75 README](iadtm_fpga/altera/cyclone_iv_ep4cgx75/README.md) |
| `HW-003` | Hardware | Cyclone IV GX75 | Complete place-and-route and static-timing closure for the maintained image. | [GX75 README](iadtm_fpga/altera/cyclone_iv_ep4cgx75/README.md) |
| `HW-004` | Hardware | Cyclone IV GX150 | Diagnose the physical configuration failure in which JTAG transfers the SOF but `CONF_DONE` remains low; check power and configuration pins, `nCE`, and MSEL state. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `BUG-001` | Bug | RZRD EP4CE6 | Reconcile the 50 MHz board/SDC clock with stale 25 MHz RTL comments and parameters before relying on timing or peripheral baud calculations. | [RZRD README](iadtm_fpga/altera/rzrd_altera_cyclone_iv/README.md) |

## P1 — Correctness and Major Verification

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `FEAT-001` | Feature | MIPS32 | Implement Status/Cause/EPC semantics, exception-vector dispatch, and ERET to unblock TLB misses, SYSCALL/BREAK, and timer interrupts. | [Root README](README.md) |
| `HW-005` | Hardware | Cyclone IV GX75 | Resolve or formally waive the unconnected GXB reconfiguration CMU block. | [GX75 README](iadtm_fpga/altera/cyclone_iv_ep4cgx75/README.md) |
| `HW-006` | Hardware | Cyclone IV GX150 | Validate `apb_sdcard` with a physical microSD card, including CRC/timing, R2/R3 responses, and multi-block transfers. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `HW-007` | Hardware | Cyclone IV GX150 carrier | Measure header VIN capacity and J4/J5 mechanical fit, and confirm the fitted EPCS density before carrier fabrication or Active Serial deployment. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `HW-008` | Hardware | RZRD EP4CE6 | Verify the P2 Rev A mapping and current-image peripherals on the physical board. | [RZRD README](iadtm_fpga/altera/rzrd_altera_cyclone_iv/README.md) |
| `HW-009` | Hardware | Basys 2 | Perform a current physical-board smoke run for the SMS, NES, and TG16 images. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s250e/README.md) |
| `VER-002` | Verification | RZRD EP4CE6 | Re-run the documented Quartus and Verilator flows and record current results. | [RZRD README](iadtm_fpga/altera/rzrd_altera_cyclone_iv/README.md) |
| `BUG-002` | Bug | RZRD EP4CE6 | Remove the dead local `nes_rom`/`nes_ci` targets or restore their missing ROM-conversion helper. | [RZRD README](iadtm_fpga/altera/rzrd_altera_cyclone_iv/README.md) |
| `VER-003` | Verification | Basys 2 | Re-run the retained ISE 14.7 builds for all three console images and refresh utilization and timing evidence. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s250e/README.md) |
| `VER-004` | Verification | Cyclone IV GX150 | Verify the 20 MHz expansion-SDRAM refresh interval against `T_REFI = 7800 ns`. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `VER-005` | Verification | AHB peripheral top | Extend the directed regression with `HTRANS=BUSY` and reserved/boundary-address cases. | [Unit README](iadtm_ip/units/ahb/periph_top/README.md) |
| `VER-006` | Verification | Avalon-MM traffic generator | Re-run and document the directed regression, then cover every transaction mode and backpressure case. | [Unit README](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) |
| `VER-007` | Verification | AXI BRAM | Specify and test same-word read-while-write behavior. | [Unit README](iadtm_ip/units/axim/axim_bram/README.md) |
| `BUG-003` | Bug | AXI SPI | Separate shift and sample edges for strict SPI mode-0 interoperability. | [Unit README](iadtm_ip/units/axim/axim_spi/README.md) |
| `BUG-004` | Bug | AXI SPI | Reject out-of-range `CS_SEL` values instead of allowing index wrap, and return `SLVERR`. | [Unit README](iadtm_ip/units/axim/axim_spi/README.md) |
| `FEAT-002` | Feature | AXI SRAM | Decide the strobe-interface versus AXI contract for `axim_sram` (the wait-state-aware registered controller is now implemented behind the existing strobe interface). | [Unit README](iadtm_ip/units/axim/axim_sram/README.md) |
| `VER-009` | Verification | AXI UART | Extend the now-working AXI register regression to 5–8 data bits, parity modes, and stop-bit settings on TX; RX remains fixed-baud 8N1 by design (`uart_receiver`, the configurable RX path, never exposes its assembled byte). | [Unit README](iadtm_ip/units/axim/axim_uart/README.md) |
| `BUG-005` | Bug | Handshake synchronizer | Reset the returned-ack synchronizer stages explicitly and prove deterministic recovery when either clock domain resets. | [Unit README](iadtm_ip/units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md) |
| `FEAT-003` | Feature | Four-core MIPS32 | Add per-core interrupt control and inter-processor interrupt registers. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `BUG-006` | Bug | DisplayPort | Replace the approximate line encoder with compliant DisplayPort 8b/10b coding. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `FEAT-004` | Feature | DisplayPort | Select the target DP revision and define the required link-training scope. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `VER-010` | Verification | DisplayPort | Implement the directed testbench and HVL package. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `BUG-007` | Bug | HDMI | Add persistent TMDS running-disparity/DC-balance correction. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `FEAT-005` | Feature | HDMI | Select the target HDMI revision and supported video modes. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-011` | Verification | HDMI | Add directed timing, control-token, and encoded-data tests. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-016` | Verification | DVI | Verify the VIRTEX5/OSERDES2 serializer path against a Xilinx SIMPRIM gate-level simulation or real hardware before trusting it - written from the primitive's functional model with no application note or reference design available to cross-check the MASTER/SLAVE cascade wiring against. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-012` | Verification | Ethernet MAC | Test FCS-enabled TX/RX, CRC errors, frame-size boundaries, inter-packet gap, and sustained AXI-Stream backpressure. | [Unit README](iadtm_ip/units/ethernet/README.md) |
| `BUG-008` | Bug | ECC memory | Add a safe scrubber CDC scheme or enforce the same-clock requirement structurally when `SCRUB_ENABLE=1`. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `BUG-009` | Bug | APB SD card | `sd_sdio_core`'s `resp_type=3` ("R48+busy", e.g. CMD7/CMD12/CMD38) is not distinguished from plain R48 — the FSM only waits on DAT0 busy (`ST_DAT_WACK`) for a data command, never for a response-only busy command. | [Unit README](iadtm_ip/units/apb/apb_sdcard/README.md) |
| `VER-013` | Verification | Wishbone generic master | Exercise AXI write address and data arrival in W-first and AW-first orders. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |

## P2 — Planned Capability and Implementation Quality

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `VER-014` | Verification | AHB package/interface | Add a standalone lint/elaboration target for a simulator with UVM support. | [Unit README](iadtm_ip/units/ahb/README.md) |
| `FEAT-006` | Feature | APB | Add an optional top-level decoder/crossbar for routing one master to multiple slaves. | [Unit README](iadtm_ip/units/apb/README.md) |
| `FEAT-034` | Feature | APB SDRAM | Implement the `sdram_256m16_controller` and `sdram_512m16_controller` engines; `SD_256M16`/`SD_512M16` currently reference modules that do not exist under `peripheral/sdram/hdl/`. | [Unit README](iadtm_ip/units/apb/apb_sdram/README.md) |
| `FEAT-035` | Feature | Ricoh 5A22 | Implement Gates 7B-12 of the 65C816-based 5A22 core (cycle-exact bus timing against the WDC cycle tables, 65816 functional-ROM verification, synthesis closure, and SNES integration including DMA/HDMA); Gates 0-7A (interface, register file, fetch/decode, emulation-mode execution, native mode and 8/16-bit widths, 65816 addressing modes, the full 65816 instruction set, and interrupts with both frame formats) are complete. | [Unit README](iadtm_ip/units/cpu/ricoh_5a22/README.md) |
| `FEAT-007` | Feature | Avalon-MM traffic generator | Implement the currently tied-off performance counters. | [Unit README](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) |
| `FEAT-008` | Feature | Avalon-MM traffic generator | Define and document supported `cfg_transaction` encoding values. | [Unit README](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) |
| `HW-010` | Hardware | AXI BRAM | Add vendor BRAM inference paths and device place-and-route/timing targets. | [Unit README](iadtm_ip/units/axim/axim_bram/README.md) |
| `HW-011` | Hardware | AXI SPI | Add iCE40 and Xilinx place-and-route/timing targets to the unit flow. | [Unit README](iadtm_ip/units/axim/axim_spi/README.md) |
| `FEAT-009` | Feature | AXI Stream to FIFO | Add optional `TLAST`, `TKEEP`, and `TID` sidebands. | [Unit README](iadtm_ip/units/axis/axis_to_fifo/README.md) |
| `FEAT-010` | Feature | AXI Stream DMA | Add `TLAST`-aware completion and early termination. | [Unit README](iadtm_ip/units/axis/axis_to_axim_dma/README.md) |
| `FEAT-011` | Feature | Cyclone IV GX150 | Add quad-I/O mode to the SPI NOR path. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-012` | Feature | Cyclone IV GX150 | Map expansion SDRAM into the contiguous CPU main-memory range. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-013` | Feature | Cyclone IV GX150 | Complete the documented burst-SDRAM design gates. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-014` | Feature | Cyclone IV GX150 | Infer M9K blocks for cache and ROM structures currently implemented in logic. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-015` | Feature | Four-core MIPS32 | Add per-core L1 data caches, a shared L2, and hardware coherency. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-016` | Feature | SHA-256 | Add HMAC key normalization and inner/outer padded hashing. | [Unit README](iadtm_ip/units/crypto/sha256_hmac/README.md) |
| `FEAT-017` | Feature | DisplayPort | Implement AUX transactions, DPCD exchange, and sink-driven training feedback. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-012` | Hardware | DisplayPort | Replace pseudo-serial lane outputs with a physical transceiver interface. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-013` | Hardware | HDMI | Replace pseudo-serial output with a vendor/technology-specific 10:1 serializer. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `FEAT-033` | Feature | DVI | Add a PLL/DCM/MMCM to generate clk_5x (left to board integration today), and integrate dvi_tx into a board's fpga_top.sv (e.g. ml505's Gate 7). No HDCP or data-island (audio/InfoFrame) support - DVI-D video only. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `HW-014` | Hardware | Asynchronous FIFO | Add a vendor place-and-route timing result beyond the current netlist-level baseline. | [Unit README](iadtm_ip/units/fifo/fifo_asynchronous/README.md) |
| `FEAT-018` | Feature | BRAM-to-FIFO | Add a configurable transfer start address. | [Unit README](iadtm_ip/units/memory/bram_to_fifo/README.md) |
| `FEAT-019` | Feature | BRAM-to-FIFO | Replace the compile-time transfer length with a run-time length register. | [Unit README](iadtm_ip/units/memory/bram_to_fifo/README.md) |
| `VER-015` | Verification | Wishbone | Add Wishbone B4 protocol-checker assertions to the shared interface. | [Unit README](iadtm_ip/units/wishbone/README.md) |
| `FEAT-020` | Feature | Wishbone decoder | Rename `arbiter` identifiers to `wishbone_address_decoder` while preserving compatibility. | [Unit README](iadtm_ip/units/wishbone/wishbone_arbiter/README.md) |
| `FEAT-021` | Feature | Wishbone generic master | Add a transaction FIFO and multi-outstanding pipelined mode. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `FEAT-022` | Feature | Wishbone generic master | Add a bounded `MAX_RETRIES` policy. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |

## P3 — Optional and Long-Term Work

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `HW-015` | Hardware | Cyclone IV GX150 | Assign and wire the currently safe-held beep and IR footprints when those peripherals are enabled. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-023` | Feature | Cyclone IV GX150 | Pipeline the CP0 read path and restore the CPU clock from 20 MHz to 25 MHz. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `HW-016` | Hardware | Cyclone IV GX150 | Add JTAG UART and Signal Tap debug integration. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `FEAT-024` | Feature | AXI master BFM | Add per-task pass/fail logging or UVM reporting. | [Unit README](iadtm_ip/units/axim/axim_master_bfm/README.md) |
| `FEAT-025` | Feature | AXI Stream DMA | Add an optional memory-to-stream/read-back mode. | [Unit README](iadtm_ip/units/axis/axis_to_axim_dma/README.md) |
| `FEAT-026` | Feature | Four-core MIPS32 | Add per-core performance counters. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `HW-017` | Hardware | Four-core MIPS32 | Add a JTAG debug interface. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-027` | Feature | BRAM-to-FIFO | Add byte-enable/write-side passthrough if bidirectional operation is required. | [Unit README](iadtm_ip/units/memory/bram_to_fifo/README.md) |
| `FEAT-028` | Feature | ECC memory | Add stronger multi-symbol codes and optionally separate data/codeword storage. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `FEAT-029` | Feature | Simple dual-port memory | Add read byte enables, asymmetric port widths, and a production error-injection port. | [Unit README](iadtm_ip/units/memory/simple_dual_port_memory/README.md) |
| `FEAT-030` | Feature | True dual-port memory | Add a CDC-FIFO companion, asymmetric port widths, and WRITE_FIRST/NO_CHANGE modes. | [Unit README](iadtm_ip/units/memory/true_dual_port_memory/README.md) |
| `FEAT-031` | Feature | Wishbone | Implement a separate priority or round-robin multi-master arbiter if one is required. | [Unit README](iadtm_ip/units/wishbone/wishbone_arbiter/README.md) |
| `FEAT-032` | Feature | Wishbone generic master | Expose optional `lock_o`, `tga_o`, and `tgc_o` tags. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |

## Procedural Checklists

The [NES bring-up procedure](iadtm_fpga/xilinx/basys2_xc3s250e/nes/doc/NES_BRINGUP_CHECKLIST.md)
is reset and completed for each hardware run. Its steps are not repository issues.

## Audit Record

The 2026-08-19 audit examined 149 GFM checkbox entries. It removed 60 stale or
resolved entries, migrated 69 still-actionable entries into this index, and added one
newly discovered handshake-synchronizer reset bug. Fourteen NES bring-up steps and six
README-template examples were normalized as procedure/template content rather than open
issues. Obsolete `NO_HVL.md` markers were also removed wherever a real testbench exists.
