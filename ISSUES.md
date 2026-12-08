# Repository Issue Index

This is the repository-wide source of truth for open work. Every entry is classified as
one of **Bug**, **Feature**, **Verification**, or **Hardware**, and ordered by repository
priority. Unit and board READMEs hold the technical context and history; this index
states only the open issue.

**Last audited:** 2026-12-07 (every row checked against the repository at `f3b82809`)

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

| ID | Category | Area | Issue | Source |
|----|----------|------|-------|--------|
| `HW-002` | Hardware | Cyclone IV GX75 | No GPIO on the bank 7/8 expansion header: choose the bank voltage, assign the pins in `bringup/gx75_bringup.qsf`, and give the CPU a GPIO block. | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `BUG-016` | Bug | RZRD EP4CE6 | Console input (EhBASIC cold start from the PS/2 keyboard) is fixed in simulation but not confirmed on the board: rebuild the image in Quartus and type on it. | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `HW-030` | Hardware | Cyclone IV GX75 | Correctable PCIe errors on the card's transmit side while the CPU runs under host traffic, replayed until the link drops. Suspected transmit-PLL jitter or supply; next step is the supply checks (external 12 V; scope 3.3 V, 1.2 V and 2.5 V). | [GX75 README](iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md) |
| `BUG-053` | Bug | RZRD EP4CE6 | The P2 VGA/microSD module notes (Rev A) give the wrong FPGA pins for this board (58-83 are the SDRAM, 84-87 the LEDs). Find the module's remaining pins through the OMDAZZ adapter (one 5-bit colour channel, the syncs and SD; green and the other channel are known), then publish Rev B and fix the TG16 README. | [P2 module notes](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md) |

## P1 — Correctness and Major Verification

