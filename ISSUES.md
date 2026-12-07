# Repository Issue Index

This is the repository-wide source of truth for open work. Every entry is classified as
one of **Bug**, **Feature**, **Verification**, or **Hardware**, and ordered by repository
priority. Unit and board READMEs hold the technical context and history; this index
states only the open issue.

**Last audited:** 2026-12-07 (every row checked against the repository at `1021dc81`)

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
| `VER-041` | Verification | MIPS32 OS smoke test | `make -C iadtm_ip/units/cpu/mips32_1 verilator_os_smoke` fails (`DDR probe pattern missing`): the smoke program's write to the DDR probe never lands. Bench or core fault, not yet known. | [Unit README](iadtm_ip/units/cpu/mips32_1/README.md) |
| `VER-045` | Verification | MIPS32 CP2 port | The CP2 port (`COP2_ENABLE`) has not been simulated: run `make -C iadtm_ip/units/cpu/mips32_1 verilator_cop2_check`, the other `mips32_1` targets and the CP0 interrupt bench. | [Unit README](iadtm_ip/units/cpu/mips32_1/README.md) |
| `VER-050` | Verification | Dual-core MIPS32 | The instruction-side boot ROM path (`boot_rom_ahb` port B, the `BUG-072` fix) has not been simulated: run `make -C iadtm_ip/units/cpu/mips32_1x2 verilator_all`, then the IADTM_1000 flow. | [Unit README](iadtm_ip/units/cpu/mips32_1x2/README.md) |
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
| `VER-047` | Verification | HuC6280 | `make gate10_lint` stops on six Verilator warnings, and the OSU018 synthesis and timing have not been rerun since the 2026-12-04 zero-page and `(zp)` fixes. | [Unit README](iadtm_ip/units/cpu/huc_6280/README.md) |
| `VER-048` | Verification | mos_6502 | The Klaus Dormann functional ROM has not been run to its `$3469` pass address on this core, and the four `BIT` cases in `sw/test_defs.py` have not been run: `make -C iadtm_ip/units/cpu/mos_6502/sw regression`. | [Unit README](iadtm_ip/units/cpu/mos_6502/README.md) |
| `VER-049` | Verification | Motorola 68000 | The Gate 11 synthesis flows (OSU018 and ML505) have not been rerun since Gate 13 and the clock enable changed the netlist, so the 16.67 MHz closure is unconfirmed. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `VER-052` | Verification | Fixed-point math | The 2026-12-07 math changes have not been run: `square_root` (rewritten; bench now exhaustive at 8 and 16 bits), `sin_wave`/`cos_wave` (new tables; benches check all 16 points), and the `divide` operator guard (`BUG-073`). Run `make verilator_all` in `fixed_point/square_root`, `trigonometric/sin_wave`, `trigonometric/cos_wave`, `fixed_point/divide` and `fixed_point/trigonometric`. | [Unit README](iadtm_ip/units/math/fixed_point/README.md) |
| `VER-053` | Verification | Fixed-point math | The six wrapper-level UVM benches in `fixed_point/hvl/` (add_subtract, count_leading, compare, divide, multiply, shift_rotate) are not built by any make target; `make verilator_all` there runs only the `fixed_point_alu` smoke test. | [Unit README](iadtm_ip/units/math/fixed_point/README.md) |
| `VER-054` | Verification | Fixed-point multiply | `multiply_tb` instantiates `multiply` with the default `TOP` (`"behavioral"`) only; the array, shift-add, Booth, Wallace, Dadda and Karatsuba architectures are never simulated. | [Unit README](iadtm_ip/units/math/fixed_point/multiply/README.md) |
| `FEAT-055` | Feature | Fixed-point divide | Four of the six named divide architectures (`radix4_srt`, `newton_raphson`, `goldschmidt`, `digit_recurrence`) are placeholders that use the `/` and `%` operators, give zero under XST, and ignore `RADIX`. | [Unit README](iadtm_ip/units/math/fixed_point/divide/README.md) |
| `VER-055` | Verification | AXI-Stream buffer | The rewritten `axis_buffer` (`BUG-074`) and its new tests T5-T8 have not been run, nor have its users since the change: `make verilator_all` in `axis/axis_buffer`, `fifo/fifo_to_axis` and `dsp/dds` (`wave_mux` and `symbol_interface` instantiate it; the stage is now one clock shorter). | [Unit README](iadtm_ip/units/axis/axis_buffer/README.md) |
| `VER-056` | Verification | AXI memory-mapped units | The 2026-12-07 `axim` fixes have not been run: `axim_fifo` (rewritten; bench adds a strict-`ARREADY` slave, a full 8-deep FIFO, `RRESP` capture and protocol monitors), `axim_axis_dma` (uses it), the one-write-in-flight change in `axim_gpio`, `axim_bram`, `axim_i2c` and `axim_spi` (gpio and bram benches add a write-with-B-pending test; i2c and spi have none), `axim_gpio` upper-bit readback, and `axim_uart` read-data hold. Run `make verilator_all` in each. | [axim_fifo README](iadtm_ip/units/axim/axim_fifo/README.md) |
| `VER-057` | Verification | APB | `apb_memory`'s select fix has not been run: test 6 of `apb_memory_tb` writes with its own select low and expects the word unchanged. Run `make verilator_all` in `apb_memory`. | [apb_memory README](iadtm_ip/units/apb/apb_memory/README.md) |
| `VER-058` | Verification | CORDIC and vector math | The generalized `cordic` (rotation and vectoring in circular, linear and hyperbolic coordinates), `cordic_function` (sin/cos, atan2, exp, ln, sqrt, divide) and the `vectoring` and `vector_rotation` wrappers have not been simulated. Run `make verilator_all` in `math/fixed_point/cordic`, `math/vector/vectoring` and `math/vector/vector_rotation`. | [CORDIC README](iadtm_ip/units/math/fixed_point/cordic/README.md) |
| `HW-012` | Hardware | DisplayPort | Lane outputs are pseudo-serial; needs a physical transceiver interface. | [Unit README](iadtm_ip/units/display/display_port/README.md) |
| `HW-013` | Hardware | HDMI | Output is pseudo-serial; needs a vendor/technology-specific 10:1 serializer. | [Unit README](iadtm_ip/units/display/hdmi/README.md) |
| `HW-019` | Hardware | AXI VGA | At its defaults the framebuffer and its readback copy need 600 RAMB36, more than any installed 7-series part. Choose between smaller defaults, dropping the readback copy, and external memory. | [Unit README](iadtm_ip/units/axim/axim_vga/README.md) |
| `HW-020` | Hardware | PlayStation | The unit's default build holds the 2 MB main RAM on chip, so `make xilinx_synth` needs the `xcku035`. `EXT_MEM` already moves the memories to external DDR (the ZedBoard build); decide whether the default synthesis should use it. | [Unit README](iadtm_ip/units/consoles/ps1/README.md) |
| `FEAT-040` | Feature | PlayStation | Gates 2 and 4-12 remain (0, 1 and 3 are done). Gate 2 needs a BIOS image and Gate 4 a GTE conformance ROM, neither of which the repository can hold; COP0 lacks the R3000A debug registers (r3, r5-r7, r9, r11). | [PS1 README](iadtm_ip/units/consoles/ps1/README.md) |
| `VER-032` | Verification | NES | Gates X-Z not closed. X: 18 of the 87 public test ROMs fail (listed in `gate_x_known_failures.tsv`). Y: the Not covered and Partial rows of `doc/NES_QUIRK_COVERAGE.md` need checks. Z needs X, Y and `HW-026`. | [NES README](iadtm_ip/units/consoles/nes/README.md) |
| `FEAT-041` | Feature | SMS and TG16 cartridges | No SD-card cartridge loading for the TG16 HuCard image, which builds the ROM into the bitstream, or for the SMS, which has no console board yet (the SNES's `snes_sd_loader` is the pattern). The SMS also maps board keys inline instead of through a `sms_joypad` module. | [SMS README](iadtm_ip/units/consoles/sms/README.md) |
| `FEAT-047` | Feature | Mega Drive / Genesis | Gates 7-10 remain (VDP DMA and access-slot timing, YM2612 and PSG sound, cartridge SRAM and compatibility, the ZedBoard image). | [MD README](iadtm_ip/units/consoles/md/README.md) |
| `VER-042` | Verification | Unit benches | 21 units and boards have no simulation bench. APB: `apb_bist_sequencer`, `apb_io_decoder`, `apb_seven_segment`. Other units: `basic_synchronous_logic/debounce`, `memory/zbt_sram_controller`, `peripheral/sysace`. Pmod: `digilent_da3_wavegen`, `digilent_da4_wavegen`, `digilent_kypd`, `digilent_oledrgb`, `digilent_sd`, `iCESugar_led8`, `iCESugar_sd_reader`, `sipeed_btn4`, `sipeed_dtx2`, `sipeed_dvi`, `sipeed_led8`, `sipeed_sd_reader`. Boards: `a-e4gx75`, `basys2_xc3s100e`, `ml505_xc5vlx50t`. | [Root README](README.md) |
| `BUG-065` | Bug | SFYDOSH EP4CE6 | `sfydosh_ep4ce6/hdl/fpga_top.sv` cannot be built: a stale copy of an early RZRD top with no project, Makefile or `sw/` tree, outdated reset port names, and the RZRD's fixed clocking and `BUG-016` bus faults. Rebuild it from the current RZRD design or retire it. | [SFYDOSH top](iadtm_fpga/altera/cyclone_iv/sfydosh_ep4ce6/hdl/fpga_top.sv) |
| `VER-043` | Verification | Avalon-MM traffic generator | `TRANSACTION_MEMORY_TEST` never compares read data and always uses address 0, so it tests nothing. | [Unit README](iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator/README.md) |
| `FEAT-046` | Feature | IADTM_1000 ASIC | No Phase 3 AXI-MM fabric: `asic_top.sv` ties off the UART1 and SRAM AXI interfaces. The external SRAM has no byte-lane pins, so a single-byte write overwrites its neighbour; handle that with read-modify-write or document it. | [ASIC README](iadtm_asic/README.md) |
| `FEAT-049` | Feature | TurboDuo (TG16 + CD) | The TurboDuo ZedBoard build (`make bit DUO=1`) has not been run on the board; compatibility testing (phase 7) follows. | [TG16 README](iadtm_ip/units/consoles/tg16/README.md) |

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
| `FEAT-053` | Feature | mos_6502 | The SO (set-overflow) pin is synchronised but never sets V. | [Unit README](iadtm_ip/units/cpu/mos_6502/README.md) |
| `FEAT-054` | Feature | Motorola 68000 | Gates 14-18 remain: prefetch-queue fidelity, exception priority and exact stack frames, silicon quirks, golden-reference vectors, real software on a board. | [Unit README](iadtm_ip/units/cpu/mot_68000/README.md) |
| `VER-051` | Verification | `mips32_1` software flow | `cpu/mips32_1/sw` now builds `-EL -march=mips32` with little-endian hex words (the `BUG-071` fix) but has not been built: run `make -C iadtm_ip/units/cpu/mips32_1/sw all` and check `program.hex` against `make disasm`. | [sw README](iadtm_ip/units/cpu/mips32_1/sw/README.md) |
| `HW-033` | Hardware | SDRAM modules | Two SDRAM mappings are unchecked on hardware: the `tang_sdram` pinout and the `sdram_512m16_controller` dual-die A9 mapping. | [sdram README](iadtm_ip/units/peripheral/sdram/README.md) |
