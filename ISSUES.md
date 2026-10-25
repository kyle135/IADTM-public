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
| `BUG-016` | Bug | RZRD EP4CE6 | Console input does not work, so EhBASIC never cold-starts. The AHB-to-APB bridge reports `HREADY` high while idle, so the CPU finishes every peripheral access in its first cycle: writes post correctly, but each read returns the previous APB transaction's data. The monitor's `ACIAin` then sees phantom keys and restarts at `RES_vec`, reprinting the sign-on. Stalling peripheral reads in the glue does not work, because `mos_6502` masks its write strobe (`o_rd_wr_n` reads 1) while `i_ready_n` stalls it, so a stalled write is indistinguishable from a read; the fix needs either the core to hold `o_rd_wr_n` through a stall or a read-only stall decided at mid-cycle on the 50 MHz clock. Also translate PS/2 scan codes in the monitor (it compares against ASCII `C`/`W`; `apb_ps2` delivers `$21` for C). | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `BUG-020` | Bug | Cyclone IV GX150 / GX75 | The Quartus projects cannot build since the boards moved under `cyclone_iv/` (`0db70fdc`): the QSF source paths are one directory short, so 162 of 167 (GX150) and 142 of 146 (GX75) sources are missing, and the GX75 Makefile cannot find `tools.mk`. Correct the paths (the GX150 Makefile was fixed with `VER-004`), then rebuild; `HW-001` and `HW-003` depend on it. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md), [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |

## P1 — Correctness and Major Verification

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `FEAT-001` | Feature | MIPS32 | Implement Status/Cause/EPC semantics, exception-vector dispatch, and ERET to unblock TLB misses, SYSCALL/BREAK, and timer interrupts. | [Root README](README.md) |
| `HW-005` | Hardware | Cyclone IV GX75 | Resolve or formally waive the unconnected GXB reconfiguration CMU block. | [GX75 README](iadtm_fpga/altera/cyclone_iv_ep4cgx75/README.md) |
| `HW-006` | Hardware | Cyclone IV GX150 | Validate `apb_sdcard` with a physical microSD card, including CRC/timing, R2/R3 responses, and multi-block transfers. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `HW-007` | Hardware | Cyclone IV GX150 carrier | Measure header VIN capacity and J4/J5 mechanical fit, and confirm the fitted EPCS density before carrier fabrication or Active Serial deployment. | [GX150 README](iadtm_fpga/altera/cyclone_iv_ep4cgx150/README.md) |
| `HW-008` | Hardware | RZRD EP4CE6 | Verify the P2 Rev A mapping and current-image peripherals on the physical board. | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `HW-009` | Hardware | Basys 2 | Perform a current physical-board smoke run for the SMS, NES, and TG16 images. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s250e/README.md) |
| `VER-003` | Verification | Basys 2 | Re-run the retained ISE 14.7 builds for all three console images and refresh utilization and timing evidence. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s250e/README.md) |
| `FEAT-003` | Feature | Four-core MIPS32 | Add per-core interrupt control and inter-processor interrupt registers. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-004` | Feature | DisplayPort | Select the target DP revision and define the required link-training scope. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `VER-010` | Verification | DisplayPort | Implement the HVL package (the self-checking directed testbench is in place). | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `FEAT-005` | Feature | HDMI | Select the target HDMI revision and supported video modes. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-016` | Verification | DVI | Verify the VIRTEX5/OSERDES2 serializer path against a Xilinx SIMPRIM gate-level simulation or real hardware before trusting it - written from the primitive's functional model with no application note or reference design available to cross-check the MASTER/SLAVE cascade wiring against. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-012` | Verification | Ethernet MAC | Test FCS-enabled TX/RX, CRC errors, frame-size boundaries, inter-packet gap, and sustained AXI-Stream backpressure. | [Unit README](iadtm_ip/units/ethernet/README.md) |
| `VER-013` | Verification | Wishbone generic master | Exercise AXI write address and data arrival in W-first and AW-first orders. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `BUG-017` | Bug | UART | `uart_timing_generator` truncates `CLK_FREQ / (oversample × baud)` to an integer and then rounds the tick period down to an even number of clocks, so the baud rate runs fast: at 25 MHz, 9600 baud is +0.47 % but 57600 is +4.3 % and 115200 is +13 %; at 20 MHz, 57600 and 115200 are +8.5 %. TX and RX share the generator in `apb_uart` and `axim_uart`. Round to the nearest period and count whole tick periods instead of two half periods, or use a fractional accumulator. | [Unit README](iadtm_ip/units/peripheral/uart/README.md) |
| `BUG-012` | Bug | NES native 2C02 | `nes_2c02_background` builds the attribute address as `{page, 3'b111, coarse_y[4:2], coarse_x[4:2]}`, 11 bits, which reads `page * 0x200 + 0x1C0` instead of the attribute table at `page * 0x400 + 0x3C0`, and it registers sprite-0 hits on dots 257-263 and on non-visible scanlines. Both were kept through the synchronous-read rework (`948239d9`) so that it could be checked against the original; `nes_2c02_background_tb` writes its attribute byte at `11'h1C0`. | [Unit README](iadtm_ip/units/consoles/nes/README.md) |
| `BUG-013` | Bug | Repository | `make sanity` fails on `main`, so the `iadtm_ip_sanity` workflow cannot pass: `tools/check_apb_verilator_lint.sh` is not executable; `display/vga/inc/verilog_headers/video_headers.v` is an empty source that is not allowlisted; the unit contract flags `units/math`, `consoles/ps1` and `cpu/aor3000`; 55 Markdown links are broken, most of them to board directories that have since been renamed, including Source links in this index; and the APB lint gate stops on `apb_i2c` warnings. | [Changelog](CHANGELOG.md) |
| `VER-017` | Verification | MC68000 | `make verilator_all` stops in `mot_68000_tb` with `wait_pc_change timeout: PC stuck at 00000008` (Verilator 5.048), on `main` once `mot_68000_prefetch_queue.sv` is in the filelist (`407431e6`); before that the bench did not elaborate from the filelist. Reproduce with the full `make regression` and restore a passing baseline. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `VER-018` | Verification | FPGA synthesis flows | The filelist and RTL changes of Rev 0.34-0.36 were not run through LibreLane, which is not installed on the host used, and these edits have no simulation that runs there: `dds` and `wave_mux`, `apb_memory`, `apb_memory_interface`, `ahb_direct_mapped_cache`, and the restored `bit_wise_shift_mux`. Run `make librelane-prepare` and add or run benches for them. | [Changelog](CHANGELOG.md) |
| `VER-019` | Verification | Unit simulation targets | On the host used for Rev 0.34 (Icarus Verilog 11.0, Verilator 5.048) these targets fail on `main`: `iverilog_all` in `basic_synchronous_logic/counter` (`counter_tb`: always process without a delay), `apb/apb_uart` and `math/fixed_point/shift_rotate` (UVM benches; `uvm_macros.svh` not found), `display/vga` (nine elaboration errors in `vga_syn_counters_tb`) and `apb/apb_vga` (6 PASS, 1 FAIL). Separate the tool-version limits from the real failures, then fix or retarget each. | [Changelog](CHANGELOG.md) |
| `VER-020` | Verification | ECC memory | Under Vivado 2024.2 xsim every Reed-Solomon `ecc_env` configuration of `ecc_memory_tb` fails (27,498 checks on the 2026-10-13 tree) while Icarus passes them: the decoder outputs do not follow `i_inject_mask`, so injected errors read back with `sec = 0`. The Hamming configurations and T1-T12 pass. Find whether xsim mis-evaluates the `rs_decode` call or the RTL relies on non-portable semantics, since Vivado synthesis reads the same code; the unit's `xilinx_all` target also has no recipe. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `BUG-018` | Bug | IADTM_1000 ASIC | `iadtm_asic/IADTM_1000/syn/sources.mk` does not list `iadtm_ip/units/math/hdl/math_common_pkg.sv`, which 26 of its files import (`mips32_1` with its ALU, decoder, MMU and register file, `boot_rom_ahb`, and the fixed- and floating-point math units); `407431e6` added the package to the unit filelists but not to this manifest. `make check` stops at `mips32_1.sv:157` (Icarus 11.0) and Verilator 5.048 reports `Import package not found` in each file. With the package added, Icarus 11.0 next stops at `coprocessor_0.sv:54` (`parameter int unsigned`, which that version does not support) and the host's Yosys 0.30 at `mips32_1.sv:143` (a file-scope package import), so `synthesize_design` also needs a check with the Yosys 0.63 the ASIC README names. | [ASIC README](iadtm_asic/README.md) |
| `BUG-019` | Bug | IADTM_1000 ASIC | `iadtm_asic/IADTM_1000/syn/blackbox_stubs.sv` declares the black-boxed `ahb_direct_mapped_cache` with its old port names `clk`, `rst_n`, `s_HSEL` and `s_HTRANS`; the cache has used `i_clk`, `i_rst_n`, `i_s_HSEL` and `i_s_HTRANS` since `2d9fbc03` and the reset sweep after it. The I- and D-cache instances in `mips32_1x2.sv` (lines 339-343 and 372-376) therefore do not connect in `asic_top`: a Verilator 5.048 lint of the manifest, with the BUG-018 package added, stops on these 8 `PINNOTFOUND` errors. Bring the stub's port list up to date. | [ASIC README](iadtm_asic/README.md) |

