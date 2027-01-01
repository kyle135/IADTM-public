# IADTM IP Library

> **Repository tracker:** Task status, category, and priority are maintained in the [central issue index](../ISSUES.md).

This repository contains reusable RTL and verification components for the IADTM IP library.

**Catalog update:** December 27, 2026: every console's entry, and what the CPU entries say about the consoles, checked against the unit and board READMEs, [`ISSUES.md`](../ISSUES.md) and the changelog through 8.36 (nothing rerun). December 21, 2026: `mot_68000`, `hit_sh2`, `nes`, `ng`, `ps1`, `s32x`, `ss`, `tg16` and `ecc_memory` brought up to date from the changelog (through 6.15) and [`ISSUES.md`](../ISSUES.md) at `e67ce723` (nothing rerun). December 14, 2026: audited against the unit READMEs at `2bfa3292` (nothing rerun): `zil_z80`, `mot_68000`, `nes`, `sms`, `ng` and `ps1` brought up to date, and `cpu/hit_sh2` and `consoles/ss` (Sega Saturn) listed. December 9, 2026: `iCESugar_usbhost` Hardware Verified on the ZedBoard. December 8, 2026: new Pmod units `iCESugar_vga` and `iCESugar_usbhost` (ZedBoard; not yet built or run); simulation results of Dec 8 recorded for `apb_memory`, `axim_bram`, `axim_fifo`, `axis_buffer`, the CORDIC and vector units, `square_root`, `sin_wave` and `cos_wave`; `consoles/md` listed. December 5, 2026: 🔌 "inside a hardware-verified image" notes added for `mips32_1`, `mos_6502`, `ricoh_5a22`, `huc_6280`, `i2c`, `simple_dual_port_memory`, `true_dual_port_memory`, `debounce` and the APB `ahb_to_apb_bridge`, from the board build files and READMEs (nothing was rerun). Also on December 5: new units `system/clock_reset_controller` and `basic_synchronous_logic/synchronizer/reset_synchronizer` (`REL-01`, CHANGELOG 2.64) and `pulse_event_synchronizer` (`REL-01`, `CPU-04`, CHANGELOG 2.65) and `system/watchdog` (`REL-02`, CHANGELOG 2.66). December 4, 2026: `snes` and `vga` marked 🔌 (CHANGELOG 2.58-2.59). Pmod units brought up to date with CHANGELOG 2.48-2.57: new `sipeed_btn4` and `digilent_sd`; `digilent_kypd`, `sipeed_dtx2`, `sipeed_sd_reader` and `digilent_sd` marked 🔌 on the ZedBoard; `ch376_writer`, `joystick_xy` and `uart_echo` removed (not Pmod modules). The previous update (December 3, at `678b0ca8`, CHANGELOG 2.46) brought unit statuses, 🔌 markers and placeholder notes up to date and listed the `consoles/` and `computer/` categories, `cpu/aor3000`, `apb_bist_sequencer`, `apb_io_decoder`, `apb_seven_segment`, `debounce`, `zbt_sram_controller`, `sysace` and the `iCESugar_microphone` Pmod. The evidence comes from the unit and board READMEs, [`ISSUES.md`](../ISSUES.md) and the [changelog](../CHANGELOG.md); nothing was rerun for this update.

**Earlier update:** October 30, 2026. Added IP placeholders for the four-core MIPS IADTM_1000 roadmap, including its expansion candidates. Existing unit links and reported evidence were retained from the supplied catalog; no RTL, regressions, or physical results were revalidated for that update.

## Catalog Conventions

* **Existing catalog entries** retain their original repository links, development markers, and maturity notes.
* **⬜ Placeholder** identifies a documentation slot for required functionality. It does not assert that RTL or a directory exists, or that an existing implementation is absent. Check for reuse before creating a new unit.
* Placeholder names are proposed snake_case names. One slot may be implemented by extending an existing unit, combining several slots, importing IP, or selecting a technology macro.
* **P0** = platform foundation; **P1** = core feature candidate; **P2** = expansion candidate. These are proposed roadmap priorities; the issue index remains authoritative for assigned work.
* IDs such as `CPU-01` and `EXT-GFX-01` refer to the IADTM_1000 feature roadmap. Alternatives and P2 entries are conditional on the selected configuration; the inventory does not require every option in the first chip.
* All new slots start with **maturity: Unassessed**, **implementation state: Unassessed**, **owner: TBD**, **issue: TBD**, and **evidence: TBD**. Existing explicit labels are preserved separately.
* Each RTL inventory row gives a proposed path **relative to `units/`**. For example, `dsp/fir_filter` reserves `units/dsp/fir_filter/README.md`; these proposed paths are intentionally not hyperlinks.
* Technology dependencies and non-RTL deliverables have their own inventories. PHYs, analog macros, external transceivers, software, and certification are not treated as synthesizable RTL.

## Unit Maturity Summary

Maturity records the highest evidence demonstrated for a unit:

| Level                   | Required evidence                                                        |
| ----------------------- | ------------------------------------------------------------------------ |
| **Stub**                | An actual interface or safe-output RTL placeholder exists                |
| **Behavioral**          | Intended behavior exists, but no passing directed regression is recorded |
| **Simulation Verified** | A repeatable directed or constrained-random regression passes            |
| **Synthesized**         | The maintained sources complete synthesis for a named target/tool        |
| **Timing Closed**       | Place-and-route and static timing pass documented constraints            |
| **Hardware Verified**   | Successful operation is recorded on the named physical target            |
| **Unassessed**          | Repository evidence has not yet been classified                          |

A documentation placeholder alone has maturity **Unassessed**, not Stub. Entries without an explicit maturity label are Unassessed. Legacy planning markers do not establish verification evidence: ✅ implementation tracked as complete; 🚧 in progress; 🔧 partial; ❌ not started. The source also uses 🧪 for a regression-backed entry; its explicit maturity label governs the evidence claim.

**Sign-off board.** The ZedBoard ([`iadtm_fpga/xilinx/zedboard_xc7z020`](../iadtm_fpga/xilinx/zedboard_xc7z020/README.md)) is the sign-off board for functionality: a console or unit is signed off as working on hardware when it runs on the ZedBoard. Runs on other boards (ML505, the QMTECH EP4CGX150 and others) are recorded too, but they are ports, not the sign-off.

**🔌 Tested on an FPGA.** A 🔌 after a unit's marker (for example ✅🔌) means the design has run successfully on a physical FPGA board. It is the catalog's shorthand for **Hardware Verified** on that board. A unit without 🔌 has not been recorded as working on hardware, whatever its other markers say. A 🔌 note that says "inside a hardware-verified image" means the unit was built into, and exercised by, a larger design that worked on the board, but it has not been tested on hardware by itself.

## Existing and Previously Tracked Units

### AHB

* ✅ [ahb](units/ahb/README.md)
  * ✅ [ahb_arbiter](units/ahb/ahb_arbiter/README.md) — per-master input stages: write data and HREADY follow the data-phase owner, not the next grant (2026-12-08; not yet simulated)
  * ✅ [ahb_decoder](units/ahb/ahb_decoder/README.md) — **Simulation Verified** parameterized one-master, N-slave AHB-Lite decoder (base/mask windows, data-phase response mux, default slave with the two-cycle ERROR); 414,112 checks over six configurations
  * ✅ [ahb_to_apb](units/ahb/ahb_to_apb/README.md) — **Simulation Verified** AHB-Lite slave to APB4 master bridge (waits for `HREADY`, PSLVERR as the two-cycle ERROR, `PSTRB`/`PPROT`); 337,691 checks
  * ✅ [ahb_to_axim](units/ahb/ahb_to_axim/README.md) — AHB-Lite slave to AXI4-Lite master bridge; directed regression now passes with 13/13 checks under Verilator 5.052, including word/byte/halfword writes, reads, and back-to-back transactions; AW and W finish on their own handshakes, WDATA is valid from the first WVALID cycle, and the bridge has an HREADY input, HRESP errors and pipelined address phases (2026-12-08; bench now 32 checks, not yet simulated)
  * ✅ [periph_top](units/ahb/periph_top/README.md)
  * 🔧 [ahb_direct_mapped_cache](units/ahb/ahb_direct_mapped_cache/README.md) (AHB-Lite wrapper around a direct-mapped write-back cache; smoke TB now covers hit, miss, dirty-line eviction, delayed-memory timing, reset recovery, busy-cycle protocol behavior, and follow-on transaction handling)

### APB

* ✅ [apb](units/apb/README.md) — 🔌 `ahb_to_apb_bridge` (in `units/apb/hdl`) and `apb_i2c` only, inside a hardware-verified image: it carries `mips32_1x1`'s accesses to the character LCD on the ML505 (2026-11-25). `apb_i2c` reads the ML505's IIC EEPROM (2026-12-26; writes untested). The ML505's `apb_uart` and `apb_ps2_controller` are built in but untested on the board
  * 🔧 [apb_bist_sequencer](units/apb/apb_bist_sequencer/README.md) — **Behavioral**; free-running APB master that runs a fixed UART-loopback and I2C-EEPROM self-test for CPU-less boards. Its bench `apb_bist_sequencer_tb` passes in Verilator (2026-12-08); retired from the ML505, whose CPU is now the bus master, and never run on hardware
  * ✅ [apb_decoder](units/apb/apb_decoder/README.md) — **Simulation Verified** parameterized one-master, N-slave APB decoder (base/mask windows, board-compatible default map, SLVERR for unmapped addresses)
  * ✅ [apb_register_bank](units/apb/apb_register_bank/README.md) — **Simulation Verified** APB4 register bank: ID, capabilities, interrupt status/enable/raw and N general registers with per-bit software/hardware ownership; 1,764,986 checks over three configurations
  * 🔧 [apb_io_decoder](units/apb/apb_io_decoder/README.md) — **Behavioral**; combinational APB decoder and response mux for the seven-segment, PS/2 and VGA slaves, used by the Basys 2 top. Bench passes in Verilator (2026-12-08)
  * ✅ [apb_memory](units/apb/apb_memory/README.md) — acts only on its own select bit; it answered every slave's access phase (`BUG-077`, passes in Verilator 5.052, 2026-12-08, test 6 included; changed 2026-12-07)
  * ✅ [apb_memory_interface](units/apb/apb_memory_interface/README.md)
  * ✅ [apb_ps2_controller](units/apb/apb_ps2_controller/README.md)
  * 🔧 [apb_seven_segment](units/apb/apb_seven_segment/README.md) — **Behavioral**; APB register wrapper around `display/seven_segment`, used by the Basys 2 top. Bench passes in Verilator (2026-12-08)
  * ✅ [apb_spi](units/apb/apb_spi/README.md)
  * ✅ [apb_uart](units/apb/apb_uart/README.md)
  * ✅ [apb_vga](units/apb/apb_vga/README.md)
  * ✅ [apb_i2c](units/apb/apb_i2c/README.md) — Register map and interrupt behavior documented; protocol-level WRITE/READ regression against a companion `i2c_slave` model added alongside the APB register smoke test; the core stops on a NACK, with address and data NACK cases in the regression
  * ✅ [apb_sdram](units/apb/apb_sdram/README.md) — Register map, command lifecycle, and `SD_ASYNC` CDC modes documented; protocol-level WRITE/READ regression plus a second `SD_ASYNC=1` instance exercising the toggle-handshake crossing added alongside the APB register smoke test
  * ✅ [apb_sdcard](units/apb/apb_sdcard/README.md) — Protocol-level regression added against an in-testbench SD-card model (real CRC7/CRC16): R48/R136 command responses and CMD17/CMD24 4-bit data blocks; found and fixed a response-CRC7 bit-range bug in `sd_sdio_core`. Passes under Vivado xsim too (46/46, `VER-025` closed 2026-12-01); a physical microSD card is still to be tried (`HW-006`)

### Avalon

* ✅ avalon
  * ✅ [avalon_memory_mapped](units/avalon/avalon_memory_mapped/README.md)
  * ✅ [avalon_stream](units/avalon/avalon_stream/README.md)
  * 🔧 [avalon_memory_mapped_traffic_generator](units/avalon/avalon_memory_mapped_traffic_generator/README.md) — **Behavioral**; Avalon-MM read and write bursts of 1-128 beats, performance counters and the `cfg_transaction` encoding are implemented and tested against a bursting slave with back-pressure; the memory test writes a window, reads it back and counts mismatches

### AXI / AXI-Stream

