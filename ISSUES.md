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
| `HW-001` | Hardware | Cyclone IV GX75 | Re-run fitting after the cache-line reduction and confirm the image no longer exceeds the EP4CGX75 logic-element budget. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `HW-002` | Hardware | Cyclone IV GX75 | Assign and validate package pins for UART TX/RX and GPIO `[15:0]`. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `HW-003` | Hardware | Cyclone IV GX75 | Complete place-and-route and static-timing closure for the maintained image. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `HW-004` | Hardware | Cyclone IV GX150 | Diagnose the physical configuration failure in which JTAG transfers the SOF but `CONF_DONE` remains low; check power and configuration pins, `nCE`, and MSEL state. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `BUG-016` | Bug | RZRD EP4CE6 | Console input does not work, so EhBASIC never cold-starts. The AHB-to-APB bridge reports `HREADY` high while idle, so the CPU finishes every peripheral access in its first cycle: writes post correctly, but each read returns the previous APB transaction's data. The monitor's `ACIAin` then sees phantom keys and restarts at `RES_vec`, reprinting the sign-on. Stalling peripheral reads in the glue does not work, because `mos_6502` masks its write strobe (`o_rd_wr_n` reads 1) while `i_ready_n` stalls it, so a stalled write is indistinguishable from a read; the fix needs either the core to hold `o_rd_wr_n` through a stall or a read-only stall decided at mid-cycle on the 50 MHz clock. Also translate PS/2 scan codes in the monitor (it compares against ASCII `C`/`W`; `apb_ps2` delivers `$21` for C). | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `BUG-020` | Bug | Cyclone IV GX150 / GX75 | The Quartus projects cannot build since the boards moved under `cyclone_iv/` (`0db70fdc`): the QSF source paths are one directory short, so 162 of 167 (GX150) and 142 of 146 (GX75) sources are missing, and the GX75 Makefile includes `../../inc/tools.mk`, which no longer exists (`../../../inc/tools.mk` does), so every GX75 `make` target stops. Correct the paths, as `VER-002` did for the RZRD EP4CE6 (the GX150 Makefile was fixed with `VER-004`), then rebuild; `HW-001` and `HW-003` depend on it. Both QSFs also omit `iadtm_ip/units/math/hdl/math_common_pkg.sv`, which 25 (GX150) and 26 (GX75) of their listed sources import: with the paths resolved, GX150 analysis stops on it with 19 errors (found with `FEAT-011`). | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md), [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `BUG-023` | Bug | Cyclone IV GX150 | No APB peripheral is reachable in the synthesized design. In a copy of the project with the `BUG-020` paths resolved, Quartus removes the register file of every APB slave (VGA, UART, SPI NOR, SDRAM #2, microSD): the AHB-to-APB bridge `u_d_bridge` never leaves idle (its `r_penable` is removed as stuck at 0), so its select from the CPU data port, `w_periph_hsel` (`HSEL` and `HADDR[31:16] == 16'h1000` in `fpga_top.sv`), is never true in the netlist. Find why the data port never selects the peripheral window (the address the cores drive, the `ahb_4_to_1_arbiter` data path, or the decode), then rebuild. Until then the board build does not contain the APB peripherals, so `FEAT-011`'s quad SPI path and `FEAT-013`'s SDRAM #2 bursts are verified in simulation only. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `BUG-025` | Bug | Cyclone IV GX150 | The stage-0 image in the boot ROM cannot run. `sw/linker.ld` lets the linker place `.note.gnu.build-id` first, so words 0-8 at the reset vector hold the note and `_start` sits at 0x30. The image is linked at 0x0 and built as PIC (`mips-linux-gnu-gcc` defaults to `-mabicalls`), so `_start` loads `$sp` and `$t9` relative to `$gp`, which nothing sets. Its `.rodata` and `.got` are read by loads, but `fpga_top` sends every data-port access outside the APB window to SDRAM, never to the boot ROM. Link at 0xBFC0_0000 with the note discarded and `-mno-abicalls`, and either keep data loads out of stage-0 or decode the boot ROM on the data port. Found with `FEAT-014`. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |

## P1 — Correctness and Major Verification

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `FEAT-001` | Feature | MIPS32 | Implement Status/Cause/EPC semantics, exception-vector dispatch, and ERET to unblock TLB misses, SYSCALL/BREAK, and timer interrupts. | [Root README](README.md) |
| `HW-005` | Hardware | Cyclone IV GX75 | Resolve or formally waive the unconnected GXB reconfiguration CMU block. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `HW-006` | Hardware | Cyclone IV GX150 | Validate `apb_sdcard` with a physical microSD card, including CRC/timing, R2/R3 responses, and multi-block transfers. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-007` | Hardware | Cyclone IV GX150 carrier | Measure header VIN capacity and J4/J5 mechanical fit, and confirm the fitted EPCS density before carrier fabrication or Active Serial deployment. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-008` | Hardware | RZRD EP4CE6 | Verify the P2 Rev A mapping and current-image peripherals on the physical board. | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `HW-009` | Hardware | Basys 2 | Perform a current physical-board smoke run for the SMS, NES, and TG16 images. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s100e/README.md) |
| `VER-003` | Verification | Basys 2 | Re-run the retained ISE 14.7 builds for all three console images and refresh utilization and timing evidence. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s100e/README.md) |
| `FEAT-003` | Feature | Four-core MIPS32 | Add per-core interrupt control and inter-processor interrupt registers. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-004` | Feature | DisplayPort | Select the target DP revision and define the required link-training scope. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `VER-010` | Verification | DisplayPort | Implement the HVL package (the self-checking directed testbench is in place). | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `FEAT-005` | Feature | HDMI | Select the target HDMI revision and supported video modes. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-016` | Verification | DVI | Verify the VIRTEX5/OSERDES2 serializer path against a Xilinx SIMPRIM gate-level simulation or real hardware before trusting it - written from the primitive's functional model with no application note or reference design available to cross-check the MASTER/SLAVE cascade wiring against. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-012` | Verification | Ethernet MAC | Test FCS-enabled TX/RX, CRC errors, frame-size boundaries, inter-packet gap, and sustained AXI-Stream backpressure. | [Unit README](iadtm_ip/units/ethernet/README.md) |
| `BUG-012` | Bug | NES native 2C02 | `nes_2c02_background` builds the attribute address as `{page, 3'b111, coarse_y[4:2], coarse_x[4:2]}`, 11 bits, which reads `page * 0x200 + 0x1C0` instead of the attribute table at `page * 0x400 + 0x3C0`, and it registers sprite-0 hits on dots 257-263 and on non-visible scanlines. Both were kept through the synchronous-read rework (`948239d9`) so that it could be checked against the original; `nes_2c02_background_tb` writes its attribute byte at `11'h1C0`. | [Unit README](iadtm_ip/units/consoles/nes/README.md) |
| `VER-017` | Verification | MC68000 | `make verilator_all` stops in `mot_68000_tb` with `wait_pc_change timeout: PC stuck at 00000008` (Verilator 5.048), on `main` once `mot_68000_prefetch_queue.sv` is in the filelist (`407431e6`); before that the bench did not elaborate from the filelist. Reproduce with the full `make regression` and restore a passing baseline. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `VER-018` | Verification | FPGA synthesis flows | The filelist and RTL changes of Rev 0.34-0.36 were not run through LibreLane, which is not installed on the host used, and these edits have no simulation that runs there: `dds` and `wave_mux`, `apb_memory`, `apb_memory_interface`, `ahb_direct_mapped_cache`, and the restored `bit_wise_shift_mux`. Run `make librelane-prepare` and add or run benches for them. | [Changelog](CHANGELOG.md) |
| `VER-019` | Verification | Unit simulation targets | On the host used for Rev 0.34 (Icarus Verilog 11.0, Verilator 5.048) these targets fail on `main`: `iverilog_all` in `basic_synchronous_logic/counter` (`counter_tb`: always process without a delay), `apb/apb_uart` and `math/fixed_point/shift_rotate` (UVM benches; `uvm_macros.svh` not found), `display/vga` (nine elaboration errors in `vga_syn_counters_tb`) and `apb/apb_vga` (6 PASS, 1 FAIL). Separate the tool-version limits from the real failures, then fix or retarget each. | [Changelog](CHANGELOG.md) |
| `VER-020` | Verification | ECC memory | Under Vivado 2024.2 xsim every Reed-Solomon `ecc_env` configuration of `ecc_memory_tb` fails (27,498 checks on the 2026-10-13 tree) while Icarus passes them: the decoder outputs do not follow `i_inject_mask`, so injected errors read back with `sec = 0`. The Hamming configurations and T1-T12 pass. Find whether xsim mis-evaluates the `rs_decode` call or the RTL relies on non-portable semantics, since Vivado synthesis reads the same code; the unit's `xilinx_all` target also has no recipe. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `VER-021` | Verification | APB I2C | The `apb_i2c` protocol-level regression fails: under `make verilator_all` (Verilator 5.052) 9 of 28 checks fail, the `i2c_slave` model acknowledging neither the address nor the data of the WRITE test and receiving no bytes, and the READ test returning `0xFF`; `5e97b990` recorded it failing under Icarus before the move. Find whether the bench or the RTL is at fault. | [Unit README](iadtm_ip/units/apb/apb_i2c/README.md) |
| `BUG-021` | Bug | Shared unit flow | `.verilator.simulate.timestamp` in `iadtm_ip/inc/tools.mk` runs every top as `set -o pipefail; ./obj_dir_<top>/V<top>_tb \| tee <top>_verilator_sim.log;` on one shell line, so `make verilator_all` returns only the last top's status. In `consoles/tg16` three of 20 benches stop with `$stop` (`tg16_external_cart`: `$readmemh` path relative to the repo root, not the run directory; `tg16_hucard_compat`; `tg16_trace_parity`) and make still exits 0. Fail the recipe when any top fails. Benches that `$finish` normally after a failed check need their own fix. | [tools.mk](iadtm_ip/inc/tools.mk) |
| `VER-022` | Verification | Verilator 5.052 | Verilator 5.052 commits the `<=` writes of an `initial` or `always` block with timing controls in source order, not execution order ([verilator#8346](https://github.com/verilator/verilator/issues/8346), open upstream, also on master). A driver loop `x <= 1; @(posedge clk); x <= 0;` leaves `x` low on every beat after the first; 5.048 hid it by turning those NBAs into blocking assignments. `wishbone_generic_master` hit it (`6c253e1d`). On 2026-10-26 every `verilator_all` unit at `6384c8d9` gave the same simulation logs on stock 5.052 and on 5.052 with a two-hunk `src/V3Delayed.cpp` fix (passes Verilator's own `vlt` suite), so no other bench depends on it today. Until upstream fixes it, benches must write each signal at most once per time step; or install the patched build beside 5.052 and point `VERILATOR_HOME` at it. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `VER-023` | Verification | Unit simulation targets | A `make verilator_all` sweep of every unit at `6384c8d9` (Verilator 5.052, 2026-10-26) fails in units not tracked elsewhere: `axim/axim_fifo` (1 PASS, 16 FAIL, T2 read beats one word ahead), `axim/axim_axis_dma` (1460 `UVM_ERROR`, "No predicted item in queue"), `basic_synchronous_logic/edge_detect` (no pulses), `basic_synchronous_logic/counter` (`cnt=8 expected 248 after 8 decrements`), `cpu/mips32_1x2` (core 1 requests while disabled), `math/fixed_point/divide` (6204 FAIL), `math/floating_point/add_subtract` (1.0 + -1.0 returns 1.0), and `display/seven_segment` and `fifo/fifo_synchronous` (benches do not elaborate). `graphics/sprite_engine` prints PASS beside `SE_SP_INDX readback = 0xdeadbeef (expected 0x00000000)`. Eight units have no bench for their top: `apb_bist_sequencer`, `apb_io_decoder`, `apb_seven_segment`, `debounce`, `cache`, `memory`, `zbt_sram_controller`, `sysace`. Find whether each bench or RTL is at fault. | [Changelog](CHANGELOG.md) |
| `BUG-018` | Bug | IADTM_1000 ASIC | `make synthesize_design` fails on this host: the Yosys on PATH (0.30) stops at `mips32_1.sv:143`, the first file-scope package `import`, before it reaches the rest of the hierarchy. The ASIC README's historical results came from Yosys 0.63, which is not installed here. Run `synthesize_design` with a Yosys that reads file-scope imports, or move those imports into the modules, then refresh the cell counts. (`make check` elaborates the hierarchy with Verilator 5.048 and passes; `make check-iverilog` stops at `coprocessor_0.sv:54` under Icarus 11.0, which does not support `parameter int unsigned`.) | [ASIC README](iadtm_asic/README.md) |

## P2 — Planned Capability and Implementation Quality

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `VER-014` | Verification | AHB package/interface | Add a standalone lint/elaboration target for a simulator with UVM support. | [Unit README](iadtm_ip/units/ahb/README.md) |
| `FEAT-034` | Feature | APB SDRAM | Implement the `sdram_256m16_controller` and `sdram_512m16_controller` engines; `SD_256M16`/`SD_512M16` currently reference modules that do not exist under `peripheral/sdram/hdl/`. | [Unit README](iadtm_ip/units/apb/apb_sdram/README.md) |
| `FEAT-035` | Feature | Ricoh 5A22 | Implement Gates 7B-12 of the 65C816-based 5A22 core (cycle-exact bus timing against the WDC cycle tables, 65816 functional-ROM verification, synthesis closure, and SNES integration including DMA/HDMA); Gates 0-7A (interface, register file, fetch/decode, emulation-mode execution, native mode and 8/16-bit widths, 65816 addressing modes, the full 65816 instruction set, and interrupts with both frame formats) are complete. | [Unit README](iadtm_ip/units/cpu/ricoh_5a22/README.md) |
| `HW-010` | Hardware | AXI BRAM | Add vendor BRAM inference paths and device place-and-route/timing targets. | [Unit README](iadtm_ip/units/axim/axim_bram/README.md) |
| `HW-011` | Hardware | AXI SPI | Add iCE40 and Xilinx place-and-route/timing targets to the unit flow. | [Unit README](iadtm_ip/units/axim/axim_spi/README.md) |
| `FEAT-012` | Feature | Cyclone IV GX150 | Map expansion SDRAM into the contiguous CPU main-memory range. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `FEAT-015` | Feature | Four-core MIPS32 | Add per-core L1 instruction caches in block RAM (`icache_4kb` is a passthrough: its logic-built predecessor overflowed the EP4CGX150 and was removed in `892b1355`), L1 data caches, a shared L2, and hardware coherency. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-017` | Feature | DisplayPort | Implement AUX transactions, DPCD exchange, and sink-driven training feedback. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-012` | Hardware | DisplayPort | Replace pseudo-serial lane outputs with a physical transceiver interface. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-013` | Hardware | HDMI | Replace pseudo-serial output with a vendor/technology-specific 10:1 serializer. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `FEAT-033` | Feature | DVI | Add a PLL/DCM/MMCM to generate clk_5x (left to board integration today), and integrate dvi_tx into a board's fpga_top.sv (e.g. ml505's Gate 7). No HDCP or data-island (audio/InfoFrame) support - DVI-D video only. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-015` | Verification | Wishbone | Add Wishbone B4 protocol-checker assertions to the shared interface. | [Unit README](iadtm_ip/units/wishbone/README.md) |
| `BUG-014` | Bug | Shared unit flow | `xilinx_all` cannot run in any of the 116 unit Makefiles that declare it: it depends on `.xilinx.simulate.timestamp`, which `iadtm_ip/inc/tools.mk` does not define (the xsim rules exist only in `iadtm_fpga/inc/tools.mk`, as `.xilinx.vivado.*`), and `XILINX_VERSION` names Vivado 2023.2 under `/NAS/tools/xilinx`, which has no Vivado (2024.2 is under `/NAS/tools/Xilinx`). | [Changelog](CHANGELOG.md) |
| `BUG-015` | Bug | D flip-flop | Quartus ignores a module named `dff` because the name clashes with its `DFF` primitive, so the wrapper cannot be synthesized or instantiated in a Quartus project; `make altera_synth` synthesizes `behavioral_dff` and `structural_dff` instead. Rename the wrapper, or document it as unusable under Quartus. | [Unit README](iadtm_ip/units/basic_synchronous_logic/dff/README.md) |
| `HW-018` | Hardware | ECC memory | The codeword memory is read asynchronously, which Cyclone IV block RAM cannot do: Quartus builds it from 13,325 registers (23,294 logic elements) at the default `N = 8`, `D = 1024`, so `make altera_synth` targets the EP4CE115 instead of the EP4CE6. Add a registered-read option. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `HW-019` | Hardware | AXI VGA | At its defaults (640x480, 30-bit pixels) the framebuffer and its AXI readback copy need 18.4 Mbit of block RAM (600 RAMB36), more than any installed 7-series part holds and far more than the EP4CE6; `make xilinx_synth` targets the `xcu50`. Choose between smaller defaults, dropping the readback copy, and external memory. | [Unit README](iadtm_ip/units/axim/axim_vga/README.md) |
| `HW-020` | Hardware | PlayStation | `ps1_ram` holds the 2 MB main RAM on-chip (16.8 Mbit, 512 RAMB36), so `make xilinx_synth` targets the `xcku035`. Move main RAM behind a board-level memory interface. | [Unit README](iadtm_ip/units/consoles/ps1/README.md) |
| `HW-022` | Hardware | SHA-256 | `sha256_hmac` runs all 64 rounds of a compression in one combinational path, so it closes at 2.45 MHz on an Artix-7 (641 logic levels, out-of-context place and route) and needs 22,303 LUTs, more than the default `xc7a35t` holds. Make the compression iterative, one round per cycle (about 65 cycles per block), behind the same stream interface. | [Unit README](iadtm_ip/units/crypto/sha256_hmac/README.md) |

## P3 — Optional and Long-Term Work

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `HW-015` | Hardware | Cyclone IV GX150 | Assign and wire the currently safe-held beep and IR footprints when those peripherals are enabled. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `FEAT-023` | Feature | Cyclone IV GX150 | Pipeline the CP0 read path and restore the CPU clock from 20 MHz to 25 MHz. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-016` | Hardware | Cyclone IV GX150 | Add JTAG UART and Signal Tap debug integration. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `FEAT-026` | Feature | Four-core MIPS32 | Add per-core performance counters. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `HW-017` | Hardware | Four-core MIPS32 | Add a JTAG debug interface. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `HW-021` | Hardware | NES native 2C02 | The pattern storage of `nes_2c02_background` has three read ports. The registered-address form that Quartus needs to map all three to block RAM is mapped to LUT RAM by Vivado; one memory per port, or sharing a port with the sprite fetch, would give block RAM on both. The 1.47 Mbit `nes_2c02_framebuffer` takes 48 of the `xc7a35t`'s 50 block RAM tiles and exceeds the EP4CE6. | [Unit README](iadtm_ip/units/consoles/nes/README.md) |
| `HW-023` | Hardware | Cyclone IV GX150 | `sd_sdio_core` reads its 128 x 32 block buffer asynchronously (the APB read port and two transmit-engine reads), which Cyclone IV block RAM cannot do, so Quartus builds it from registers: in the GX150 fit the core takes 5,238 LEs and 4,314 registers. Make the reads synchronous (register the APB read in the setup phase, prefetch the transmit word) so the buffer maps to one M9K. Found with `FEAT-014`. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |

## Procedural Checklists

The [NES bring-up procedure](iadtm_ip/units/consoles/nes/doc/NES_BRINGUP_CHECKLIST.md)
is reset and completed for each hardware run. Its steps are not repository issues.

## Audit Record

The 2026-08-19 audit examined 149 GFM checkbox entries. It removed 60 stale or
resolved entries, migrated 69 still-actionable entries into this index, and added one
newly discovered handshake-synchronizer reset bug. Fourteen NES bring-up steps and six
README-template examples were normalized as procedure/template content rather than open
issues. Obsolete `NO_HVL.md` markers were also removed wherever a real testbench exists.
