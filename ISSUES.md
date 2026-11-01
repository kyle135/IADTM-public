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
| `BUG-024` | Bug | Cyclone IV GX75 | The Quartus project cannot elaborate. With the `BUG-020` paths fixed, all 146 repository sources and `math_common_pkg.sv` analyze, but elaboration stops on two blockers that predate the move to `cyclone_iv/`. First, neither boot ROM image is found from `syn/`: `mips32_1x2`'s internal `boot_rom_ahb` asks for `hdl/boot_rom.hex` (relative to the unit directory since `60dc5087`) and `fpga_top`'s `u_boot_rom_instr` for `boot_rom.hex`, and the board has no flow that builds or copies an image (its `sw/` holds the Windows PCIe driver); `mips32_1x2` has no parameter to pass a board image down. Second, with temporary copies of the image in place, elaboration stops on the undefined entities `DDR2` (`u_ddr2_controller`) and `PCI_Express` (`u_pcie_x4`): their generated RTL is not in the repository, and `ip/.gitignore` also drops the variation files (`ddr2/DDR2.v`, `pcie/PCI_Express.v`) that hold their MegaWizard parameters, so both cores must be set up again in Quartus 18.0 (`ddr2/ddr2_controller_phy.xml` keeps the ALTMEMPHY PHY settings) for the installed SODIMM, whose capacity is unconfirmed. Then rebuild; `HW-001` and `HW-003` depend on it. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `BUG-032` | Bug | MIPS32 core | A taken branch or jump whose target is already in `instruction_memory`'s line buffer does not take effect: a counted loop whose `bne` at 0x18 branches back to 0x10 in the same line runs once and falls through. The PC is redirected while the branch is in RD and the target, a line hit, is delivered on the next cycle; the delay-slot FSM's one-cycle flush (`DS_FLUSH`, a cycle after the delay slot leaves RD) then squashes IF/ID, which hold the target by then, while the instruction after the delay slot moves from RD into EX. The flush timing fits a target fetched over AHB, not a line hit. With `BUG-028` fixed, `make stage0_boot_check_cpu` on the GX150 still fails: core 1 does not park, and core 0 takes TLB and address exceptions in `main` (some of its bad addresses may also come from `BUG-029`). Fix the redirect and flush timing for line hits, and add short loops to `mips32_1_refill_tb` or a new core bench. | [mips32_1 README](iadtm_ip/units/cpu/mips32_1/README.md) |
| `BUG-029` | Bug | Cyclone IV GX150 | `fpga_top`'s SDRAM #1 sequencer repeats each CPU transfer and completes the next one with the repeat. It returns to idle in the cycle it raises `r_sdram_done_i` / `r_sdram_done_d`, while the accepted address phase is still on the bus, so it starts the same transfer again. The next transfer on that port then completes on the repeat's done pulse with its data, so a read can return the previous read's word. In `make stage0_boot_check` (bus-functional models on the CPU ports), 74 of 180 data-port SDRAM reads returned bytes other than the ones last written there. Start a transfer only for a new address phase, and tie each done pulse and read word to the transfer that asked for it. Found with `BUG-025`. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |

## P1 — Correctness and Major Verification

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `FEAT-001` | Feature | MIPS32 | Implement Status/Cause/EPC semantics, exception-vector dispatch, and ERET to unblock TLB misses, SYSCALL/BREAK, and timer interrupts. | [Root README](README.md) |
| `HW-005` | Hardware | Cyclone IV GX75 | Resolve or formally waive the unconnected GXB reconfiguration CMU block. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `HW-006` | Hardware | Cyclone IV GX150 | Validate `apb_sdcard` with a physical microSD card, including CRC/timing, R2/R3 responses, and multi-block transfers. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-007` | Hardware | Cyclone IV GX150 carrier | Measure header VIN capacity and J4/J5 mechanical fit, and confirm the fitted EPCS density before carrier fabrication or Active Serial deployment. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-008` | Hardware | RZRD EP4CE6 | Verify the P2 Rev A mapping and current-image peripherals on the physical board. | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `HW-009` | Hardware | Basys 2 | Perform a current physical-board smoke run for the SMS, NES, and TG16 images. | [Basys 2 README](iadtm_fpga/xilinx/basys2_xc3s100e/README.md) |
| `FEAT-003` | Feature | Four-core MIPS32 | Add per-core interrupt control and inter-processor interrupt registers. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-004` | Feature | DisplayPort | Select the target DP revision and define the required link-training scope. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `VER-010` | Verification | DisplayPort | Implement the HVL package (the self-checking directed testbench is in place). | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `FEAT-005` | Feature | HDMI | Select the target HDMI revision and supported video modes. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-016` | Verification | DVI | Verify the VIRTEX5/OSERDES2 serializer path against a Xilinx SIMPRIM gate-level simulation or real hardware before trusting it - written from the primitive's functional model with no application note or reference design available to cross-check the MASTER/SLAVE cascade wiring against. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-017` | Verification | MC68000 | `make verilator_all` stops in `mot_68000_tb` with `wait_pc_change timeout: PC stuck at 00000008` (Verilator 5.048), on `main` once `mot_68000_prefetch_queue.sv` is in the filelist (`407431e6`); before that the bench did not elaborate from the filelist. Reproduce with the full `make regression` and restore a passing baseline. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `VER-020` | Verification | ECC memory | Under Vivado 2024.2 xsim every Reed-Solomon `ecc_env` configuration of `ecc_memory_tb` fails (27,498 checks on the 2026-10-13 tree) while Icarus passes them: the decoder outputs do not follow `i_inject_mask`, so injected errors read back with `sec = 0`. The Hamming configurations and T1-T12 pass. Find whether xsim mis-evaluates the `rs_decode` call or the RTL relies on non-portable semantics, since Vivado synthesis reads the same code; the unit's `xilinx_all` target also has no recipe. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `VER-022` | Verification | Verilator 5.052 | Verilator 5.052 commits the `<=` writes of an `initial` or `always` block with timing controls in source order, not execution order ([verilator#8346](https://github.com/verilator/verilator/issues/8346), open upstream and assigned to a maintainer on 2026-10-29; master's `chooseScheme()` still has it on 2026-11-01). A driver loop `x <= 1; @(posedge clk); x <= 0;` leaves `x` low on every beat after the first; 5.048 hid it by turning those NBAs into blocking assignments. `wishbone_generic_master` hit it (`6c253e1d`). On 2026-10-26 every `verilator_all` unit at `6384c8d9` gave the same simulation logs on stock 5.052 and on 5.052 with a two-hunk `src/V3Delayed.cpp` fix, so no other bench depends on it today. That fix is installed beside stock 5.052 as `/NAS/tools/verilator/5.052-nba8346` (2026-11-01; its `README.txt` holds the patch, the rebuild steps and a reproducer). Verilator's own `vlt` suite fails there only where it also fails on stock 5.052, plus `t_nba_hier`, whose expected NBA scheme counts the fix changes (its simulation passes), and `wishbone_generic_master` gives the same log on both. Until upstream fixes it, benches must write each signal at most once per time step, or run with `make VERILATOR_HOME=/NAS/tools/verilator/5.052-nba8346`. | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `VER-023` | Verification | Unit simulation targets | A `make verilator_all` sweep of every unit at `6384c8d9` (Verilator 5.052, 2026-10-26) fails in units not tracked elsewhere: `axim/axim_fifo` (1 PASS, 16 FAIL, T2 read beats one word ahead), `axim/axim_axis_dma` (1460 `UVM_ERROR`, "No predicted item in queue"), `basic_synchronous_logic/edge_detect` (no pulses), `basic_synchronous_logic/counter` (`cnt=8 expected 248 after 8 decrements`), `cpu/mips32_1x2` (core 1 requests while disabled), `math/fixed_point/divide` (6204 FAIL), `math/floating_point/add_subtract` (1.0 + -1.0 returns 1.0), and `display/seven_segment` and `fifo/fifo_synchronous` (benches do not elaborate). `graphics/sprite_engine` prints PASS beside `SE_SP_INDX readback = 0xdeadbeef (expected 0x00000000)`. Two `consoles/tg16` benches also fail (found with `BUG-021`, rechecked at `8c0e46df`): `tg16_hucard_compat` (`bank $FF VDC aperture was not isolated from cartridge`, work RAM byte 2 reads `00`, not `EA`) and `tg16_trace_parity` (fetch 24 against `hvl/reference/huc6280_system_smoke.trace`: Y, S and P are `00`/`FD`/`84`, the reference `1F`/`FF`/`FF`; address, opcode, A, X and the MPRs match). Eight units have no bench for their top: `apb_bist_sequencer`, `apb_io_decoder`, `apb_seven_segment`, `debounce`, `cache`, `memory`, `zbt_sram_controller`, `sysace`. Find whether each bench or RTL is at fault. | [Changelog](CHANGELOG.md) |
| `VER-024` | Verification | MIPS32 core | `mips32_1`'s UVM bench does not build under Verilator 5.052: `make verilator_all` stops at elaboration on the `uvm_config_db` virtual interface handles at `hvl/mips32_1_tb.sv` lines 476-482 ("requires a compatible interface type, parameters, and modport"), the mismatch `shift_rotate_tb` had under `VER-019`. Match the interface instances to the handles' parameters and rerun the full and opcode-sweep regressions. The directed `verilator_refill_check`, `verilator_os_smoke` and `verilator_assert_smoke` still run. | [mips32_1 README](iadtm_ip/units/cpu/mips32_1/README.md) |
| `BUG-018` | Bug | IADTM_1000 ASIC | `make synthesize_design` fails on this host: the Yosys on PATH (0.30) stops at `mips32_1.sv:143`, the first file-scope package `import`, before it reaches the rest of the hierarchy. The ASIC README's historical results came from Yosys 0.63, which is not installed here. Run `synthesize_design` with a Yosys that reads file-scope imports, or move those imports into the modules, then refresh the cell counts. (`make check` elaborates the hierarchy with Verilator 5.048 and passes; `make check-iverilog` stops at `coprocessor_0.sv:54` under Icarus 11.0, which does not support `parameter int unsigned`.) | [ASIC README](iadtm_asic/README.md) |

## P2 — Planned Capability and Implementation Quality

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `FEAT-035` | Feature | Ricoh 5A22 | Implement Gates 7B-12 of the 65C816-based 5A22 core (cycle-exact bus timing against the WDC cycle tables, 65816 functional-ROM verification, synthesis closure, and SNES integration including DMA/HDMA); Gates 0-7A (interface, register file, fetch/decode, emulation-mode execution, native mode and 8/16-bit widths, 65816 addressing modes, the full 65816 instruction set, and interrupts with both frame formats) are complete. | [Unit README](iadtm_ip/units/cpu/ricoh_5a22/README.md) |
| `FEAT-015` | Feature | Four-core MIPS32 | Add per-core L1 instruction caches in block RAM (`icache_4kb` is a passthrough: its logic-built predecessor overflowed the EP4CGX150 and was removed in `892b1355`), L1 data caches, a shared L2, and hardware coherency. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `HW-012` | Hardware | DisplayPort | Replace pseudo-serial lane outputs with a physical transceiver interface. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-013` | Hardware | HDMI | Replace pseudo-serial output with a vendor/technology-specific 10:1 serializer. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `FEAT-033` | Feature | DVI | Add a PLL/DCM/MMCM to generate clk_5x (left to board integration today), and integrate dvi_tx into a board's fpga_top.sv (e.g. ml505's Gate 7). No HDCP or data-island (audio/InfoFrame) support - DVI-D video only. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `BUG-014` | Bug | Shared unit flow | `xilinx_all` cannot run in any of the 116 unit Makefiles that declare it: it depends on `.xilinx.simulate.timestamp`, which `iadtm_ip/inc/tools.mk` does not define (the xsim rules exist only in `iadtm_fpga/inc/tools.mk`, as `.xilinx.vivado.*`), and `XILINX_VERSION` names Vivado 2023.2 under `/NAS/tools/xilinx`, which has no Vivado (2024.2 is under `/NAS/tools/Xilinx`). | [Changelog](CHANGELOG.md) |
| `BUG-015` | Bug | D flip-flop | Quartus ignores a module named `dff` because the name clashes with its `DFF` primitive, so the wrapper cannot be synthesized or instantiated in a Quartus project; `make altera_synth` synthesizes `behavioral_dff` and `structural_dff` instead. Rename the wrapper, or document it as unusable under Quartus. | [Unit README](iadtm_ip/units/basic_synchronous_logic/dff/README.md) |
| `HW-019` | Hardware | AXI VGA | At its defaults (640x480, 30-bit pixels) the framebuffer and its AXI readback copy need 18.4 Mbit of block RAM (600 RAMB36), more than any installed 7-series part holds and far more than the EP4CE6; `make xilinx_synth` targets the `xcu50`. Choose between smaller defaults, dropping the readback copy, and external memory. | [Unit README](iadtm_ip/units/axim/axim_vga/README.md) |
| `HW-020` | Hardware | PlayStation | `ps1_ram` holds the 2 MB main RAM on-chip (16.8 Mbit, 512 RAMB36), so `make xilinx_synth` targets the `xcku035`. Move main RAM behind a board-level memory interface. | [Unit README](iadtm_ip/units/consoles/ps1/README.md) |
| `HW-022` | Hardware | SHA-256 | `sha256_hmac` runs all 64 rounds of a compression in one combinational path, so it closes at 2.45 MHz on an Artix-7 (641 logic levels, out-of-context place and route) and needs 22,303 LUTs, more than the default `xc7a35t` holds. Make the compression iterative, one round per cycle (about 65 cycles per block), behind the same stream interface. | [Unit README](iadtm_ip/units/crypto/sha256_hmac/README.md) |

## P3 — Optional and Long-Term Work

| ID | Category | Area | Open work | Source |
|----|----------|------|-----------|--------|
| `HW-015` | Hardware | Cyclone IV GX150 | Assign and wire the currently safe-held beep and IR footprints when those peripherals are enabled. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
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