* ✅ axim
  * ✅ [axim_axis_dma](units/axim/axim_axis_dma/README.md) — UVM bench passes under Vivado xsim (1,474 beats compared) and Questa (1,461), 0 FAIL (`VER-025` closed 2026-12-01)
  * ✅ [axim_bram](units/axim/axim_bram/README.md) — one write in flight; a second write no longer loses a B response (`BUG-076`, with gpio, i2c and spi; passes in Verilator 5.052, 2026-12-08, 33 checks; changed 2026-12-07)
  * ✅ [axim_fifo](units/axim/axim_fifo/README.md) — rewritten 2026-12-07: ARVALID no longer waits for ARREADY or drops early, RREADY follows FIFO full, ARSIZE follows the width, RRESP captured (`BUG-075`; passes in Verilator 5.052, 2026-12-08, 85 checks)
  * ✅ [axim_gpio](units/axim/axim_gpio/README.md)
  * ✅ [axim_i2c](units/axim/axim_i2c/README.md)
  * ✅ [axim_spi](units/axim/axim_spi/README.md)
  * 🔧 [axim_sram](units/axim/axim_sram/README.md) — **Simulation Verified** AXI4-Lite slave (D = 16/32/64, byte strobes, SLVERR outside the window) for a 16-bit external SRAM, on the `sram_controller` strobe core with read wait states, write setup, pulse and hold in clocks, and `wait_i`; in `asic_top` with `LB#`/`UB#` pins since 2026-12-22 and one read wait state and a setup and hold clock around each write since 2026-12-23 (`FEAT-046`, simulation); still 🔧 pending hardware
  * 🔧 [axim_uart](units/axim/axim_uart/README.md) — **Simulation Verified (untested in this environment)** working AXI4 slave register file (new; was fully undriven before) driving TX/RX via shared `peripheral/uart` IP; RX fixed 9600 8N1 by design, parity/5-8 bit widths on TX still open
  * ✅ [axim_vga](units/axim/axim_vga/README.md)
  * 🔧 [axim_xbar](units/axim/axim_xbar/README.md) — **Simulation Verified** AXI4 N×M crossbar (round-robin with grant lock, ID widening, one slave at a time per master, DECERR slave) and `axim_sync_sram`, an AXI4 slave for synchronous SRAM whose `BW_n` come straight from `WSTRB`; regression 20/20 and 13/13 mutations caught (Verilator 5.020, 2026-12-18); in `asic_top` since 2026-12-22 (`FEAT-046`)
  * 🔧 [axim_to_axil](units/axim/axim_to_axil/README.md) — **Simulation Verified** AXI4 to AXI4-Lite bridge (FIXED/INCR/WRAP bursts split into beats, IDs kept, wrong WLAST answered with SLVERR), between `axim_xbar` and `axim_sram`/`axim_uart` in `asic_top` (Verilator 5.052, 2026-12-22)
  * ✅ [axim_master_bfm](units/axim/axim_master_bfm/README.md)
* ✅ axis
  * ✅ [axis_buffer](units/axis/axis_buffer/README.md) — rewritten as a one-entry pipeline register: the old FSM dropped a beat under back-pressure and deadlocked a sink that waits for TVALID (`BUG-074`, passes in Verilator 5.052, 2026-12-08, 35 checks; changed 2026-12-07)
  * ✅ [axis_to_axim_dma](units/axis/axis_to_axim_dma/README.md) — honors TKEEP and reports BRESP/RRESP (`BUG-067`, closed 2026-11-30); passes in Verilator, xsim and Questa
  * ✅ [axis_to_fifo](units/axis/axis_to_fifo/README.md)

### Basic Logic

* ✅ [basic_combinational_logic](units/basic_combinational_logic/README.md)
  * ✅ [bit_wise](units/basic_combinational_logic/bit_wise/README.md)
  * ✅ [gray_code](units/basic_combinational_logic/code/gray_code/README.md)
  * ✅ [decoder](units/basic_combinational_logic/decoder/README.md)
  * ✅ [encoder](units/basic_combinational_logic/encoder/README.md)
  * ✅ [logical](units/basic_combinational_logic/logical/README.md)
  * ✅ [parallel_in_serial_out](units/basic_combinational_logic/parallel_in_serial_out/README.md)
  * ✅ [serial_in_parallel_out](units/basic_combinational_logic/serial_in_parallel_out/README.md)
  * ✅ [unary](units/basic_combinational_logic/unary/README.md)
* ✅ basic_synchronous_logic
  * ✅ [clock_divider](units/basic_synchronous_logic/clock_divider/README.md)
  * ✅ [counter](units/basic_synchronous_logic/counter/README.md) — bench passes (2026-11-24, `VER-023`)
  * 🔧🔌 [debounce](units/basic_synchronous_logic/debounce/README.md) — 🔌 inside hardware-verified images: the ML505's buttons and the ZedBoard board shell's buttons (SNES pad 1, 2026-12-04). **Behavioral**; synchronizer plus saturating-counter filter for one board input, used for the ML505's buttons. Bench passes in Verilator (2026-12-08)
  * ✅ [dff](units/basic_synchronous_logic/dff/README.md)
  * ✅ [edge_detect](units/basic_synchronous_logic/edge_detect/README.md) — bench passes (2026-11-24, `VER-023`)
  * ✅ [even_counter](units/basic_synchronous_logic/even_counter/README.md)
  * ✅ [odd_counter](units/basic_synchronous_logic/odd_counter/README.md)
  * ✅ [ring_counter](units/basic_synchronous_logic/ring_counter/README.md)
  * ✅ [shift_register](units/basic_synchronous_logic/shift_register/README.md)
  * ✅ synchronizer
    * ✅ [hand_shake_synchronizer](units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md)
    * ✅ [two_stage_synchronizer](units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md)
    * ✅ [pulse_event_synchronizer](units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/README.md) — **Simulation Verified**; single-cycle events across clock domains with no silent loss (busy/drop report every refused event): toggle, 4-phase handshake, or Gray-coded counter for back-to-back events; `REL-01`, `CPU-04` (2026-12-05)
    * ✅ [reset_synchronizer](units/basic_synchronous_logic/synchronizer/reset_synchronizer/README.md) — **Simulation Verified**; asynchronous assertion, release after `STAGES` clock edges; the reset-domain crossing contract for `REL-01` (2026-12-05)
  * ✅ [toggle_dff](units/basic_synchronous_logic/toggle_dff/README.md)

### Audio

* ✅ audio
  * ✅ [sample_engine](units/audio/sample_engine/README.md) — **Hardware Verified** inside Greek on the ZedBoard (2026-12-30): 16 voices of 16-bit samples from memory, any pitch, loops, sliding stereo volumes; made for Greek

### Cache / CPU / Crypto

* ✅ [cache](units/cache/README.md)
  * ✅ [direct_mapped_cache_controller](units/cache/direct_mapped_cache_controller/README.md)
* ✅ cpu
  * ✅🔌 [mips32_1](units/cpu/mips32_1/README.md) — 🔌 inside hardware-verified images: the core of `mips32_1x1` (ML505, A-E4GX GX75) and `mips32_1x4` (QMTECH EP4CGX150). Runs firmware on three boards inside `mips32_1x1` and `mips32_1x4`. Since the last update: branch-likely annulment, Coprocessor Unusable and the missing address errors (`BUG-055`); correctly rounded single-precision FPU in FCSR.RM with denormals (`BUG-066`); multi-cycle CVT.W.S/CVT.S.W; an `FPU_ENABLE` parameter to build without CP1; a 28-step iterative FPU divider; CP0 PRId/Config/Config1 and per-core performance counters. The OS smoke bench passes since `VER-041` (2026-12-09: the bench was at fault, not the core). Since 2026-12-09 (`FEAT-051`): the 4KEc TLB (16 dual entries), and an R3000A mode, the PS1's CPU, with its COP0 debug registers, the R3010 FPU in single and double precision and an optional R3000 TLB (`TLB_ENABLE`); the FPU's NaNs follow legacy MIPS, as its FIR says (`BUG-082`, `BUG-084`)
    * ✅ [alu](units/cpu/mips32_1/alu/README.md)
    * ✅ [coprocessor_0](units/cpu/mips32_1/coprocessor_0/README.md)
    * ✅ [coprocessor_1](units/cpu/mips32_1/coprocessor_1/README.md) — the FPU: single precision in the MIPS32 mode; with `R3000A = 1` the R3010's rules and its D format (2026-12-12)
    * ✅ [data_memory](units/cpu/mips32_1/data_memory/README.md)
    * ✅ [instruction_decoder](units/cpu/mips32_1/instruction_decoder/README.md)
    * ✅ [instruction_memory](units/cpu/mips32_1/instruction_memory/README.md)
    * ✅ [memory_management_unit](units/cpu/mips32_1/memory_management_unit/README.md)
    * ✅ [program_counter](units/cpu/mips32_1/program_counter/README.md)
    * ✅ [registers](units/cpu/mips32_1/registers/README.md)
    * ✅ [sw](units/cpu/mips32_1/sw/README.md)
  * 🔧🔌 [mips32_1x1](units/cpu/mips32_1x1/README.md) — **Hardware Verified**: runs firmware on the ML505 (ZBT SRAM, LCD, VGA framebuffer, 256 MB DDR2 soak; `HW-029` for the rest) and on the A-E4GX GX75 at 25 MHz next to PCIe and DDR2 (`HW-030` open)
  * 🚧 [mips32_1x2](units/cpu/mips32_1x2/README.md) — its `boot_rom_ahb` now loads `HEX_FILE` under ISE and serves the ML505 image
  * 🚧🔌 [mips32_1x4](units/cpu/mips32_1x4/README.md) — **Hardware Verified** on the QMTECH EP4CGX150 (programs run since 2026-11-19; per-core run control, I-caches and write-through D-caches with snoop invalidation, on by default). Interrupt controller with 8 IPI bits per core; JTAG debug (`mips32_1x4_debug`, `HW-017`) built, simulated and fitted (104,300 LEs, CPU Fmax 29.19 MHz), not yet run on the board. Shared L2 and hardware coherency open (`FEAT-015`)
  * ✅🔌 [mos_6502](units/cpu/mos_6502/README.md) — 🔌 inside a hardware-verified image: the CPU of `nes` on the ZedBoard (2026-12-09), earlier on the ML505 (2026-11-28, Super Mario Bros. 3). Official instructions take their NMOS cycle counts and `nestest` passes (2026-11-28); the NES Gate X CPU ROMs (`instr_timing`, `instr_misc` dummy reads) pass since 2026-12-08 (`BUG-064` closed)
    * ✅ [sw](units/cpu/mos_6502/sw/README.md)
  * ✅🔌 [zil_z80](units/cpu/zil_z80/README.md) — 🔌 inside hardware-verified images: the CPU of `sms` and the sound CPU of `md` and `ng` on the ZedBoard (2026-12-16). Full instruction set with the undocumented forms and flag bits; ZEXDOC and ZEXALL both pass, 67 of 67 groups (2026-12-12). UM0080 T-state totals, and every bus cycle starts on a Z80's T-state; IM 0 runs prefixed instructions from the bus. Ran on the ML505 inside the SMS image (2026-12-01)
  * 🔧🔌 [mot_68000](units/cpu/mot_68000/README.md) — 🔌 inside hardware-verified images: the main CPU of the ZedBoard Mega Drive and Neo Geo (2026-12-16) and the 32X (2026-12-20). Meets a 16.67 MHz CPU clock on OSU018 standard cells pre-layout; the Saturn's sound CPU, on the ZedBoard since 2026-12-26. Gates 0-13 complete: every instruction in every addressing mode (a vasm-assembled self-checking suite, `make regression`, and the third-party MCL68 opcode test with 18 documented EASy68K errata), the full exception and interrupt model, bus fidelity at half-clock resolution, and datasheet cycle counts (seven documented exceptions). Gates 14-18 are `FEAT-054`: `make step_check` passes all 317,500 SingleStepTests/m68000 vectors, in state and in bus order (rev 1.44), and `make golden_check` 366 of 373 MAME recordings of bus errors, interrupts and divides by zero, the other seven a known difference (rev 1.47). Rev 1.40 adds `/BERR` in M6800 waits, TAS as one bus cycle and the address float; rev 1.41 a plain `o_halted` output (`BUG-092`); rev 1.42 a bus error on JSR's destination at the right clock (`VER-069`). rev 1.44 reads the program in the chip's order (Gate 14). The ZedBoard Mega Drive image has run with rev 1.46 (2026-12-24, Streets of Rage 3), and so have the Neo Geo image (`Metal Slug 3`) and the 32X image (2026-12-25, `NBA Jam`; its save is in question); no board image has rev 1.47
  * 🚧🔌 [ricoh_5a22](units/cpu/ricoh_5a22/README.md) — 🔌 inside a hardware-verified image: the CPU of `snes` on the ZedBoard (2026-12-04). **Simulation Verified** on its own: 65C816-based SNES CPU core; Gates 0-9 complete (the full 65816 instruction set in emulation and native mode, all addressing modes, interrupts, and cycle-exact bus timing). Passes a 313-check directed regression, the Klaus Dormann 6502 functional test, and the third-party `cputest-full` 65816 ROM (1,610 tests); Quartus on the EP4CGX150 gives 3,440 LEs at 43.34 MHz. The SNES hardware around it lives in [consoles/snes](units/consoles/snes/README.md): clocking, math, timers, joypad, DMA/HDMA, the WRAM port, an APU with an S-DSP, and a PPU with a renderer (Gates 10-14, `FEAT-035`). Interlace is not modelled. It runs on the ZedBoard (Hardware Verified 2026-12-04; with sound and cartridges of up to 4 MB from an SD card since 2026-12-06); a QMTECH EP4CGX150 image with VGA and audio builds but has not run on that board. All 5A22 and SNES gates are complete (`FEAT-035`, closed 2026-11-29).
  * 🚧🔌 [sony_spc700](units/cpu/sony_spc700/README.md) — 🔌 inside a hardware-verified image: the sound CPU of `snes` on the ZedBoard, heard since 2026-12-06. **Simulation Verified** SPC700 core of the SNES APU: all 256 opcodes, cycle counts checked against a reference table (712 checks), and the third-party `spctest` ROM (1,368 tests) passes on the full system. Quartus on the EP4CGX150 gives 1,968 LEs at 57.60 MHz. Dummy reads are not modelled. The SNES gates closed with `FEAT-035` on 2026-11-29.
  * ✅🔌 [huc_6280](units/cpu/huc_6280/README.md) — 🔌 inside a hardware-verified image: the CPU of `tg16` on the ZedBoard (core complete; runs `Bonk's Adventure` in the TG16 on the ZedBoard, 2026-12-04)
  * 🚧🔌 [hit_sh2](units/cpu/hit_sh2/README.md) — 🔌 inside a hardware-verified image: both SH-2s of the ZedBoard 32X (2026-12-20, `FEAT-095`). Hitachi SH-2 (SH7604) for the Sega Saturn and the 32X; **Simulation Verified**: the whole instruction set, delayed branches, exceptions and interrupts in the five-stage pipeline with the manual's cycle counts (318 of 318 programs match the reference interpreter `sh2_ref.py`), and one core fits in 5,392 LUTs at 53.0 MHz on the XC7Z020 (2026-12-13). On-chip modules (Saturn Gate 2): interrupt controller, division unit, free-running and watchdog timers, bus-controller registers, cache and DMAC are in; two cores take 21,591 LUTs at 57.27 MHz (fit checkpoint 1), and one passes eight directed programs on the ZedBoard (2026-12-14). The serial port (SCI) passes in simulation, linking the 32X's two SH-2s (2026-12-20); the Saturn keeps the stub (`SCI` = 0)