| ID | Category | Area | Issue | Source |
|----|----------|------|-------|--------|
| `HW-029` | Hardware | ML505 XC5VLX50T | Board peripherals not yet checked from the CPU: the RS-232 UART (needs a null-modem adapter), the second UART on J61, PS/2, the IIC EEPROM, the digital DVI output, System ACE sector reads, and the push-button / LED bank. Ethernet is not implemented. | [ML505 README](iadtm_fpga/xilinx/ml505_xc5vlx50t/README.md) |
| `HW-031` | Hardware | ML505 XC5VLX50T | The PCIe endpoint links (x1, 2.5 GT/s) but never enumerates: flow-control initialisation stops in InitFC2 with no receive credits. Next: a CPU-attached slot, then simulate the core against a root-port model. | [ML505 README](iadtm_fpga/xilinx/ml505_xc5vlx50t/README.md#pci-express) |
| `HW-006` | Hardware | Cyclone IV GX150 | `apb_sdcard` not validated with a physical microSD card (CRC/timing, R2/R3 responses, multi-block transfers). | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-008` | Hardware | RZRD EP4CE6 | Peripherals not yet checked on the board: UART, PS/2, I2C, SDRAM, the EhBASIC image's `apb_vga` output, and the expansion VGA/microSD module (`BUG-053`). | [RZRD README](iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/README.md) |
| `FEAT-004` | Feature | DisplayPort | Target DP revision and required link-training scope not chosen. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `FEAT-005` | Feature | HDMI | Target HDMI revision and supported video modes not chosen. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `VER-016` | Verification | DVI | The VIRTEX5 serializer path (MASTER/SLAVE cascade) is unverified: check it with a SIMPRIM gate-level simulation or on hardware. | [Unit README](iadtm_ip/units/display/dvi/README.md) |
| `VER-022` | Verification | Verilator 5.052 | Verilator 5.052 commits the `<=` writes of a block with timing controls in source order, not execution order ([verilator#8346](https://github.com/verilator/verilator/issues/8346)); the upstream fix is not in a release yet (latest is v5.054). Until it is, benches must write each signal at most once per time step. A patched build is in [`iadtm_ip/tools/verilator_nba8346/`](iadtm_ip/tools/verilator_nba8346/README.txt). | [Unit README](iadtm_ip/units/wishbone/wishbone_generic_master/README.md) |
| `VER-023` | Verification | `graphics/sprite_engine` | The unit has no RTL (`hdl/sprite_engine.sv` declares ports only), so its bench fails. Implement it, or mark it a stub that the regression skips. | [Changelog](CHANGELOG.md) |
| `VER-041` | Verification | MIPS32 OS smoke test | `make -C iadtm_ip/units/cpu/mips32_1 verilator_os_smoke` fails (`DDR probe pattern missing`): the smoke program's write to the DDR probe never lands. Bench or core fault, not yet known. Still failing at `6b565d2e` (2026-12-07, 1 of 2 checks); the bench now ends with `$fatal` on a failed check, so the target fails. | [Unit README](iadtm_ip/units/cpu/mips32_1/README.md) |
| `BUG-064` | Bug | mos_6502 | Dummy-read behaviour of `ROL abs` is wrong: `instr_misc/03-dummy_reads` fails at test #9. | [mos_6502 README](iadtm_ip/units/cpu/mos_6502/README.md) |
| `BUG-018` | Bug | IADTM_1000 ASIC | No complete `make synthesize_design` run: the LibreLane run stopped during sky130 cell mapping with no error logged. Run it to completion and refresh the README's cell counts. | [ASIC README](iadtm_asic/README.md) |
| `HW-026` | Hardware | NES board | The NES has not run on a board: test the ZedBoard image (built), or build an EP4CGX150 wrapper (none exists yet). | [NES README](iadtm_ip/units/consoles/nes/README.md) |
| `HW-035` | Hardware | SMS board | The SMS has no console board build: add one for the QMTECH EP4CGX150 with its I/O board and one for the ZedBoard, and run it on both. | [SMS README](iadtm_ip/units/consoles/sms/README.md) |
| `HW-028` | Hardware | SNES board | The SNES image for the QMTECH EP4CGX150 builds and meets timing but has never been loaded on the board. | [SNES board README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md) |

## P2 — Planned Capability and Implementation Quality

| ID | Category | Area | Issue | Source |
|----|----------|------|-------|--------|
| `FEAT-038` | Feature | Neo Geo | Gates 9 (compatibility) and 10 (fit and board) remain. Two of the 18 ngdevkit examples fail against MAME on CPU timing: `mot_68000` takes 4 clocks too many over `tst.w d16(sp)` and a taken `bne.s`, and `zil_z80` at `ng`'s clock enable takes 2 T-states too many per instruction. | [Unit README](iadtm_ip/units/consoles/ng/README.md) |
| `FEAT-015` | Feature | Four-core MIPS32 | No shared L2 cache (add it if measurements call for it). | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-051` | Feature | MIPS32 4KEc map and R3000A mode | Steps 2-7 of the map remain: Release 2 instructions and WAIT, the 4K-format dual-entry TLB, interrupts/NMI/shadow sets, LLAddr/HWREna/Watch/Config3, the R3000A mode parameter (RFE, load delay, cache isolation, R3010 CP1), and moving the PS1 from `cpu/aor3000` to `mips32_1`. | [4KEc map](iadtm_ip/units/cpu/mips32_1/doc/MIPS32_1_4KEC_R3000A_MAP.md) |
| `VER-046` | Verification | Dual-core MIPS32 | No bench of `mips32_1x2` drives `hw_irq`: interrupt delivery to both cores through the complex is untested. | [Unit README](iadtm_ip/units/cpu/mips32_1x2/README.md) |
| `VER-047` | Verification | HuC6280 | `make gate10_lint` stops on six Verilator warnings (rechecked 2026-12-07: five `TIMESCALEMOD`, as only `huc_6280_psg` has a timescale, and one `WIDTHTRUNC` at `huc_6280_timer.sv:24`), so `make gate10` stops too, and the OSU018 synthesis and timing have not been rerun since the 2026-12-04 zero-page and `(zp)` fixes. | [Unit README](iadtm_ip/units/cpu/huc_6280/README.md) |
| `VER-053` | Verification | Fixed-point math | The six wrapper-level UVM benches in `fixed_point/hvl/` (add_subtract, count_leading, compare, divide, multiply, shift_rotate) are not built by any make target; `make verilator_all` there runs only the `fixed_point_alu` smoke test. | [Unit README](iadtm_ip/units/math/fixed_point/README.md) |
| `VER-054` | Verification | Fixed-point multiply | `multiply_tb` instantiates `multiply` with the default `TOP` (`"behavioral"`) only; the array, shift-add, Booth, Wallace, Dadda and Karatsuba architectures are never simulated. | [Unit README](iadtm_ip/units/math/fixed_point/multiply/README.md) |
| `FEAT-055` | Feature | Fixed-point divide | Four of the six named divide architectures (`radix4_srt`, `newton_raphson`, `goldschmidt`, `digit_recurrence`) are placeholders that use the `/` and `%` operators, give zero under XST, and ignore `RADIX`. | [Unit README](iadtm_ip/units/math/fixed_point/divide/README.md) |
| `VER-056` | Verification | AXI memory-mapped units | `axim_i2c` and `axim_spi` got the one-write-in-flight change (`BUG-076`), but their benches have no write-with-B-pending test (the `axim_gpio` and `axim_bram` benches do). Both benches pass otherwise (2026-12-07). | [axim_fifo README](iadtm_ip/units/axim/axim_fifo/README.md) |
| `HW-012` | Hardware | DisplayPort | Lane outputs are pseudo-serial; needs a physical transceiver interface. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-013` | Hardware | HDMI | Output is pseudo-serial; needs a vendor/technology-specific 10:1 serializer. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `HW-019` | Hardware | AXI VGA | At its defaults the framebuffer and its readback copy need 600 RAMB36, more than any installed 7-series part. Choose between smaller defaults, dropping the readback copy, and external memory. | [Unit README](iadtm_ip/units/axim/axim_vga/README.md) |
| `HW-020` | Hardware | PlayStation | The unit's default build holds the 2 MB main RAM on chip, so `make xilinx_synth` needs the `xcku035`. `EXT_MEM` already moves the memories to external DDR (the ZedBoard build); decide whether the default synthesis should use it. | [Unit README](iadtm_ip/units/consoles/ps1/README.md) |
| `FEAT-040` | Feature | PlayStation | Gates 2 and 4-12 remain (0, 1 and 3 are done). Gate 2 needs a BIOS image and Gate 4 a GTE conformance ROM, neither of which the repository can hold; COP0 lacks the R3000A debug registers (r3, r5-r7, r9, r11). | [PS1 README](iadtm_ip/units/consoles/ps1/README.md) |
| `VER-032` | Verification | NES | Gates X-Z not closed. X: 18 of the 87 public test ROMs fail (listed in `gate_x_known_failures.tsv`). Y: the Not covered and Partial rows of `doc/NES_QUIRK_COVERAGE.md` need checks. Z needs X, Y and `HW-026`. | [NES README](iadtm_ip/units/consoles/nes/README.md) |
| `FEAT-041` | Feature | SMS and TG16 cartridges | No SD-card cartridge loading for the TG16 HuCard image, which builds the ROM into the bitstream, or for the SMS, which has no console board yet (the SNES's `snes_sd_loader` is the pattern). The SMS also maps board keys inline instead of through a `sms_joypad` module. | [SMS README](iadtm_ip/units/consoles/sms/README.md) |
| `FEAT-047` | Feature | Mega Drive / Genesis | Gates 7-10 remain (VDP DMA and access-slot timing, YM2612 and PSG sound, cartridge SRAM and compatibility, the ZedBoard image). | [MD README](iadtm_ip/units/consoles/md/README.md) |
| `VER-042` | Verification | Unit benches | 22 units and boards have no simulation bench. APB: `apb_bist_sequencer`, `apb_io_decoder`, `apb_seven_segment`. Other units: `basic_synchronous_logic/debounce`, `memory/zbt_sram_controller`, `peripheral/sysace`. Pmod: `digilent_da3_wavegen`, `digilent_da4_wavegen`, `digilent_kypd`, `digilent_oledrgb`, `digilent_sd`, `iCESugar_led8`, `iCESugar_sd_reader`, `iCESugar_vga`, `sipeed_btn4`, `sipeed_dtx2`, `sipeed_dvi`, `sipeed_led8`, `sipeed_sd_reader`. Boards: `a-e4gx75`, `basys2_xc3s100e`, `ml505_xc5vlx50t`. Each of the 18 units' `make verilator_all` stops at the build (`--top-module '<unit>_tb' was not found`, rechecked 2026-12-07); `iCESugar_vga` (added 2026-12-08) has no bench either. | [Root README](README.md) |
| `VER-059` | Verification | `verilator_all` targets | Six Makefiles whose units do have benches point `make verilator_all` at a bench that does not exist (rechecked 2026-12-07). `cpu/huc_6280` (`TOPS` = `huc6280`; its `huc_6280_*_tb` benches run from the gate targets) and `cpu/aor3000` (`TOPS` = `aoR3000`; its `aor3000_avalon_smoke_tb` runs from `verilator_avalon_smoke`) stop with `--top-module '<top>_tb' was not found`. The category Makefiles `cache` and `memory` do the same with `cache_tb` and `memory_tb` (the benches are in the units below them). `consoles/snes` and `cpu/sony_spc700` set an empty `TOPS`, so the target stops with `TOPS is empty`; their benches run from `*_check` targets. Point `TOPS` at the existing benches, or have `verilator_all` run the unit's own targets. | [Changelog](CHANGELOG.md) |
| `VER-061` | Verification | `questa_all` targets | Units whose `make questa_all` fails in Questa 2021.1 for a reason not tracked elsewhere (swept over all 156 units with a `questa_all` rule, 2026-12-08). Compile: `cpu/aor3000` uses about 280 signals before declaring them (`vlog-2730`, from `block_cp0.v`); `consoles/nes` has `NES_CHR_ROM_HAS_DATA` undefined in `nes_chr_write_policy_tb.sv` and drives `r_pal`, `r_exram` and `r_oam` in `nes_vga_bg_test.sv` from more than one process (`vlog-7061`); `consoles/tg16`: `tg16_cd.sv` line 97 uses `w_sig` before its declaration on line 103 and `tg16_cd_tb.sv` line 291 declares `ok` implicitly static (`vlog-2244`); `consoles/md`: function chaining on the left of an assignment in `md_gate3_tb.sv` line 199 (`vlog-13279`); `display/dvi` and `peripheral/pmod/sipeed_dvi`: `dvi_serializer.sv` declares `w_shiftout3_s` twice in `GEN_VIRTEX5` (`vlog-2388`); `axim/axim_uart`: its DPI C files do not compile with MSYS2 gcc (`vlog-70`); `axim/axim_master_bfm`: `axi4_lite_memory_mapped_if` has no timescale (`vsim-3009`). Run: `ahb/ahb_direct_mapped_cache` (HREADY not low while the first transfer is pending), `dsp/sat_res` (X/Z input to `sat_resize`) and `wishbone/wishbone_generic_master` (X or Z on a request signal with STB_O, rule 3.60). Bench-less units (`vopt-13130`) are `VER-042`/`VER-059`, `huc_6280` is `VER-059`, `sprite_engine` is `VER-023`. | [tools.mk](iadtm_ip/inc/tools.mk) |
| `VER-062` | Verification | mos_6502 | The SO-pin change (synchronizer; an edge sets only V) has not been simulated: run `make -C sw so_test` (new `mos_6502_so_tb`) and `make verilator_all` (`mos_6502_tb` now waits three clocks for V) in `cpu/mos_6502`. | [Unit README](iadtm_ip/units/cpu/mos_6502/README.md) |
| `VER-063` | Verification | AHB and I2C | The audit fixes of 2026-12-08 have not been simulated: `ahb_arbiter` (per-master input stages; run `make verilator_all` in `ahb/ahb_arbiter` for the new `ahb_arbiter_contention_tb`, then the `mips32_1x2` benches, which use it), `ahb_to_axim` (independent AW/W handshakes; `ahb/ahb_to_axim`, new T7), and the SCL/SDA synchronizers in `i2c_master` and `i2c_slave` (`peripheral/i2c`, `apb/apb_i2c`, `axim/axim_i2c`, whose T20 measures SCL half-periods). | [ahb_arbiter README](iadtm_ip/units/ahb/ahb_arbiter/README.md) |
| `VER-064` | Verification | Builds touched by the 2026-12-08 clean-up | Files were renamed or removed and build lists edited, none of it built or run: `qmtech_ep4cgx150` (Quartus; its three `.qsf` now take the shared `counter` and `two_stage_synchronizer`, drop `uart_rx_simple`, and `fpga_top` instantiates `mips32_1x4_boot_rom_ahb`), `rzrd_ep4ce6` (Quartus; `uart_rx_simple` dropped), `ml505_xc5vlx50t` (ISE; `uart_rx_simple` dropped), `basys2_xc3s100e` `fpga_top` (reset synchronizer), and `make verilator_all` in `fifo/fifo_synchronous`, `fifo/fifo_asynchronous`, `wishbone/wishbone_arbiter` and `peripheral/uart`, plus `make boot_rom_check` in `cpu/mips32_1x4` and `make sdram_refresh_check` in `qmtech_ep4cgx150`. | [CHANGELOG 3.31](CHANGELOG.md) |
| `BUG-065` | Bug | SFYDOSH EP4CE6 | `sfydosh_ep4ce6/hdl/fpga_top.sv` cannot be built: a stale copy of an early RZRD top with no project, Makefile or `sw/` tree, outdated reset port names, and the RZRD's fixed clocking and `BUG-016` bus faults. Rebuild it from the current RZRD design or retire it. | [SFYDOSH top](iadtm_fpga/altera/cyclone_iv/sfydosh_ep4ce6/hdl/fpga_top.sv) |
| `VER-043` | Verification | Avalon-MM traffic generator | `TRANSACTION_MEMORY_TEST` never compares read data and always uses address 0, so it tests nothing. | [Unit README](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) |
| `FEAT-046` | Feature | IADTM_1000 ASIC | No Phase 3 AXI-MM fabric: `asic_top.sv` ties off the UART1 and SRAM AXI interfaces. The external SRAM has no byte-lane pins, so a single-byte write overwrites its neighbour; handle that with read-modify-write or document it. | [ASIC README](iadtm_asic/README.md) |
| `FEAT-049` | Feature | TurboDuo (TG16 + CD) | Compatibility testing (phase 7) of the TurboDuo ZedBoard build (`make bit DUO=1`); it runs `Exile` on the board (2026-12-07), no other disc tried yet. | [TG16 README](iadtm_ip/units/consoles/tg16/README.md) |
| `BUG-078` | Bug | `mips32_1` software flow | `sw/linker.ld` does not discard `.note.gnu.build-id`, so Ubuntu's `mips-linux-gnu-gcc` (which links with a build ID by default) puts the note at address 0 and `_start` at `0x30`: an image booted from word 0 runs the note (`00000004`, then `00000014` = DSLLV, a MIPS64 opcode) first. Discard the section or link with `-Wl,--build-id=none`. | [sw README](iadtm_ip/units/cpu/mips32_1/sw/README.md) |

## P3 — Optional and Long-Term Work

| ID | Category | Area | Issue | Source |
|----|----------|------|-------|--------|
| `HW-016` | Hardware | Cyclone IV GX150 | No JTAG UART or Signal Tap debug integration. | [GX150 README](iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) |
| `HW-017` | Hardware | Four-core MIPS32 | The JTAG debug interface is built but not run on the GX150: load the image and run `host/mips32_1x4_dbg.py` `status`, `load` and `run`. | [Unit README](iadtm_ip/units/cpu/mips32_1x4/README.md) |
| `FEAT-045` | Feature | SGI IRIS 4D/340 | Blocked on the IO board PROM, which holds the command monitor; the only known dump is a members-only forum attachment. | [System README](iadtm_ip/units/computer/sgi_iris_4d340/README.md) |
| `FEAT-050` | Feature | TG16 expansions (wishlist) | After `FEAT-049`: the Arcade Card and the SuperGrafx. | [TG16 README](iadtm_ip/units/consoles/tg16/README.md) |
| `VER-044` | Verification | ECC memory | The `SKY130_SRAM` scrub path is only lint-checked: install the macro's behavioural model and simulate it. | [Unit README](iadtm_ip/units/memory/ecc_memory/README.md) |
| `HW-036` | Hardware | Dual-core MIPS32 | `mips32_1x2` has no synthesis numbers: no mapped area, flip-flop count or STA for the complex. | [Unit README](iadtm_ip/units/cpu/mips32_1x2/README.md) |
| `FEAT-052` | Feature | Z80 | Undocumented `DD CB` register-copy forms and flag bits 5 and 3; IM 0 with anything but `RST`; a 6-T-state interrupt acknowledge; RFSH driving `{8'h00, R}`; no bench checks per-instruction T-states. | [Unit README](iadtm_ip/units/cpu/zil_z80/README.md) |
| `FEAT-054` | Feature | Motorola 68000 | Gates 14-18 remain: prefetch-queue fidelity, exception priority and exact stack frames, silicon quirks, golden-reference vectors, real software on a board. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `HW-033` | Hardware | SDRAM modules | Two SDRAM mappings are unchecked on hardware: the `tang_sdram` pinout and the `sdram_512m16_controller` dual-die A9 mapping. | [sdram README](iadtm_ip/units/peripheral/sdram/README.md) |