## P2 — Planned Capability and Implementation Quality

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `VER-014` | Verification | AHB package/interface | Add a standalone lint/elaboration target for a simulator with UVM support. | [Unit README](iadtm_ip/units/ahb/README.md) |
| `FEAT-006` | Feature | APB | Add an optional top-level decoder/crossbar for routing one master to multiple slaves. | [Unit README](iadtm_ip/units/apb/README.md) |
| `FEAT-034` | Feature | APB SDRAM | Implement the `sdram_256m16_controller` and `sdram_512m16_controller` engines; `SD_256M16`/`SD_512M16` currently reference modules that do not exist under `peripheral/sdram/hdl/`. | [Unit README](iadtm_ip/units/apb/apb_sdram/README.md) |
| `FEAT-035` | Feature | Ricoh 5A22 | Implement Gates 7B-12 of the 65C816-based 5A22 core (cycle-exact bus timing against the WDC cycle tables, 65816 functional-ROM verification, synthesis closure, and SNES integration including DMA/HDMA); Gates 0-7A (interface, register file, fetch/decode, emulation-mode execution, native mode and 8/16-bit widths, 65816 addressing modes, the full 65816 instruction set, and interrupts with both frame formats) are complete. | [Unit README](iadtm_ip/units/cpu/ricoh_5a22/README.md) |
| `HW-010` | Hardware | AXI BRAM | Add vendor BRAM inference paths and device place-and-route/timing targets. | [Unit README](iadtm_ip/units/axim/axim_bram/README.md) |
| `HW-011` | Hardware | AXI SPI | Add iCE40 and Xilinx place-and-route/timing targets to the unit flow. | [Unit README](iadtm_ip/units/axim/axim_spi/README.md) |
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
| `VER-015` | Verification | Wishbone | Add Wishbone B4 protocol-checker assertions to the shared interface. | [Unit README](iadtm_ip/units/wishbone/README.md) |
| `BUG-014` | Bug | Shared unit flow | `xilinx_all` cannot run in any of the 116 unit Makefiles that declare it: it depends on `.xilinx.simulate.timestamp`, which `iadtm_ip/inc/tools.mk` does not define (the xsim rules exist only in `iadtm_fpga/inc/tools.mk`, as `.xilinx.vivado.*`), and `XILINX_VERSION` names Vivado 2023.2 under `/NAS/tools/xilinx`, which has no Vivado (2024.2 is under `/NAS/tools/Xilinx`). | [Changelog](CHANGELOG.md) |
| `BUG-015` | Bug | D flip-flop | Quartus ignores a module named `dff` because the name clashes with its `DFF` primitive, so the wrapper cannot be synthesized or instantiated in a Quartus project; `make altera_synth` synthesizes `behavioral_dff` and `structural_dff` instead. Rename the wrapper, or document it as unusable under Quartus. | [Unit README](iadtm_ip/units/basic_synchronous_logic/dff/README.md) |
| `HW-018` | Hardware | ECC memory | The codeword memory is read asynchronously, which Cyclone IV block RAM cannot do: Quartus builds it from 13,325 registers (23,294 logic elements) at the default `N = 8`, `D = 1024`, so `make altera_synth` targets the EP4CE115 instead of the EP4CE6. Add a registered-read option. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `HW-019` | Hardware | AXI VGA | At its defaults (640x480, 30-bit pixels) the framebuffer and its AXI readback copy need 18.4 Mbit of block RAM (600 RAMB36), more than any installed 7-series part holds and far more than the EP4CE6; `make xilinx_synth` targets the `xcu50`. Choose between smaller defaults, dropping the readback copy, and external memory. | [Unit README](iadtm_ip/units/axim/axim_vga/README.md) |
| `HW-020` | Hardware | PlayStation | `ps1_ram` holds the 2 MB main RAM on-chip (16.8 Mbit, 512 RAMB36), so `make xilinx_synth` targets the `xcku035`. Move main RAM behind a board-level memory interface. | [Unit README](iadtm_ip/units/consoles/ps1/README.md) |
| `FEAT-036` | Feature | Saturate/resize | Implement `dsp/sat_res`: its `hdl/` directory is empty, so the synthesis flows skip the unit. | [Unit README](iadtm_ip/units/dsp/sat_res/README.md) |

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
| `FEAT-031` | Feature | Wishbone | Implement a separate priority or round-robin multi-master arbiter if one is required. | [Unit README](iadtm_ip/units/wishbone/wishbone_arbiter/README.md) |
| `FEAT-032` | Feature | Wishbone generic master | Expose optional `lock_o`, `tga_o`, and `tgc_o` tags. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `HW-021` | Hardware | NES native 2C02 | The pattern storage of `nes_2c02_background` has three read ports. The registered-address form that Quartus needs to map all three to block RAM is mapped to LUT RAM by Vivado; one memory per port, or sharing a port with the sprite fetch, would give block RAM on both. The 1.47 Mbit `nes_2c02_framebuffer` takes 48 of the `xc7a35t`'s 50 block RAM tiles and exceeds the EP4CE6. | [Unit README](iadtm_ip/units/consoles/nes/README.md) |

## Procedural Checklists

The [NES bring-up procedure](iadtm_fpga/xilinx/basys2_xc3s250e/nes/doc/NES_BRINGUP_CHECKLIST.md)
is reset and completed for each hardware run. Its steps are not repository issues.

## Audit Record

The 2026-08-19 audit examined 149 GFM checkbox entries. It removed 60 stale or
resolved entries, migrated 69 still-actionable entries into this index, and added one
newly discovered handshake-synchronizer reset bug. Fourteen NES bring-up steps and six
README-template examples were normalized as procedure/template content rather than open
issues. Obsolete `NO_HVL.md` markers were also removed wherever a real testbench exists.