* ✅ crypto
  * ✅ [crc](units/crypto/crc/README.md)
  * ✅ [sha_256_hmac](units/crypto/sha256_hmac/README.md) — **Timing Closed** on Artix-7 (`xc7a35tcpg236-1`, Vivado 2023.2): iterative, one round per clock, 2,808 LUTs, Fmax 151 MHz; Quartus `EP4CGX75` Fmax 110 MHz; builds with XST for the ML505 (`HW-022`, closed 2026-11-30). Passes in Verilator, xsim and Questa. Not yet run on hardware
  * ✅ [common](units/crypto/common/README.md)

### Computer / Consoles

Whole-system recreations built on the CPU cores above. Board images live under `iadtm_fpga/`. The status tables in the two `CATEGORY.md` files are older than the entries here.

* 🚧 [computer](units/computer/CATEGORY.md)
  * 🚧 [sgi_iris_4d340](units/computer/sgi_iris_4d340/README.md) — SGI IRIS 4D/340 (IP7) for the GX150; **Unassessed**, no RTL yet. Planning: Gate 0 mostly done, Gates 1-2 under way; a Python reference model runs the CPU PROM through its power-on diagnostics (`FEAT-045`)
  * 🚧 [sgi_iris_4d70](units/computer/sgi_iris_4d70/README.md) — SGI Professional IRIS 4D/70 (IP4); **Unassessed**, no RTL yet. Planning: a Python reference model runs the CPU PROM from power-on to the command monitor's `>>` prompt (`FEAT-088`)
* 🚧 [consoles](units/consoles/CATEGORY.md)
  * 🚧🔌 [greek](units/consoles/greek/README.md) — a console of our own: `hit_sh2`, `sprite_engine`, `triangle_engine` and `sample_engine`, 640 x 480. A C program moves sprites: in simulation every pixel of three pictures is right, and the [ZedBoard](../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md) shows it on VGA (**Hardware Verified** for the demo, 2026-12-30) and plays a recorded fight from DDR; music and effects, heard on the board; the first level of its game can be played with a USB controller
  * ✅🔌 [nes](units/consoles/nes/README.md) — **Hardware Verified** on the ZedBoard (2026-12-09: `Castlevania III` with picture, sound and a USB controller; 2026-12-16: `Super Mario Bros. 3` from the SD card); earlier on the ML505 (2026-11-28), whose image has since been removed. Gates up to X pass in simulation (91 public test ROMs), and Gate Z closed on the ZedBoard (2026-12-20, `VER-032`): `Punch-Out!!` (MMC2), `Mega Man 2`, `Metroid`, `The Legend of Zelda`, `Contra` and `Super Mario Bros. 3` run with picture, sound and a USB controller, judged by eye and ear. `make jtag_bit GAME=` swaps the built-in game without a new place and route.
  * ✅🔌 [md](units/consoles/md/README.md) — Sega Mega Drive / Genesis on `mot_68000` and `zil_z80`, one 53.693175 MHz master clock; **Hardware Verified** on the ZedBoard (2026-12-16: Streets of Rage 3 from the SD card, YM2612 and PSG sound, USB controller). Gates 0-9 in simulation: cartridges with battery RAM; homebrew and one commercial game compared with MAME; pads; Z80 with bank window; YM2612 and PSG sound; VDP ports, FIFO, memories, H32/H40 timing, interrupts, planes, window, scrolling, sprites, shadow/highlight, DMA
  * ✅🔌 [ng](units/consoles/ng/README.md) — Neo Geo AES on `mot_68000` and `zil_z80`; **Hardware Verified** on the ZedBoard (2026-12-16: `Samurai Shodown IV` from the SD card with the AES system ROM, picture, sound, USB controller). All gates are complete: every sound source of the YM2610 matches its reference sample for sample, all 18 ngdevkit examples match MAME frame for frame and in sound, and six commercial games run in simulation, among them `Metal Slug 3`, `Garou` and `Metal Slug X` with their cartridge hardware; those three run on the ZedBoard from the SD card too (2026-12-23). Left on the board: the build that reads the card at 12 MHz again, from 8 (`BUG-101`)
  * 🚧🔌 [ps1](units/consoles/ps1/README.md) — (its board is the [XC7K325T](../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md) since 2026-12-27, simulated there so far; the ZedBoard results are from before) PlayStation on `mips32_1` in its R3000A mode; **Hardware Verified** on the ZedBoard, with memories in the PS DDR, picture, sound and a USB controller. CPU, COP0, exceptions and interrupts; all 22 GTE commands; every GP0 drawing command; 24 SPU voices with reverb; DMA; root counters; pads; a CD-ROM drive Hardware Verified with a disc image on an SD card (2026-12-16). The user's SCPH-5501 BIOS boots on the ZedBoard, and `Silent Hill` plays its opening film through the MDEC at its full 15 frames a second. With VRAM in the PS DDR (`FEAT-091`), `Silent Hill`'s title and 3D scenes are clean on the board (rev 1.23, 2026-12-19); rev 1.30 (32 KB CPU caches, posted stores, the load slot) runs the start of the first street at 27 frames a second (2026-12-24). It also starts from the board's own SD slot, with no PC (2026-12-27). Left: XA-ADPCM on the board, memory cards, SIO1 and conformance ROMs (`FEAT-040`), and speed (`FEAT-091`). `make xilinx_synth` leaves the memories to a board's DDR
  * 🚧🔌 [sms](units/consoles/sms/README.md) — ran on the ML505 (2026-12-01: ball demo on DVI/VGA, cartridge in the ZBT SRAM over JTAG); that image has since been removed. The ZedBoard image (the sign-off board: cartridge in block RAM, VGA, sound through the ADAU1761, pads) is Hardware Verified (2026-12-16): `Alex Kidd in Miracle World` from the SD card with picture, sound and a USB controller. Phases P0-P4 pass in simulation
  * 🚧🔌 [snes](units/consoles/snes/README.md) — **Hardware Verified** on the ZedBoard (2026-12-04, [`zedboard_xc7z020/snes`](../iadtm_fpga/xilinx/zedboard_xc7z020/snes/README.md)): VGA picture and pad 1 from the board's buttons and switches, running the built-in demo, the PeterLemon `RotZoom`, `Rings` and `Mode7HDMA` test ROMs, and `Perspective` (128 KB) from a Digilent PmodSD. Since 2026-12-06 it has sound through the ADAU1761 and takes cartridges of up to 4 MB from the SD card through the PS DDR: `Super Mario World` plays with a USB controller (2026-12-16). Cartridges with a coprocessor do not run (`FEAT-096`, the DSP-1). New parameter `CART_LAT` fixes a CPU read ending as HDMA lets go with a slow cartridge. **Timing Closed** on the QMTECH EP4CGX150 (19,573 LEs, 30.34 MHz master clock against 21.48 MHz needed), never loaded on that board (not required: the ZedBoard is the sign-off board). Gates 10-14 complete (`FEAT-035`, closed 2026-11-29)
  * 🚧🔌 [s32x](units/consoles/s32x/README.md) — Sega 32X, being built around `md` with two `hit_sh2`. Gates 0-7 are closed: in simulation our demo, the 240p Test Suite and three homebrew programs run. Both SH-2s start from a cartridge, share it with the Mega Drive, draw with the 32X's VDP and play its PWM, mixed with the Mega Drive's picture and sound. **Hardware Verified** on the ZedBoard (Gate 7, 2026-12-20): our demo passes its board test, and `After Burner Complete`, `Knuckles' Chaotix`, `NBA Jam Tournament Edition` and `Star Wars Arcade` play, loaded into the DDR (2026-12-20 to 12-23). The newest image, which writes saves back to the SD card, meets timing by 0.003 ns (47,004 LUTs, 2026-12-25) and has not been on the board. Next: games from the SD card (Gate 8, `FEAT-095`)
  * 🚧🔌 [ss](units/consoles/ss/README.md) — (its board is the [XC7K325T](../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/README.md) since 2026-12-27, simulated there so far; the ZedBoard results are from before) Sega Saturn on two `hit_sh2`, with `mot_68000` for sound; **Hardware Verified** in part on the ZedBoard: the US BIOS 1.01a with its picture (2026-12-20), USB controllers as the pads (2026-12-23) and its sound (2026-12-26); [gates](units/consoles/ss/doc/SS_GATES.md). Gates 0-2 done (structure, the SH-2 and its on-chip modules). Gates 3 and 4 (the two CPUs and memories, the SCU) pass in simulation and on the ZedBoard, where the US BIOS 1.01a reaches its frame loop; their measurements on a real Saturn are deferred, as the user's does not power on. Gate 5 (VDP2's scroll planes): the BIOS's language screen on the ZedBoard's monitor (2026-12-20). Gate 6 (VDP1 and the sprite layer): all 7 steps, on the ZedBoard too (2026-12-22). Gate 7 (the SCSP and the sound CPU): all 6 steps built, every sample equal to our model in simulation, the test tones and the BIOS's sounds heard on the ZedBoard; open: the effects DSP on the board (off by default), the BIOS sound against the model, two planted cache faults no check catches. Gate 9: the pad part done; backup RAM and the port pins left. Gates 8 and 10-13 (the rest of VDP2, CD, the board image, compatibility, timing) not started; the discs wait for the XC7K325T board. Fit is the main risk: 93% of the XC7Z020's LUTs and 99.6% of its slices are used (`FEAT-082`)
  * 🚧🔌 [tg16](units/consoles/tg16/README.md) — (the TurboDuo and SuperGrafx are on the [XC7K325T](../iadtm_fpga/xilinx/qmtech_xc7k325t/tg16/README.md) since 2026-12-27, simulated there so far) TurboGrafx-16 on `huc_6280`; **Hardware Verified** on the ZedBoard (2026-12-04, [`zedboard_xc7z020/tg16`](../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md)): `Bonk's Adventure` (384 KB, built into block RAM) plays with VGA picture and every pad input, and stereo sound through the ADAU1761 (2026-12-05). VDC and VCE rewritten to the real chips on one clock (2026-12-04); every bench passes. Since then: HuCards of up to 384 KB from the SD card, with a USB controller (2026-12-16); the TurboDuo build (`DUO=1`) runs `Exile` (2026-12-07) and `Rondo of Blood` (2026-12-09) from an SD card, other discs untried (`FEAT-049`), and loads HuCards over 384 KB and the System Card from the SD card, with `Bonk 3` (1 MB) run on the board (2026-12-19, `FEAT-093`); the SuperGrafx runs `1941` and `Daimakaimura` on the board from JTAG (2026-12-19); the Arcade Card passes in simulation only (`FEAT-050`)

### Display / DSP / Ethernet

* ✅ display
  * ✅🔌 [seven_segment](units/display/seven_segment/README.md) — **Hardware Verified** on the Basys 2 and the RZRD EP4CE6 (2026-11-23); bench passes
  * ✅🔌 [vga](units/display/vga/README.md) — **Hardware Verified**: `vga_syn_counters` times the ZedBoard board shell's VGA output (test patterns on a monitor, 2026-12-04, CHANGELOG 2.50) and the ML505's CH7301C DVI output that the NES and SMS images run on. `vga_controller` and `vga_pixel_ram` have not been recorded on hardware
  * 🔧 [hdmi](units/display/hdmi/README.md) — **Behavioral** video/TMDS prototype (DVI mode, persistent DC-balance via the `dvi` TMDS encoder, self-checking bench); pseudo-serial output and no data islands
  * 🔧 [display_port](units/display/display_port/README.md) — **Behavioral** link prototype with standard 8b/10b lane encoding, an AUX transaction engine, DPCD exchange, sink-driven link training and two self-checking benches; scrambling and a physical transceiver remain incomplete
  * ✅🔌 [dvi](units/display/dvi/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-05, with `TECHNOLOGY="SERIES7"` (ODDR outputs) through the Sipeed PMOD DVI; real TMDS encoder (DC-balance/running-disparity), 10:1 serializer and pixel-position outputs, passing simulation regression including an end-to-end `dvi_tx` bench, and clean under XST. Not the right unit for boards (e.g. ml505) whose DVI connector is fed by a Chrontel CH7301C rather than raw TMDS - that driver is board-local (chip-specific, not reusable IP): see `iadtm_fpga/xilinx/ml505_xc5vlx50t/ip/ch7301c`
* ✅ dsp
  * ✅ [dds](units/dsp/dds/README.md)
  * ✅ [phase_generator](units/dsp/phase_generator/README.md)
  * ✅ [sat_res](units/dsp/sat_res/README.md) — **Simulation Verified** signed resize
* ✅🔌 [ethernet](units/ethernet/README.md) — **Hardware Verified** (2026-12-05, ZedBoard, through the 10BASE-T PHY in `pmod/iCESugar_ethernet`: ARP, ping and UDP with a PC) MAC datapath (8-bit GMII side, AXI-Stream payload) with a Clause 22 MDIO master; TX padding, underrun abort and 1522-byte VLAN frames added (`BUG-068`, closed 2026-11-30). 87/87 in Verilator, Vivado xsim and Questa. GMII clock enables (`gmii_tx_ce`, `gmii_rx_ce`) added 2026-12-05 for slower PHYs (87/87 in xsim with them tied high)

### FIFO / Graphics / Math / Memory

* ✅ fifo
  * ✅ [fifo_asynchronous](units/fifo/fifo_asynchronous/README.md)
  * ✅ [fifo_synchronous](units/fifo/fifo_synchronous/README.md)
  * ✅ [fifo_to_axim](units/fifo/fifo_to_axim/README.md)
  * ✅ [fifo_to_axis](units/fifo/fifo_to_axis/README.md)
  * ✅ [fifo_to_bram](units/fifo/fifo_to_bram/README.md)
* ❌ graphics
  * 🚧🔌 [sprite_engine](units/graphics/sprite_engine/README.md) — **Hardware Verified** inside `greek` on the ZedBoard: it draws sprites of any size, turn or slant, sharp or smooth, opaque, see-through or glowing, cut off by windows or meshed, with textures of 4 to 32 bits, before or behind a picture from another unit, and reports which groups of them touch; open is comparing `STAT_LINE` on the board with the clock budget (`FEAT-057`). Registers, list loader, sprite search, line buffers, texture cache, scaling and turning, the smooth filter with soft edges, blending, clip windows, mesh, collisions and the incoming background equal the C++ reference model in simulation, every limit is checked row by row (2026-12-31), build step 8 of 9 of the [design specification](units/graphics/sprite_engine/doc/SPRITE_ENGINE_SPEC.md)
  * 🚧 [triangle_engine](units/graphics/triangle_engine/README.md) — **step 5 of 6**: shaded, see-through and textured triangles with depth and added light, line by line, 320 x 240, behind the sprites of `greek`, there on the ZedBoard; its [specification](units/graphics/triangle_engine/doc/TRIANGLE_ENGINE_SPEC.md) and [plan](units/consoles/greek/doc/GREEK_3D_PLAN.md)
* ✅ math
  * ✅ [fixed_point](units/math/fixed_point/README.md)
    * ✅ [add](units/math/fixed_point/add/README.md)
    * ✅ [compare](units/math/fixed_point/compare/README.md)
    * ✅ [cordic](units/math/fixed_point/cordic/README.md)
      * ✅ `cordic` - rotation or vectoring in circular, linear or hyperbolic coordinates (passes in Verilator 5.052, 2026-12-08, 658 checks; changed 2026-12-07)
      * ✅ `cordic_function` - sin/cos, magnitude/atan2, exp/sinh/cosh, ln, sqrt and divide on Q-format numbers (passes in Verilator 5.052, 2026-12-08, 916 checks; changed 2026-12-07)
      * ✅ `cordic_rotation` - Iterative circular rotation (`cordic_rotate` wraps it)
      * ✅ `cordic_stage` - Single circular iteration
    * ✅ [count_leading](units/math/fixed_point/count_leading/README.md) — count output widened to `clog2(D+1)` bits so a count of D no longer wraps to 0 (2026-12-02; not yet simulated)
    * ✅ [divide](units/math/fixed_point/divide/README.md) — all six architectures implemented (restoring, non-restoring, radix-4 SRT, Newton-Raphson, Goldschmidt, digit recurrence); `make verilator_sim` passes 4,038 vectors each in CI (2026-12-08)
    * ✅ [exponentiate](units/math/fixed_point/exponentiate/README.md)
    * ✅ [fused_multiply_add](units/math/fixed_point/fused_multiply_add/README.md)
    * ✅ [multiply](units/math/fixed_point/multiply/README.md)
    * ✅ [shift_rotate](units/math/fixed_point/shift_rotate/README.md)
    * ✅ [square_root](units/math/fixed_point/square_root/README.md) — rewritten as a digit-by-digit root, correct for any width (passes in Verilator 5.052, 2026-12-08; changed 2026-12-07)
    * ✅ [trigonometric](units/math/fixed_point/trigonometric/README.md)
      * ✅ `sine`
      * ✅ `cosine`
      * ✅ `tangent`
      * ✅ `cosecant`
      * ✅ `secant`
      * ✅ `cotangent`
      * ✅ `angle_reduction`
      * ✅ `undefined_detector`
      * ✅ [cos_wave](units/math/fixed_point/trigonometric/cos_wave/README.md) — table replaced with a real cosine (passes in Verilator 5.052, 2026-12-08; changed 2026-12-07)
      * ✅ [sin_wave](units/math/fixed_point/trigonometric/sin_wave/README.md) — table replaced with a real sine (passes in Verilator 5.052, 2026-12-08; changed 2026-12-07)
  * ✅ [floating_point](units/math/floating_point/README.md) — binary32 or binary64: add/subtract, multiply, divide and compare take `D = 32` or `64` (2026-12-12; binary32 unchanged bit for bit); NaNs follow legacy MIPS: a signalling NaN or an invalid operation gives the default NaN and V, a quiet NaN passes through (`BUG-082`)
    * ✅ [add_subtract](units/math/floating_point/add_subtract/README.md)
    * ✅ [compare](units/math/floating_point/compare/README.md)
    * ✅ [divide](units/math/floating_point/divide/README.md) — 28-step restoring recurrence instead of a 52-bit divide: 7,825 to 2,106 LEs, same ports and results (2026-12-01)
    * ✅ [multiply](units/math/floating_point/multiply/README.md)
  * ✅ vector
    * ✅ [vector_rotation](units/math/vector/vector_rotation/README.md) — circular CORDIC rotation, a `cordic` wrapper (passes in Verilator 5.052, 2026-12-08, 11 checks; changed 2026-12-07)
    * ✅ [vectoring](units/math/vector/vectoring/README.md) — magnitude and atan2 by CORDIC vectoring, a `cordic` wrapper (passes in Verilator 5.052, 2026-12-08, 18 checks; changed 2026-12-07)
* ✅ memory
  * 🧪 [ddr_arb](units/memory/ddr_arb/README.md) — **Simulation Verified** by a 22-test directed regression
  * ✅ [bram_to_fifo](units/memory/bram_to_fifo/README.md)
  * ✅ [ecc_memory](units/memory/ecc_memory/README.md) — the Sky130 hard-macro path (`SKY130_SRAM`), with the scrubber, passes in simulation against the OpenRAM model (2026-12-21, `VER-044`); LibreLane not run
  * ✅🔌 [simple_dual_port_memory](units/memory/simple_dual_port_memory/README.md) — 🔌 inside a hardware-verified image: work RAM and cartridge ROM in `tg16` on the ZedBoard (2026-12-04)
  * ✅🔌 [true_dual_port_memory](units/memory/true_dual_port_memory/README.md) — 🔌 inside a hardware-verified image: VRAM and palette RAM in `tg16` on the ZedBoard (2026-12-04)
  * ✅🔌 [zbt_sram_controller](units/memory/zbt_sram_controller/README.md) — **Hardware Verified** on the ML505 (2026-11-25): random-access ZBT/NoBL SRAM controller and `sram_walking_bist`, passing at 25 MHz. Bench `zbt_sram_controller_tb` passes in Verilator (2026-12-08)

### Peripheral / Wishbone

* ✅ peripheral
  * ✅🔌 [i2c](units/peripheral/i2c/README.md) — 🔌 inside hardware-verified images: `i2c_master` sets up the ADAU1761 for TG-16 sound on the ZedBoard (2026-12-05) and the CH7301C DVI encoder under `nes` and `sms` on the ML505. SCL and SDA now pass two-flop synchronizers in `i2c_master` and `i2c_slave` (2026-12-08; not yet simulated)
  * ✅🔌 [adau1761](units/peripheral/adau1761/README.md) — **Hardware Verified** on the ZedBoard (2026-12-05, TG-16 sound); ADAU1761 audio codec (the ZedBoard's): I2C setup through `i2c_master`, then 16-bit stereo I2S playback, MCLK = 512 x fs, no codec PLL; bench passes (35 checks), first used by the ZedBoard TG-16
  * ✅ [sdram](units/peripheral/sdram/README.md)
  * 🚧 [tang_sdram](units/peripheral/tang_sdram/README.md) — Sipeed TANG SDRAM V1.1 (64 MB, 2x20 header) wrapper over `sdram_512m16_controller`, with the header pinout; bench passes, not yet on hardware; the pinout has not been metered and no board instantiates it (`HW-033`)
  * ✅ [spi](units/peripheral/spi/README.md)
  * 🔧 [sysace](units/peripheral/sysace/README.md) — **Behavioral**; async MPU bus master and a detection/read BIST for the Xilinx SystemACE CompactFlash controller, register map cross-derived from Xilinx EDK 14.7 sources. Built into the ML505 image; Gate 5 not yet checked on the board. Bench `sysace_mpu_controller_tb` passes in Verilator (2026-12-08)
  * ✅ [uart](units/peripheral/uart/README.md)
  * ✅ [scn2681](units/peripheral/scn2681/README.md) — SCN2681 dual UART for the SGI 4D/70 (`FEAT-088`): 185 checks pass in Verilator (2026-12-22); not run on a board or with the SGI PROM
  * ✅ [i8254](units/peripheral/i8254/README.md) — 8254 interval timer for the SGI 4D/70 (`FEAT-088`): 47 checks pass in Verilator (2026-12-22); not run on a board or with the SGI PROM
  * 🚧 [omdazz_vga_sdcard](units/peripheral/omdazz_vga_sdcard/README.md) — OMDAZZ VGA (RGB565 ladder) & microSD module on the RZRD EP4CE6 through the OMDAZZ adapter: header map and JTAG pin-coupling scan; green and one 5-bit channel measured, the rest of the mapping open (`BUG-053`)
  * ✅ [pmod](units/peripheral/pmod/CATEGORY.md) — Demos for add-on Pmod modules on the Basys 2 (XC3S100E, ISE 14.7) and the ZedBoard (Zynq-7000, Vivado 2024.2). Basys 2 units are **Timing Closed** with ISE 14.7 against their UCF (full flow rebuilt 2026-11-15) unless marked otherwise; `digilent_sd`, `sipeed_btn4`, `sipeed_sd_reader`, `iCESugar_ethernet`, `iCESugar_vga`, `iCESugar_hdmi` and `iCESugar_usbhost` are ZedBoard-only, and `digilent_kypd` and `sipeed_dtx2` run on both.
    * ✅ [digilent_da3_wavegen](units/peripheral/pmod/digilent_da3_wavegen/README.md) — PmodDA3 function generator
    * ✅ [digilent_da4_wavegen](units/peripheral/pmod/digilent_da4_wavegen/README.md) — Pmod DA4 eight-channel signal generator
    * ✅🔌 [digilent_kypd](units/peripheral/pmod/digilent_kypd/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-04: PmodKYPD hex keypad reader in JA, LEDs show the key (keys 0-7 checked; 1 and 4 on this keypad need a hard press); Vivado 2024.2, timing met at 100 MHz
    * ✅🔌 [digilent_sd](units/peripheral/pmod/digilent_sd/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-04: reads block 0 of a microSD card through a Digilent PmodSD in JC (an MBR ending `55 AA`); the `sipeed_sd_reader` design, pins found on the board in Digilent's documented order
    * ✅🔌 [digilent_oledrgb](units/peripheral/pmod/digilent_oledrgb/README.md) — **Hardware Verified** on the Basys 2, 2026-11-15: Pmod OLEDrgb test patterns with switch-set brightness
    * ✅🔌 [iCESugar_led8](units/peripheral/pmod/iCESugar_led8/README.md) — **Hardware Verified** on the Basys 2, 2026-11-16: iCESugar PMOD-LED patterns
    * ✅🔌 [iCESugar_ethernet](units/peripheral/pmod/iCESugar_ethernet/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-05: 10BASE-T from FPGA pins through the iCESugar PMOD-Ethernet (RJ45 jack and magnetics, no PHY) in JB, cabled to a PC: answers ARP and ping (150/150, up to 1514-byte frames), sends a UDP status beacon. A Manchester PHY with GMII byte strobes on the repository's `ethernet` MAC; self-checking Icarus bench
    * 🔌 [iCESugar_usbhost](units/peripheral/pmod/iCESugar_usbhost/README.md) — **Hardware Verified** (2026-12-09, a low-speed SNES-style USB controller in either socket): USB 1.1 full/low-speed HID (and XInput pad, in simulation) host in the fabric, no USB chip, through the iCESugar PMOD-USBHOST (two USB-A sockets) in the ZedBoard's JC: connect detection, bus reset, SOF/keep-alive, enumeration in hardware (descriptor walk for the HID interrupt endpoint), DATA0/DATA1 polling, CRC5/CRC16; self-checking bench (low-speed keyboard and full-speed mouse models) passes in xsim; [illustrated bring-up lesson](units/peripheral/pmod/iCESugar_usbhost/doc/USB_BRINGUP.md)
    * 🚧 [iCESugar_vga](units/peripheral/pmod/iCESugar_vga/README.md) — **Simulated; not yet built with Vivado or run** (2026-12-22): iCESugar PMOD-VGA v1.1 (4 bits a colour) in the ZedBoard's JA/JB, 640x480 test patterns mirrored on the on-board VGA port; bit order from the schematic, to be checked with the ramps pattern
    * ✅🔌 [iCESugar_microphone](units/peripheral/pmod/iCESugar_microphone/README.md) — **Hardware Verified** on the Basys 2, 2026-12-02: MuseLab PMOD-Microphone v1.0 (I2S) sound-level meter on the LEDs and 7-segment display, with a reusable `i2s_mic_rx`; Timing Closed with ISE 14.7 (203 / 960 slices, 50 MHz); the first Pmod unit with a bench (passes under Icarus Verilog)
    * ✅ [iCESugar_sd_reader](units/peripheral/pmod/iCESugar_sd_reader/README.md) — reads block 0 of an SD card (iCESugar PMOD-SDCARD)
    * ✅🔌 [sipeed_btn4](units/peripheral/pmod/sipeed_btn4/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-04: Sipeed Tang PMOD-BTN key test (keys on JB1, JB2, JB9, JB10), shown on a PMOD-DTx2; Vivado 2024.2, timing met at 100 MHz
    * ✅🔌 [sipeed_dtx2](units/peripheral/pmod/sipeed_dtx2/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-04: Sipeed PMOD-DTx2 two-digit display (pin order and SEL polarity found on the board; reusable `dtx2_mux`). The Basys 2 run (2026-11-15) lit only one digit
    * ✅🔌 [sipeed_dvi](units/peripheral/pmod/sipeed_dvi/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-05: 640×480 test patterns over HDMI through a Sipeed PMOD DVI plugged straight into JD (MMCM + ODDR, 250 Mbit/s per pair; silkscreen pin order confirmed; all four patterns correct). Built on `display/dvi`'s `dvi_tx`. The Basys 2 version (DCM + ODDR2, jumper wires) is untested on hardware
    * ✅🔌 [sipeed_led8](units/peripheral/pmod/sipeed_led8/README.md) — **Hardware Verified** on the Basys 2, 2026-11-16: Sipeed PMOD_LEDx8 patterns (RTL shared with `iCESugar_led8`)
    * ✅🔌 [sipeed_sd_reader](units/peripheral/pmod/sipeed_sd_reader/README.md) — **Hardware Verified** on the ZedBoard, 2026-12-04: reads block 0 of a microSD card through a Sipeed PMOD_TF-CARD in JC (`55AA` shown on a PMOD-DTx2); pin order found on the board; RTL shared with `iCESugar_sd_reader`; Vivado 2024.2, timing met at 50 MHz
* ✅ [wishbone](units/wishbone/README.md)
  * ✅ [wishbone_arbiter](units/wishbone/wishbone_arbiter/README.md)
  * ✅ [wishbone_bus_arbiter](units/wishbone/wishbone_bus_arbiter/README.md) — **Simulation Verified** N-master Wishbone B4 shared-bus arbiter (round-robin or fixed priority; the owner keeps the bus while its `CYC_O` is high)
  * ✅ [wishbone_generic_master](units/wishbone/wishbone_generic_master/README.md) — a locked sequence keeps the bus through `err_i` and `rty_i` (`BUG-069`, closed 2026-12-01); 1,283 checks pass

### System

* ✅ [system](units/system/CATEGORY.md)
  * 🚧 [clock_reset_controller](units/system/clock_reset_controller/README.md) — **Simulation Verified** (74 checks, Verilator 5.052); `REL-01` clock and reset controller: glitch-free choice of system clock with fail-over on loss of lock, per-domain resets released in order, quiesce handshake before software/debug resets, sticky reset causes, APB registers. Synthesizes out of context with Vivado 2024.2 (xc7a35t, 186 LUTs). Not yet constrained for a board or run on hardware (2026-12-05)
  * 🚧 [watchdog](units/system/watchdog/README.md) — **Simulation Verified** (33 checks, Verilator 5.052); `REL-02` watchdog on the always-on clock: bark interrupt then bite reset request, keyed two-write service, window mode, debug freeze, lock, sticky bite reasons and a bite counter; bench includes a hung system reset through `clock_reset_controller` (cause WDT). Vivado 2024.2: 170 LUTs (2026-12-05)

## RTL and Integration Placeholders

Every row below is **⬜ Placeholder**. The role column identifies the intended function and reuse/dependency boundaries. Proposed paths are relative to `units/`; final interfaces, directories, and module names require repository review.

The following **❌ not-started planning markers** are carried forward from the source at the feature-group level. Their newly decomposed unit slots remain Unassessed until reconciled with repository evidence:

* **DSP:** FIR/IIR, rate conversion, NCO/mixer, FFT/IFFT, adaptive filters, FEC, and application-specific processing chains.
* **Connectivity/peripherals:** Gigabit Ethernet MAC (a GMII MAC with MDIO now exists in `units/ethernet`; see the Ethernet table), GPIO, timers, USB, TSN/PTP, PCIe/SFP, CAN-XL, CAN-FD, and I3C.
* **Crypto:** `ecc_math_engine`, `aes_gcm1`, `aes_gcm2`, and `aes_gcm3`.

The source also marked DSP CRC ❌ while listing `crypto/crc` ✅. Preserve that distinction as an open integration task: inspect the existing core's capabilities before closing the `crc_stream` wrapper slot. Existing `axim_gpio` and `periph_top` likewise provide reuse candidates for the broadly marked GPIO/timer tasks. SD/eMMC had no usable planning marker in the source and remains Unassessed.

### Bus Fabric and Register Interfaces

Reuse the existing AHB arbiter/bridge, APB decoder, AXI wrappers, and Wishbone/Avalon units where appropriate. Select the required protocols and bridges; protocol adapters are not interchangeable merely because their widths match.

| Proposed unit path                | Priority | Function / dependencies                                                                                                   | Roadmap IDs     |
| --------------------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------- | --------------- |
| `ahb/ahb_decoder`                 | P0       | CPU instruction/data address decode, default error response, and configurable slave windows. **Existing (Dec 2026):** the library unit [`ahb/ahb_decoder`](units/ahb/ahb_decoder/README.md) (Simulation Verified): N base/mask windows, lowest index wins, data-phase response mux, default slave with the two-cycle ERROR. `cpu/mips32_1x2` keeps its own fixed three-window `ahb_decoder` (no HRESP), with the same module name. | FAB-01, MEM-03  |
| `ahb/ahb_to_apb`                  | P1       | AHB-to-APB bridge if the selected peripheral topology requires it; define supported protocol versions. **Existing (Dec 2026):** the library unit [`ahb/ahb_to_apb`](units/ahb/ahb_to_apb/README.md) (AHB-Lite to APB4, Simulation Verified: waits for `HREADY`, returns `PSLVERR` as ERROR, drives `PSTRB`/`PPROT`); the older `ahb_to_apb_bridge` (AHB-Lite to APB3) in `units/apb/hdl` stays in the hardware-verified board tops (`mips32_1x1` on the ML505) and does not forward PSLVERR. | FAB-01          |
| `axim/axim_interconnect`          | P0       | AXI master arbitration, routing, response IDs, ordering, and backpressure for the selected AXI profile. Nothing yet; `ahb/ahb_to_axim` bridges one AHB-Lite master to one AXI4-Lite slave. | FAB-01          |
| `axim/axim_to_apb`                | P1       | AXI-to-APB bridge if required; separate full-AXI and AXI-Lite capabilities.                                               | FAB-01          |
| `axim/axim_register_slice`        | P1       | Protocol-preserving buffering/timing isolation; optional width conversion specified separately.                           | FAB-01, ASIC-04 |
| `apb/apb_register_bank`           | P0       | Common CSR access, identification, capabilities, byte enables, interrupt status, and errors; adapt to chosen control bus. **Existing (Dec 2026):** [`apb/apb_register_bank`](units/apb/apb_register_bank/README.md) (APB4, Simulation Verified; not yet used by a peripheral). | FAB-02          |
| `interconnect/address_protection` | P0       | Region permissions and requester identity for CPU/DMA masters; integrate with the selected MPU/MMU policy.                | MEM-03, SEC-04  |
| `interconnect/memory_ordering`    | P0       | Outstanding-transaction and barrier/completion ordering support for the selected memory-consistency model.                | FAB-06, CPU-05  |
| `interconnect/bus_timeout`        | P1       | Timeout/error capture and safe termination or recovery for stalled transactions.                                          | FAB-07, REL-02  |

### Multicore CPU Support

Reuse `cpu/mips32_1` and its existing CP0/CP1/MMU units. Both `mips32_1x2` and `mips32_1x4` are already tracked; inspect their actual hierarchy before selecting the four-core integration target. Do not infer core count or floating-point capability from a module name.

| Proposed unit path         | Priority | Function / dependencies                                                                                     | Roadmap IDs         |
| -------------------------- | -------- | ----------------------------------------------------------------------------------------------------------- | ------------------- |
| `cpu/cluster_control`      | P0       | Four-core IDs, reset/hold/release, boot addresses, startup handshakes, and per-core status. **Existing (Dec 2026):** `mips32_1x4_irq_ctrl` gives per-core run control (core 0 releases cores 1-3) and per-core `START_PC`; on the GX150.                 | CPU-01, CPU-03      |
| `cpu/interrupt_controller` | P0       | Interrupt routing, priorities, masks, acknowledgements, and per-core pending state. **Existing (Dec 2026):** `mips32_1x4_irq_ctrl` gives each core an external-line mask and status (`irq_check`).                         | CPU-04              |
| `cpu/ipi_mailbox`          | P0       | Interprocessor interrupt/mailbox channels and ownership-safe message exchange. **Existing (Dec 2026):** `mips32_1x4_irq_ctrl` carries 8 IPI message bits per core on HW4.                              | CPU-04, CPU-05      |
| `cpu/hardware_semaphore`   | P0       | Shared lock/atomic synchronization support if required by the chosen ISA and execution model.               | CPU-02, CPU-05      |
| `cpu/debug_controller`     | P1       | Per-core debug transport, halt/resume, register access, breakpoints, and selected trace support. **Existing (Dec 2026):** `mips32_1x4_debug` over virtual JTAG: physical reads/writes, per-core hold, last fetch addresses (`HW-017`, not yet run on the board).            | CPU-06, SEC-06      |
| `cpu/fpu_integration`      | P2       | CP1 instruction integration, exception state, and context save/restore. **Per-core chosen 2026-12-05:** each core has its own CP1 (`FPU_ENABLE` mask on `mips32_1x2`/`mips32_1x4`), so no arbitration; lazy CU1 context switch verified (`mips32_1_exception_tb` T27, `mips32_1x4` `fpu_check`). ROUND/TRUNC/CEIL/FLOOR.W.S, MOVF/MOVT/MOVZ/MOVN.S and Status.FR added (FIR corrected to `0x0051_0000`). The R3000A mode has the R3010's D format (2026-12-12). Open: `.D` formats and LDC1/SDC1 in the MIPS32 mode (MATH-01). | EXT-CPU-01, MATH-01 |
| `cpu/dsp_simd`             | P2       | Selected MIPS-compatible packed arithmetic, saturation, MAC operations, and vector lane controls.           | EXT-CPU-01          |
| `cpu/lockstep_monitor`     | P2       | Optional core pairing, comparison, divergence detection, and fault escalation.                              | EXT-REL-01          |

### Clock, Reset, Reliability, and Diagnostics

Reuse the existing synchronizers, counters, edge detectors, and FIFO CDC primitives. Select reset behavior for every domain and for outstanding bus/DMA traffic.

| Proposed unit path                                              | Priority | Function / dependencies                                                                                | Roadmap IDs     |
| --------------------------------------------------------------- | -------- | ------------------------------------------------------------------------------------------------------ | --------------- |
| `system/clock_reset_controller`                                 | P0       | Clock-source selection, domain resets, reset-cause capture, and controlled reset sequencing. **Existing (Dec 2026):** [`system/clock_reset_controller`](units/system/clock_reset_controller/README.md), Simulation Verified. | REL-01          |
| `basic_synchronous_logic/synchronizer/reset_synchronizer`       | P0       | Per-domain reset assertion/release implementation and reset-domain crossing contract. **Existing (Dec 2026):** [`reset_synchronizer`](units/basic_synchronous_logic/synchronizer/reset_synchronizer/README.md), Simulation Verified. | REL-01          |
| `basic_synchronous_logic/synchronizer/pulse_event_synchronizer` | P0       | Loss-controlled pulse/event transfer; select handshake/toggle/counter method for required event rates. **Existing (Dec 2026):** [`pulse_event_synchronizer`](units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/README.md), Simulation Verified; `MODE` picks toggle, handshake or counter. | REL-01, CPU-04  |
| `system/clock_gating_wrapper`                                   | P1       | Technology-aware clock gating with test bypass and safe enable behavior.                               | REL-04, ASIC-03 |
| `system/watchdog`                                               | P1       | Configurable watchdog, service protocol, timeout escalation, and reset-cause reporting. **Existing (Dec 2026):** [`system/watchdog`](units/system/watchdog/README.md), Simulation Verified. | REL-02          |
| `system/fault_manager`                                          | P1       | Central capture/interrupt routing for bus, memory, accelerator, clock, and security faults.            | REL-02, FAB-07  |
| `system/performance_counters`                                   | P1       | Activity/stall/byte/queue/error counters, timestamps, rollover, and atomic snapshots. **Existing (Dec 2026):** per-core CP0 performance counters in `mips32_1` (`FEAT-026`, closed).                  | REL-03          |
| `system/power_manager`                                          | P1       | Quiesce, low-power entry/exit, retention policy, and DMA/interconnect coordination.                    | REL-04          |
| `system/safety_supervisor`                                      | P2       | Selected safe-state outputs, fault escalation, diagnostic scheduling, and independent supervision.     | EXT-REL-01      |

### Memory and Cache

Reuse `ecc_memory`, dual-port memories, `ddr_arb`, the SRAM interface, and the direct-mapped cache/controller. SDRAM support does not establish DDR2 capability. Hardware coherency is an alternative to a documented software-maintained scheme.

| Proposed unit path             | Priority | Function / dependencies                                                                                                        | Roadmap IDs              |
| ------------------------------ | -------- | ------------------------------------------------------------------------------------------------------------------------------ | ------------------------ |
| `memory/boot_rom`              | P0       | Boot-image storage, initialization format, reset-vector window, and exception-code access.                                     | MEM-01, CPU-03           |
| `memory/onchip_sram`           | P0       | Allocated SRAM banks, byte enables, arbitration, initialization, and implementation abstraction.                               | MEM-02                   |
| `memory/tcm_controller`        | P0       | Local instruction/data memory access, address windows, ownership, and bounded latency.                                         | MEM-02, MEM-03           |
| `memory/sram_macro_wrapper`    | P0       | Functional and technology views for selected SRAM macros; ECC/parity and test-port adaptation.                                 | MEM-02, ASIC-02, ASIC-03 |
| `cache/instruction_cache`      | P1       | Selected instruction-cache configuration and CPU integration using reusable cache components. **Existing (Dec 2026):** block-RAM L1 I-cache in `mips32_1`/`mips32_1x4` with early restart, on the GX150.                                  | MEM-04                   |
| `cache/data_cache`             | P1       | Selected data-cache configuration, write policy, evictions, byte writes, and CPU integration. **Existing (Dec 2026):** write-through L1 D-caches with snoop invalidation, on by default and passing on the GX150 (`FEAT-015`).                                  | MEM-04                   |
| `cache/cache_maintenance`      | P1       | Flush/invalidate/clean controls and completion ordering for CPU, DMA, and executable-memory updates.                           | MEM-04, FAB-06           |
| `cache/coherency_controller`   | P1       | Conditional hardware coherency/snoop function if software maintenance is not the selected approach. **Existing (Dec 2026):** snoop invalidation of the write-through L1s; shared L2 and full coherency still open (`FEAT-015`).                            | MEM-04, FAB-06           |
| `memory/memory_scrubber`       | P1       | Background ECC checking/correction, arbitration, rate control, and error reporting; reuse `ecc_memory`.                        | MEM-07                   |
| `memory/memory_fault_injector` | P1       | Controlled parity/ECC fault injection and diagnostic access with production restrictions.                                      | MEM-07, VER-02           |
| `memory/ddr2_controller`       | P1       | DDR2 initialization, refresh, commands, scheduling, and compatible PHY interface; assess LiteDRAM integration. **Existing (Dec 2026):** board-local hand-written controllers serve the CPU on the ML505 (150 MHz, 256 MB soak) and the GX75 (1 GiB, self-calibrating); not yet library units.                 | MEM-06, ASIC-03          |
| `memory/hyperram_controller`   | P2       | Selected HyperRAM device/protocol, timing, bursts, refresh interaction, and I/O interface.                                     | EXT-MEM-01               |
| `memory/memory_encryption`     | P2       | Inline range/key selection, XTS/CTR handling, partial writes, reset state, and separately specified integrity/replay controls. | EXT-MEM-02               |

### DMA and Common Accelerator Infrastructure

Reuse `axim_axis_dma`, `axis_to_axim_dma`, AXI/FIFO bridges, `axis_buffer`, and existing FIFOs. The slots below supply common control and integration; they do not require a separate copy of every DMA datapath.

| Proposed unit path                  | Priority | Function / dependencies                                                                                 | Roadmap IDs    |
| ----------------------------------- | -------- | ------------------------------------------------------------------------------------------------------- | -------------- |
| `accelerator/accelerator_csr`       | P0       | Shared register ABI, capability discovery, control, status, and error interface for accelerators.       | FAB-02         |
| `accelerator/dma_descriptor_engine` | P1       | Descriptor fetch, validation, scatter/gather traversal, address/length limits, and transfer accounting. | FAB-03         |
| `accelerator/command_queue`         | P1       | Per-core or shared submission queues, job IDs, ownership, full handling, and command validation.        | FAB-04         |
| `accelerator/job_scheduler`         | P1       | Dispatch/arbitration across requesters and engines with documented concurrency and fairness.            | FAB-04         |
| `accelerator/completion_queue`      | P1       | Ordered completion/error records, requester routing, fences, and interrupt moderation.                  | FAB-04, FAB-06 |
| `accelerator/stream_router`         | P1       | Selected accelerator-to-accelerator routes, framing, format compatibility, and backpressure.            | FAB-05         |
| `accelerator/scratchpad_controller` | P1       | Local bank allocation, CPU/DMA/engine arbitration, buffering, and access protection.                    | FAB-05         |
| `accelerator/recovery_controller`   | P1       | Timeout, cancel, abort, reset, partial-output handling, and safe resubmission state.                    | FAB-07         |

### Arithmetic, Vector, and Matrix Engines

Reuse existing floating-point add/subtract, compare, divide, and multiply; fixed-point arithmetic; CORDIC; trigonometric functions; and vector rotation/vectoring. Supported precision, rounding, exceptions, accumulation, and error bounds remain explicit capability fields.

| Proposed unit path                       | Priority | Function / dependencies                                                                                               | Roadmap IDs          |
| ---------------------------------------- | -------- | --------------------------------------------------------------------------------------------------------------------- | -------------------- |
| `math/floating_point/square_root`        | P1       | Floating-point square root for selected binary32/binary64 formats and rounding/exception profile.                     | MATH-01              |
| `math/floating_point/fused_multiply_add` | P1       | Fused floating-point MAC with documented rounding; distinct from the existing fixed-point FMA.                        | MATH-01              |
| `math/floating_point/format_convert`     | P1       | Integer/fixed/floating conversions, narrowing/widening, rounding, saturation, and exception flags.                    | MATH-01, MATH-02     |
| `math/floating_point/fp_control`         | P1       | Shared rounding/exception control, special-value handling, and result/status interface.                               | MATH-01              |
| `math/floating_point/reciprocal`         | P2       | Reciprocal/reciprocal-square-root approximation and optional refinement with explicit error limits.                   | EXT-MATH-01          |
| `math/floating_point/compact_formats`    | P2       | Selected FP16/BF16 packing, conversion, arithmetic, and accumulation behavior.                                        | EXT-MATH-01          |
| `math/fixed_point/format_convert`        | P1       | Q-format conversion, widened intermediates, rounding, saturation, and overflow reporting; reuse `sat_res`.            | MATH-02              |
| `math/fixed_point/cordic_engine`         | P1       | Job/stream wrapper for circular rotation/vectoring, range reduction, quadrant handling, gain, and iteration controls. | MATH-03              |
| `math/fixed_point/cordic_extended`       | P2       | tanh and other compound functions; sin/cos, atan2, exp, sinh, cosh, ln, sqrt and divide are in `cordic_function`. | EXT-MATH-01          |
| `math/vector/vector_mac`                 | P1       | Real/complex MAC and dot products; layouts, conjugation, accumulator width, and packed-format options.                | MATH-04, EXT-MATH-01 |
| `math/vector/vector_reduce`              | P1       | Sum, magnitude-squared, min/max, and indexed min/max with a defined reduction order.                                  | MATH-04              |
| `math/matrix/matrix_engine`              | P1       | Tiled matrix multiply, matrix-vector multiply, and transpose with dimensions/strides and scratchpad management.       | MATH-05              |
| `math/matrix/matrix_solver`              | P2       | Selected factorization, triangular solve, and numerical primitives for estimation/control algorithms.                 | EXT-DSP-01           |

### DSP and Signal Processing

Reuse `dds`, `phase_generator`, `sat_res`, arithmetic units, and the common streaming fabric. Keep CRC ownership in `crypto/crc`; the DSP path needs a compatible wrapper rather than a second CRC implementation.

| Proposed unit path        | Priority | Function / dependencies                                                                                 | Roadmap IDs        |
| ------------------------- | -------- | ------------------------------------------------------------------------------------------------------- | ------------------ |
| `dsp/fir_filter`          | P1       | Selected direct/transposed/symmetric/polyphase FIR forms, channel state, tap limits, and scaling.       | DSP-01             |
| `dsp/iir_biquad`          | P1       | Cascaded biquad filtering with coefficient/state precision, initialization, and overflow rules.         | DSP-02             |
| `dsp/coefficient_bank`    | P1       | Active/pending coefficient storage, atomic updates, channel ownership, and sample/frame boundaries.     | DSP-01, DSP-02     |
| `dsp/cic_filter`          | P1       | CIC decimation/interpolation, rate/stage/delay controls, bit growth, and gain compensation.             | DSP-03             |
| `dsp/polyphase_resampler` | P1       | Half-band and rational polyphase conversion; reuse FIR and coefficient/state storage.                   | DSP-03             |
| `dsp/farrow_resampler`    | P1       | Fractional-delay/rate conversion with explicit interpolation precision and state continuity.            | DSP-03             |
| `dsp/nco_mixer`           | P1       | Phase-continuous NCO/DDS control and real/complex mixing using existing phase and waveform IP.          | DSP-04             |
| `dsp/fft_ifft`            | P1       | Selected FFT lengths/radices, ordering, twiddles, scaling, normalization, and stream buffering.         | DSP-05             |
| `dsp/window_function`     | P1       | Window coefficient storage/generation and sample multiplication for selected transform workloads.       | DSP-05             |
| `crypto/crc_stream`       | P1       | Streaming/configuration wrapper around `crypto/crc` for selected CRC-16/CRC-32 profiles and byte order. | DSP-06             |
| `dsp/adaptive_filter`     | P2       | LMS/NLMS coefficient updates, normalization, cadence, state, and convergence bounds.                    | EXT-DSP-01         |
| `dsp/estimation_engine`   | P2       | Selected RLS/Kalman kernels or complete algorithms using matrix/vector IP; scope TBD.                   | EXT-DSP-01         |
| `dsp/processing_chain`    | P2       | Application-specific composition, state/flush control, and format/rate adaptation using common engines. | FAB-05, EXT-DSP-01 |

### Forward Error Correction

Each codec slot has separate encoder/decoder capability flags; a selected product may require only one direction. Record exact code/profile, dimensions, symbol representation, soft-input precision, and throughput basis.

| Proposed unit path          | Priority | Function / dependencies                                                                             | Roadmap IDs |
| --------------------------- | -------- | --------------------------------------------------------------------------------------------------- | ----------- |
| `fec/convolutional_encoder` | P2       | Selected convolutional codes, termination, and puncturing.                                          | EXT-DSP-02  |
| `fec/viterbi_decoder`       | P2       | Branch/path metrics, traceback, soft decisions, depuncturing, and failure/status outputs.           | EXT-DSP-02  |
| `fec/reed_solomon_codec`    | P2       | Selected field/basis/polynomial, codeword lengths, interleaving, and encode/decode functions.       | EXT-DSP-02  |
| `fec/ldpc_codec`            | P2       | Selected code matrices/rates, encode/decode functions, iterative scheduling, and stopping criteria. | EXT-DSP-02  |
| `fec/turbo_codec`           | P2       | Selected constituent codes, interleaver, termination, iterations, and encode/decode functions.      | EXT-DSP-02  |
| `fec/polar_codec`           | P2       | Conditional 5G control-channel profiles, rate matching, and selected encode/decode functions.       | EXT-DSP-02  |

### Cryptographic Arithmetic and Algorithms

Reuse `sha_256_hmac`, `crypto/common`, and `crypto/crc`. `akw1` is retained as an unassessed legacy name for key-wrap capability. The source tracked `ecc_math_engine`, `aes_gcm1`, `aes_gcm2`, and `aes_gcm3` as ❌ not started; keep those names in the issue index until their roles are reconciled with the slots below. The three GCM names do not establish a requirement for three separate engines.

The source's DES/FIPS 46 and Triple-DES/FIPS 46-3 entries are retained as **legacy inventory, scope TBD**, outside the proposed IADTM_1000 feature set. SHA-2 variant candidates remain SHA-224, SHA-256, SHA-384, SHA-512, SHA-512/224, and SHA-512/256; SHA-3 variants and SHAKE are covered by the Keccak slot.

| Proposed unit path          | Priority | Function / dependencies                                                                                      | Roadmap IDs            |
| --------------------------- | -------- | ------------------------------------------------------------------------------------------------------------ | ---------------------- |
| `crypto/aes_core`           | P1       | AES primitive with selected key sizes, key expansion, and encrypt/decrypt capabilities; AES-192 is optional. | SEC-01, EXT-SEC-01     |
| `crypto/aes_ctr`            | P1       | Counter-mode control, partial blocks, byte ordering, and counter-exhaustion handling.                        | SEC-01                 |
| `crypto/ghash`              | P1       | GCM authentication arithmetic, associated-data handling, length processing, and tag generation.              | SEC-01                 |
| `crypto/aes_gcm`            | P1       | Integrated AES-GCM control, nonce/tag interfaces, authentication failure, and protected output release.      | SEC-01                 |
| `crypto/aes_block_modes`    | P2       | Selected CBC/CMAC/CCM/GMAC mode controllers reusing AES/GHASH; independent capability flags.                 | EXT-SEC-01             |
| `crypto/aes_xts`            | P2       | XTS tweak/data-unit handling and selected storage integration.                                               | EXT-SEC-01, EXT-MEM-02 |
| `crypto/aes_key_wrap`       | P2       | Selected AES key-wrap/unwrap functions; reconcile with legacy `akw1`.                                        | EXT-SEC-01             |
| `crypto/sha2`               | P2       | Additional SHA-2 variants and streaming contexts; extend/reuse the existing SHA-256 implementation.          | EXT-SEC-01             |
| `crypto/keccak`             | P2       | SHA3-224/256/384/512 and selected SHAKE functions, output lengths, and context handling.                     | EXT-SEC-01             |
| `crypto/hmac_kdf`           | P1       | Incremental HMAC and selected HKDF/PRF-based KDF control using existing hash IP.                             | SEC-02, EXT-SEC-01     |
| `crypto/chacha20_poly1305`  | P2       | Selected ChaCha20–Poly1305 authenticated-encryption functions and context interfaces.                        | EXT-SEC-01             |
| `crypto/modular_arithmetic` | P2       | Montgomery multiplication, modular reduction/exponentiation, and scratch storage.                            | EXT-SEC-02             |
| `crypto/ecc_math_engine`    | P2       | Elliptic-curve finite-field and point operations; field widths, curves, and validation rules TBD.            | EXT-SEC-02             |
| `crypto/public_key_engine`  | P2       | Selected RSA/ECDSA/ECDH/X25519/Ed25519 operations over shared arithmetic with explicit encodings.            | EXT-SEC-02             |
| `crypto/ml_kem`             | P2       | Selected parameter sets, encapsulation/decapsulation, polynomial arithmetic, and memory scheduling.          | EXT-SEC-03             |
| `crypto/ml_dsa`             | P2       | Selected signing/verification, sampling, polynomial arithmetic, and scratch storage.                         | EXT-SEC-03             |
| `crypto/slh_dsa`            | P2       | Selected hash-based signature operations and parameter sets.                                                 | EXT-SEC-03             |
| `crypto/lms_hss`            | P2       | Selected verification/signing; stateful signing requires protected persistent state and reuse prevention.    | EXT-SEC-03             |

### Entropy, Keys, Secure Boot, and Lifecycle

Security control must cover CPU and DMA requesters. Physical entropy, provisioning storage, PUF, and rollback storage depend on selected technology; a digital interface alone does not establish those capabilities.

| Proposed unit path                    | Priority | Function / dependencies                                                                                                     | Roadmap IDs    |
| ------------------------------------- | -------- | --------------------------------------------------------------------------------------------------------------------------- | -------------- |
| `crypto/entropy_health_test`          | P1       | Startup/continuous health checks, readiness, alarms, and failed-source isolation.                                           | SEC-03         |
| `crypto/entropy_conditioner`          | P1       | Selected conditioning function and entropy accounting interface.                                                            | SEC-03         |
| `crypto/drbg`                         | P1       | Selected DRBG construction, seeding/reseeding, request limits, protected state, and failure handling.                       | SEC-03         |
| `security/key_manager`                | P1       | Key slots, ownership/usage policy, secure context storage, zeroization, and reset/power behavior.                           | SEC-04         |
| `security/secure_boot_controller`     | P1       | Immutable boot-policy interface, image authentication sequencing, root-key access, and boot release.                        | SEC-05         |
| `security/firmware_update_controller` | P1       | Image staging, authentication, update commit, interruption recovery, and protected storage access.                          | SEC-05, MEM-05 |
| `security/anti_rollback_controller`   | P1       | Protected persistent version state, atomic updates, and rollback rejection.                                                 | SEC-05         |
| `security/lifecycle_controller`       | P1       | Provisioning/development/deployed/recovery states and authorized transitions.                                               | SEC-06         |
| `security/debug_authorization`        | P1       | Lifecycle-controlled debug access, authorization, and lock enforcement.                                                     | SEC-06, CPU-06 |
| `security/tamper_fault_controller`    | P2       | Selected tamper/fault sensors, response, secret-state handling, and event reporting.                                        | EXT-SEC-05     |
| `security/crypto_hardening`           | P2       | Selected masking/randomization, secret-independent control, redundancy, and fault checks integrated into protected engines. | EXT-SEC-05     |
| `security/device_attestation`         | P2       | Selected DICE/device-identity derivation, measurement, attestation, and optional key ladders.                               | EXT-SEC-05     |
| `security/tpm_interface`              | P2       | Conditional TPM-compatible command/state/storage boundary with an explicit hardware/software split.                         | EXT-SEC-05     |

### Ethernet, Network Security, PCIe, and Serial Links

The linked Ethernet category now holds a Simulation Verified GMII MAC with an MDIO master (December 2026); the `gigabit_mac` slot remains open for PHY and SoC integration. External PHY/transceiver choices are tracked separately. SFP identifies a module interface/form factor; select its carried protocol before implementation.

| Proposed unit path           | Priority | Function / dependencies                                                                              | Roadmap IDs   |
| ---------------------------- | -------- | ---------------------------------------------------------------------------------------------------- | ------------- |
| `ethernet/gigabit_mac`       | P1       | Ethernet TX/RX, FCS, filtering, frame/error handling, and selected MAC-to-PHY interface. **Existing (Dec 2026):** `units/ethernet` MAC (8-bit GMII side, FCS, padding, VLAN), Simulation Verified; no PHY integration.             | IO-04         |
| `ethernet/packet_dma`        | P1       | Packet buffers/descriptors, ownership, drops, completions, and interrupts; reuse common DMA engines. | IO-04, FAB-03 |
| `ethernet/mdio_controller`   | P1       | PHY management access, initialization/status support, and selected management protocol. **Existing (Dec 2026):** Clause 22 MDIO master inside `units/ethernet`.              | IO-04         |
| `ethernet/ptp_timestamp`     | P2       | RX/TX event timestamps, time counter, adjustment, and defined accuracy boundary.                     | EXT-IO-03     |
| `ethernet/tsn_scheduler`     | P2       | Selected traffic scheduling/shaping, queueing, gate control, and timestamp integration.              | EXT-IO-03     |
| `ethernet/tenbase_t1s_mac`   | P2       | Selected 10BASE-T1S MAC/coordination functions and PHY interface.                                    | EXT-IO-03     |
| `ethernet/macsec`            | P2       | Selected MACsec framing, security associations, packet numbers, replay checks, and AES integration.  | EXT-SEC-04    |
| `security/ipsec_esp`         | P2       | Selected ESP packet processing, security-association context, replay checks, and crypto offload.     | EXT-SEC-04    |
| `security/tls13_record`      | P2       | Selected TLS record protection; handshake responsibility and software/session split remain explicit. | EXT-SEC-04    |
| `security/cellular_security` | P2       | Conditional 5G AES/SNOW 3G/ZUC suite support and selected protocol integration.                      | EXT-SEC-04    |
| `pcie/pcie_endpoint`         | P2       | Endpoint protocol/controller, configuration space, BARs, DMA/interrupts, and PHY integration. **Existing (Dec 2026):** board-level vendor endpoints: GX75 Gen1 x4 hard IP (`HW-030`) and ML505 Block Plus x1, which links but is not enumerated (`HW-031`).        | EXT-IO-04     |
| `network/sfp_link`           | P2       | Selected SFP-carried protocol, link management, coding/framing, and SerDes interface.                | EXT-IO-04     |

### Peripheral Controllers

Reuse existing GPIO/UART/timer functionality in `periph_top`, `axim_gpio`, and the APB/AXI wrappers. Reuse `peripheral/spi`, `peripheral/i2c`, `peripheral/uart`, `apb_sdcard`, and its reported `sd_sdio_core`. The existing I2C link has been relabeled `i2c`; I2S/SAI is a separate placeholder; `i2s_mic_rx` (in `pmod/iCESugar_microphone`) is a receive-only start on it.

| Proposed unit path                | Priority | Function / dependencies                                                                                         | Roadmap IDs   |
| --------------------------------- | -------- | --------------------------------------------------------------------------------------------------------------- | ------------- |
| `peripheral/gpio`                 | P0       | Reusable GPIO pin control, readback, reset state, optional events, and wrapper integration.                     | IO-01         |
| `peripheral/timer`                | P0       | Basic timebase/timers, compare, interrupt, and software-visible counters.                                       | IO-01         |
| `peripheral/capture_compare_pwm`  | P1       | Capture channels, compare/PWM outputs, synchronized updates, and safe output states.                            | IO-06         |
| `peripheral/spi_manager`          | P1       | Multi-transaction sequencing, chip selects, command/data queues, and DMA/FIFO integration.                      | IO-02         |
| `peripheral/spi_flash_controller` | P1       | Device identification, read/program/erase, busy/error handling, protected ranges, and boot loading.             | MEM-05, IO-02 |
| `peripheral/xspi_controller`      | P2       | Selected octal/hex-width external-memory protocol and XIP, timing, caches, and optional decryption integration. | EXT-MEM-01    |
| `peripheral/can_fd`               | P1       | CAN-FD protocol engine, filtering, FIFOs, bit timing, error confinement, and recovery.                          | IO-05         |
| `peripheral/can_xl`               | P2       | Selected CAN-XL protocol and controller/transceiver interface.                                                  | EXT-IO-03     |
| `peripheral/usb2_controller`      | P2       | Selected USB 2.0 host/device roles, endpoints, buffering, DMA, and PHY interface.                               | EXT-IO-01     |
| `peripheral/usb_pd_controller`    | P2       | Selected USB-C Power Delivery policy/protocol split and external power-management interface.                    | EXT-IO-01     |
| `peripheral/sd_emmc_controller`   | P2       | Reuse SD-card logic; allocate SD/SDIO/eMMC capabilities, command/data modes, rates, and DMA separately.         | EXT-IO-02     |
| `peripheral/i3c`                  | P2       | Selected I3C roles/rates, dynamic addressing, in-band interrupts, and legacy-I2C interaction.                   | EXT-IO-02     |
| `peripheral/i2s_sai`              | P2       | Audio framing, channels/slots, word widths, clocking, FIFO/DMA, and selected serial formats. **Existing (Dec 2026):** `i2s_mic_rx` in [`pmod/iCESugar_microphone`](units/peripheral/pmod/iCESugar_microphone/README.md), a receive-only I2S master (24-bit, one slot, SCK/WS generated); Hardware Verified on the Basys 2. | EXT-IO-02     |

### Graphics, Display, and Imaging

Extend the existing `graphics/sprite_engine` **Stub**, VGA/DVI units, and HDMI/DisplayPort prototypes where suitable. Their recorded maturity does not establish the full display-output feature set. Codec metadata and sensor-control loops may be implemented in software.

| Proposed unit path             | Priority | Function / dependencies                                                                                   | Roadmap IDs            |
| ------------------------------ | -------- | --------------------------------------------------------------------------------------------------------- | ---------------------- |
| `graphics/blit_engine`         | P2       | BitBLT, fills, raster operations, clipping, and defined overlapping source/destination behavior.          | EXT-GFX-01             |
| `graphics/raster_engine`       | P2       | Selected line/rectangle drawing, command processing, and pixel addressing.                                | EXT-GFX-01             |
| `graphics/blend_engine`        | P2       | Alpha/transparency composition, straight/premultiplied conventions, rounding, and priority.               | EXT-GFX-01             |
| `graphics/scale_rotate`        | P2       | Selected scaling/rotation, interpolation, border handling, and bandwidth limits.                          | EXT-GFX-01             |
| `graphics/pixel_format`        | P2       | ARGB/RGB565/selected YCbCr packing, conversion, stride, and endian handling.                              | EXT-GFX-01, EXT-GFX-02 |
| `display/display_controller`   | P2       | Output timing, framebuffer fetch, blanking, synchronized updates, and underrun reporting.                 | EXT-GFX-02             |
| `display/compositor`           | P2       | Multilayer composition, scaling, priority, double/triple buffering, fences, and atomic frame changes.     | EXT-GFX-02             |
| `display/color_pipeline`       | P2       | Gamma/color-space conversion, signal ranges, chroma handling, rounding, and clipping.                     | EXT-GFX-02, EXT-GFX-03 |
| `display/mipi_dsi`             | P2       | Selected DSI/DSI-2 command/video modes, packetization, lanes, and PHY interface.                          | EXT-GFX-02             |
| `display/edp_controller`       | P2       | Selected eDP link/panel features and connection to the DisplayPort/PHY implementation.                    | EXT-GFX-02             |
| `display/display_link_control` | P2       | Complete selected HDMI/DisplayPort link functions and optional LVDS/parallel-panel serialization/mapping. | EXT-GFX-02             |
| `imaging/mipi_csi2_rx`         | P2       | Selected camera transport, virtual channels/data types, packet checking, lanes, and PHY interface.        | EXT-GFX-03             |
| `imaging/isp_pipeline`         | P2       | Demosaic, white balance, lens shading, denoise, line/frame storage, and parameter updates.                | EXT-GFX-03             |
| `imaging/isp_statistics`       | P2       | Exposure/white-balance statistics and metadata for software control loops.                                | EXT-GFX-03             |
| `imaging/hdr_tone_map`         | P2       | Selected HDR transfer functions, tone mapping, internal precision, and metadata handling.                 | EXT-GFX-03             |

### Image, Video, and Space-Data Compression

Each codec slot must independently declare encode/decode support, profiles, dimensions, bit depth, throughput, working memory, and malformed-stream handling. Share arithmetic and transform primitives where useful; separate software wrappers from codec hardware.

| Proposed unit path             | Priority | Function / dependencies                                                                              | Roadmap IDs |
| ------------------------------ | -------- | ---------------------------------------------------------------------------------------------------- | ----------- |
| `compression/dct_idct`         | P2       | Selected 8×8 DCT/IDCT precision, normalization, and reconstruction bounds.                           | EXT-GFX-04  |
| `compression/jpeg_codec`       | P2       | Baseline JPEG transform, quantization, scan ordering, entropy coding, and selected decode path.      | EXT-GFX-04  |
| `compression/image_metadata`   | P2       | JFIF/Exif parsing/generation and metadata boundary; hardware/software allocation TBD.                | EXT-GFX-04  |
| `compression/jpeg2000_codec`   | P2       | Selected reversible 5/3 and irreversible 9/7 wavelet paths, EBCOT, and supported profiles.           | EXT-GFX-04  |
| `compression/jpeg_ls_codec`    | P2       | Selected lossless and near-lossless JPEG-LS coding.                                                  | EXT-GFX-04  |
| `compression/jpeg_xs_codec`    | P2       | Selected JPEG XS profile, operating point, low-latency buffering, and coding direction.              | EXT-GFX-04  |
| `compression/video_primitives` | P2       | Shared prediction, motion estimation/compensation, transforms, quantization, and entropy primitives. | EXT-GFX-05  |
| `compression/h264_codec`       | P2       | Selected AVC encode/decode, profile/level, reference frames, and stream handling.                    | EXT-GFX-05  |
| `compression/h265_codec`       | P2       | Selected HEVC encode/decode, profile/tier/level, and stream handling.                                | EXT-GFX-05  |
| `compression/h266_codec`       | P2       | Selected VVC encode/decode, profile/tier/level, and stream handling.                                 | EXT-GFX-05  |
| `compression/av1_codec`        | P2       | Selected AV1 encode/decode, profile/level, and stream handling.                                      | EXT-GFX-05  |
| `compression/ccsds_121`        | P2       | Selected CCSDS lossless source-data compression/decompression and sample/framing interface.          | EXT-GFX-06  |
| `compression/ccsds_122`        | P2       | Selected CCSDS wavelet image compression/decompression and image framing.                            | EXT-GFX-06  |
| `compression/ccsds_123`        | P2       | Selected multispectral/hyperspectral lossless/near-lossless coding and band/sample organization.     | EXT-GFX-06  |

### Analog and Precision-Control Interfaces

These are digital control/data-interface slots. Actual ADC/DAC/comparator/op-amp/reference/monitor functions need a characterized analog macro or an external device.

| Proposed unit path             | Priority | Function / dependencies                                                                                   | Roadmap IDs        |
| ------------------------------ | -------- | --------------------------------------------------------------------------------------------------------- | ------------------ |
| `analog/adc_interface`         | P2       | ADC configuration, triggering, sample capture, channel tagging, calibration hooks, and stream/DMA output. | EXT-ANA-01         |
| `analog/dac_interface`         | P2       | DAC data/configuration, synchronized update, calibration hooks, and safe output handling.                 | EXT-ANA-01         |
| `analog/comparator_interface`  | P2       | Comparator status, synchronization, event capture, and threshold/configuration interface if supported.    | EXT-ANA-01         |
| `analog/opamp_control`         | P2       | Configuration/calibration controls for the selected programmable analog front end.                        | EXT-ANA-01         |
| `analog/sigma_delta_filter`    | P2       | Digital filtering/decimation of external sigma-delta streams with defined rate, precision, and latency.   | EXT-ANA-01         |
| `analog/clock_voltage_monitor` | P2       | Digital interface and alarms for selected clock/voltage-monitor hardware.                                 | EXT-ANA-01, REL-02 |
| `analog/precision_pwm_timing`  | P2       | Optional fine-edge timing/calibration interface; resolution requires a selected physical implementation.  | EXT-ANA-01, IO-06  |

### Test Access and Manufacturing Test

Test features depend on the chosen manufacturing flow and security lifecycle. Scan insertion and test-pattern generation also require tool collateral; an RTL controller alone is insufficient.

| Proposed unit path  | Priority | Function / dependencies                                                                        | Roadmap IDs             |
| ------------------- | -------- | ---------------------------------------------------------------------------------------------- | ----------------------- |
| `test/jtag_tap`     | P1       | Selected test/debug access protocol, instructions, security policy, and boundary access.       | ASIC-05, CPU-06, SEC-06 |
| `test/scan_control` | P1       | Scan/test-mode controls, clock/reset bypass, chain integration, and lifecycle restrictions.    | ASIC-05                 |
| `test/memory_bist`  | P1       | SRAM/TCM/cache test sequencing, coverage, failure reporting, and repair interface if selected. | ASIC-05, MEM-07         |
| `test/logic_bist`   | P2       | Optional logic self-test strategy, signatures, fault coverage, and safe execution boundaries.  | EXT-REL-01              |

## Technology IP and External Dependencies

Every row is **⬜ Placeholder** with **supplier/device: TBD**, **version: TBD**, **integration owner: TBD**, and **evidence: TBD**. These slots do not claim that a matching macro is available in SKY130. Select integrated versus external implementation before freezing package pins or timing.

For integrated hard IP, retain the required functional model, physical abstract/layout, timing/power views, verification views, and integration constraints for the selected flow. For external devices, retain the selected part, electrical interface, timing, initialization, and board requirements.

| IP / dependency slot       | Priority | Implementation choice and required integration                                                                                  | Roadmap IDs               |
| -------------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------- | ------------------------- |
| `sram_macro`               | P0       | Select SRAM compiler/macro, capacities, ports, corners, test controls, and wrapper views; OpenRAM remains a candidate.          | MEM-02, ASIC-02, ASIC-03  |
| `boot_rom_implementation`  | P0       | Select synthesized ROM or available ROM macro; document image generation and immutable contents.                                | MEM-01, ASIC-02, SEC-05   |
| `io_pad_ring`              | P0       | Pads, voltage domains, reset defaults, drive/slew, ESD, package connectivity, and test access.                                  | ASIC-02, ASIC-03, ASIC-04 |
| `clock_source_pll`         | P0       | External clock or selected PLL/clock macro, buffers, test bypass, jitter, and domain requirements.                              | REL-01, ASIC-02, ASIC-04  |
| `ddr2_phy`                 | P1       | Compatible DDR2 PHY, pads, clocking, timing/calibration, and controller boundary.                                               | MEM-06, ASIC-03           |
| `nonvolatile_provisioning` | P1       | OTP/eFuse or other selected protected persistent storage for root keys, lifecycle, and rollback state.                          | SEC-04, SEC-05, SEC-06    |
| `entropy_source`           | P1       | Physical entropy source, sampling, characterization, health-test interface, and operating conditions.                           | SEC-03                    |
| `puf_macro`                | P2       | Optional PUF source, enrollment/helper-data policy, reconstruction, and lifecycle interface.                                    | EXT-SEC-05                |
| `ethernet_phy`             | P1       | External or integrated PHY for selected Ethernet link; MAC interface, management, clocks, and board constraints.                | IO-04, EXT-IO-03          |
| `can_transceiver`          | P1       | Compatible external/integrated transceiver and electrical interface; CAN-FD/XL capabilities selected separately.                | IO-05, EXT-IO-03          |
| `usb_hs_phy`               | P2       | USB High-Speed PHY and digital controller interface; clock/reset and electrical requirements.                                   | EXT-IO-01                 |
| `usb_pd_power_interface`   | P2       | USB-C attach/PD physical interface and external power-switch/protection controls.                                               | EXT-IO-01                 |
| `mipi_phy`                 | P2       | Selected CSI-2/DSI-compatible PHY type, direction, lanes, rates, and electrical integration.                                    | EXT-GFX-02, EXT-GFX-03    |
| `display_phy`              | P2       | Selected HDMI, DisplayPort/eDP, or LVDS transmit implementation; serializers, clocks, and pads.                                 | EXT-GFX-02                |
| `pcie_sfp_serdes`          | P2       | Protocol-compatible SerDes/PHY solution, reference clocks, calibration, package, and licensed IP if required.                   | EXT-IO-04                 |
| `analog_macros`            | P2       | ADC/DAC, comparators, op-amps, references, monitors, and optional fine-delay elements; characterized devices or external parts. | EXT-ANA-01                |

## Verification, Software, and Delivery Placeholders

These entries are supporting deliverables, not synthesizable units. All are **⬜ Placeholder** for ownership/scope until reconciled with existing collateral. Proposed repository locations are shown explicitly and may be replaced by the established repository layout.

| Proposed artifact / location        | Priority | Required content                                                                                                             | Roadmap IDs                                                                                                         |
| ----------------------------------- | -------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `doc/cpu_architecture.md`           | P0       | ISA/subset, ABI, endianness, privilege, exceptions, atomics, boot, and supported compiler options.                           | CPU-02, CPU-03, CPU-05                                                                                              |
| `doc/soc_address_map.md`            | P0       | CPU virtual/bus/physical windows, reset aliases, permissions, DMA reachability, and peripheral map.                          | MEM-03, FAB-01                                                                                                      |
| `doc/memory_consistency.md`         | P0       | Cache maintenance/coherency choice, barriers, descriptors, data ownership, and completion ordering.                          | MEM-04, FAB-06                                                                                                      |
| `doc/accelerator_interface.md`      | P0       | Register ABI, descriptor/job format, formats, queues, errors, cancellation, and capability discovery.                        | FAB-02, FAB-03, FAB-04, FAB-05, FAB-07                                                                              |
| `hvl/cpu_architecture/`             | P0       | Instruction/exception/privilege tests and reference comparisons for the selected MIPS profile.                               | CPU-01, CPU-02, VER-01                                                                                              |
| `hvl/soc_multicore/`                | P0       | Four-core boot, shared-memory/atomic stress, interrupts, bus arbitration, and basic-peripheral tests.                        | CPU-01, CPU-03, CPU-04, CPU-05, IO-01, VER-01                                                                       |
| `hvl/bus_vip/`                      | P0       | Reuse the existing AXI master BFM; add selected AHB/APB/AXI/stream monitors, scoreboards, and protocol assertions.           | FAB-01, FAB-05, VER-01, VER-02                                                                                      |
| `hvl/memory_models/`                | P1       | SRAM/ROM/flash/DDR2 and selected expansion-memory models with stalls, errors, and initialization behavior.                   | MEM-01, MEM-02, MEM-05, MEM-06, VER-02                                                                              |
| `hvl/peripheral_models/`            | P1       | Reuse I2C/SD test models; add selected SPI/UART/CAN/Ethernet and expansion-interface partners.                               | IO-02, IO-03, IO-04, IO-05, EXT-IO-01, EXT-IO-02, VER-02                                                            |
| `hvl/reference_models/`             | P1       | Numeric/codec/crypto references, standard vectors, tolerances, malformed commands, and profile-specific cases.               | MATH-01, MATH-02, MATH-03, MATH-04, MATH-05, DSP-01, DSP-02, DSP-03, DSP-04, DSP-05, DSP-06, SEC-01, SEC-02, VER-02 |
| `hvl/fault_recovery/`               | P1       | Reset during traffic, DMA abort, cache ownership, ECC injection, entropy failure, lifecycle access, and recovery tests.      | FAB-06, FAB-07, MEM-07, SEC-03, SEC-04, SEC-05, SEC-06, REL-01, REL-02, VER-02                                      |
| `hvl/cdc_rdc/`                      | P0       | CDC/RDC constraints, assertions, reset-domain inventory, and crossing tests/checks.                                          | REL-01, VER-01                                                                                                      |
| `sw/bsp/`                           | P0       | Reuse existing CPU software; startup/linker files, per-core stacks, interrupts, console, boot, and toolchain setup.          | SW-01, CPU-02, IO-01                                                                                                |
| `sw/drivers/`                       | P1       | Peripheral/accelerator discovery, initialization, submission, completion, cancellation, errors, and cache maintenance.       | SW-02, FAB-04, FAB-06                                                                                               |
| `sw/examples/`                      | P1       | Four-core DMA/accelerator examples, measurements, secure-update/recovery flows, and selected media APIs.                     | SW-02, SEC-05, EXT-GFX-01                                                                                           |
| `syn/`                              | P0       | Exact manifests/configurations, synthesis scripts, exclusions/black boxes, tool versions, and mapped reports.                | ASIC-01, VER-01                                                                                                     |
| `pnr/`                              | P1       | Selected flow configuration, macro views, clocks/constraints, floorplan, power intent, corners, and physical/timing reports. | ASIC-02, ASIC-03, ASIC-04                                                                                           |
| `test/manufacturing/`               | P1       | Scan insertion/test patterns, memory test/repair plan, access policy, and fault-coverage targets/reports.                    | ASIC-05                                                                                                             |
| `hvl/gate_level/`                   | P1       | Selected netlist/SDF tests, boot/reset scenarios, timing assumptions, and reproducible reports.                              | ASIC-06                                                                                                             |
| `test/hardware/`                    | P1       | Platform-specific bring-up, characterization, performance/power measurements, and separate FPGA/ASIC evidence.               | ASIC-06, REL-03, REL-04                                                                                             |
| `doc/security_safety_evaluation.md` | P2       | Selected threat/safety goals, certification scheme/boundary, required controls, and evidence plan; no certification claim.   | EXT-CERT-01, EXT-SEC-05, EXT-REL-01                                                                                 |

## Placeholder Completion Template

Use this template in each promoted unit's README or linked issue. Do not mark a documentation slot Stub until an actual RTL interface exists. Link reusable dependencies to their canonical units and avoid duplicating status in this catalog and the issue index.

```markdown
# <unit_name>

- Roadmap IDs: <IDs>
- Priority / inclusion: <P0 | P1 | P2; required or conditional>
- Issue: TBD
- Owner: TBD
- Implementation state: Unassessed
- Maturity: Unassessed
- Implementation source: <reuse | extend | new RTL | imported IP | technology macro>
- Proposed location: units/<category>/<unit_name>/
- Top module / package: TBD
- Dependencies and reuse: TBD
- Standard / edition / profile, if applicable: TBD
- Interfaces / bus protocol / register map: TBD
- Clock / reset / power domains: TBD
- Parameters / capacities / numerical formats: TBD
- Ordering / backpressure / error / recovery behavior: TBD
- Software / driver ownership: TBD
- Throughput / latency / area / power targets: TBD
- Verification model / tests / acceptance criteria: TBD
- Evidence revision / tool / target / report: TBD
- Physical views / PHY / pads / licenses, if applicable: TBD
```

## Integration Notes

* **Four-core baseline:** select and verify the actual MIPS cluster hierarchy; retain other CPU families as reusable library content.
* **Shared building blocks:** reuse CRC, DDS/phase generation, saturation, FIFOs, bus adapters, DMA, and arithmetic before adding parallel implementations.
* **I2C versus audio:** `units/peripheral/i2c/` remains I2C. I2S/SAI has its own proposed unit.
* **Crypto naming:** reconcile `akw1`, `ecc_math_engine`, and the three legacy GCM names with the selected capability/architecture before creating new directories.
* **Physical dependencies:** controller RTL does not establish PHY, SRAM-macro, analog, pad, entropy-source, or persistent-storage availability.
* **Scope:** no Arm-specific CPU/Helium/TrustZone-M or standalone NPU has been added. General matrix/vector arithmetic remains included.
* **Document-only update:** these are catalog placeholders and proposed paths. No RTL stubs, unit directories, issue entries, or build manifests were created by this update.
