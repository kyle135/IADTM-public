# NES Quirk Coverage Matrix

This matrix maps each hardware-visible NES behaviour to the RTL that owns it,
the directed check that proves it, the public test ROM that will confirm it
(Gate X), and any Gate W golden that pins it. It is the coverage half of
Gate Y in the [NES README](../README.md) and `VER-032` in
[ISSUES.md](../../../../../ISSUES.md).

All directed checks below run in `make -C iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
nes_sim_all` and `make -C iadtm_ip/units/consoles/nes verilator_all
nes_mapper4_check`. All of them last passed on 2026-11-28 on DESKTOP-AEVN4QH
with Verilator 5.052: `nes_sim_all` at `1bd8ee56`, the unit targets at
`04285920` (no NES RTL or bench changed between the two), and again on 2026-12-06
with the NES files of `d97c0823`, and on 2026-12-06 after the vblank, NMI, APU, MMC3
and 6502 interrupt work (the Gate W system and MMC3 goldens re-recorded). CI (`.github/workflows/nes_ci_gate.yml`)
runs the same targets from a clean checkout, and since 2026-12-06 its `nes-gate-x`
job runs the Gate X public ROMs. The Public ROM column gives each ROM's result on
2026-12-06 (69 of 87 pass on Verilator 5.052; 76 of 87 on 2026-12-09, with the rows above updated; at 65 of 87 Questa 2021.1 agreed on every verdict, and the CPU ROMs re-run on Questa after the unofficial opcodes agree; rows marked 2026-12-18 were re-run on Verilator 5.052 that day);
`sw/nes_tools/gate_x_known_failures.tsv` names the issue behind each failure. A ROM
marked "not in the suite" is not in `gate_x_roms.tsv` yet.

Status values:

- **Covered**: a directed check asserts the behaviour.
- **Partial**: a check exercises part of it; the gap is named.
- **Golden only**: a Gate W golden trace pins the current behaviour, but no
  check compares it with the hardware's.
- **Blocked**: a public ROM for the row fails, or a known bug makes the behaviour
  wrong today. A failing ROM may test more than the row names; the fault is not
  always isolated to the row's RTL yet.
- **Not covered**: nothing checks it.
- **Unsupported**: intentionally out of scope.

## CPU (2A03) and Bus

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Official opcodes: results and flags | `mos_6502` | `nes_gate_t_check` (`mos_6502/sw` `regression`, `integration_test`) | `nestest` (5003 states, cycle counts too) and `instr_test-v5` `official_only` pass | smoke state trace | Covered |
| Decimal flag kept, BCD arithmetic disabled | `mos_6502` (`DECIMAL_ENABLE=0`) | `nes_gate_t_check` (`twoa03_decimal_test`) | `instr_test-v5` `official_only` passes | | Covered |
| Indexed page-cross and branch dummy cycles | `mos_6502` | `nes_gate_t_check` (`bus_cycle_test`: `LDA abs,X` crossing, branch crossing) | `instr_misc` 01-02, `instr_timing` `2-branch_timing` and `branch_timing_tests` 1-3 pass; `instr_misc` `03-dummy_reads` and `04-dummy_reads_apu` pass; `cpu_dummy_reads` (not in the suite) | | Covered |
| Read-modify-write original and final writes | `mos_6502` | `nes_gate_t_check` (`bus_cycle_test`: `ASL abs`) | `cpu_dummy_writes_oam` passes (the unofficial read-modify-writes included); `cpu_dummy_writes_ppumem` passes (2026-12-09) | | Covered |
| Official-instruction cycle counts (`JSR`, `PLA`, `RTI`, `RTS`, `BRK`, `JMP`, RMW, `(zp,X)`) | `mos_6502` | `nes_gate_t_check` (`mos_6502/sw` `timing_test`: fetch-to-fetch counts of `JSR`, `RTS`, `PHA`/`PHP`, `PLA`/`PLP`, `RTI`, `BRK`, `JMP`, `JMP (ind)`, zp,X and abs,X RMW, `STA (zp,X)`, `LDA (zp),Y` with and without a page cross, `STA abs,X`, branches not taken, taken and taken across a page) | `nestest` cycle log, `branch_timing_tests` 1-3, `cpu_timing_test6` and `1-instr_timing` pass | system event trace | Covered |
| IRQ entry pushes P with B clear | `mos_6502` (`r_hw_interrupt`) | `timing_test` (IRQ and NMI push B clear, `BRK` and `PHP` B set, bit 5 always set; IRQ and NMI take 7 cycles) | `cpu_interrupts_v2` 1-5 pass | system event trace | Covered |
| Interrupt polling: the next-to-last-cycle poll, 7-cycle IRQ/NMI with the dummy read second, NMI hijacking a `BRK`/IRQ, no poll after an interrupt sequence or in a taken same-page branch's last cycle, RDY holding the poll | `mos_6502` (`mos_6502_control_unit`, `mos_6502_interrupt_unit`) | `timing_test` (2-, 3- and 6-cycle instructions with the IRQ in the second-to-last and last cycles; a taken branch in its page not polled before its third cycle, for IRQ and NMI; a branch not taken; `CLI` and `SEI` polling before they change I, `RTI` after it restores I; an NMI in `BRK` cycles 2-4 hijacking it with B set, one in cycle 6 not, and taken only after the handler's first instruction; an NMI pulse wholly inside a RDY stall kept), `mos_6502_control_unit_tb` (the IRQ's dummy read), `jsr_irq_tb`, `nes_interrupt_check` | `cpu_interrupts_v2` 1-5 pass | system event trace | Covered |
| Unofficial opcodes (`NOP`s, `SLO`/`RLA`/`SRE`/`RRA`/`DCP`/`ISB`, `LAX`, `SAX`, `ANC`/`ALR`/`ARR`/`AXS`/`XAA`/`LXA`, `LAS`, `SHA`/`SHX`/`SHY`/`TAS`, `$EB` `SBC`; not `JAM`) | `mos_6502` (`UNDOCUMENTED` = 1) | `mos_6502` regression `u_*` (22 cases) | `nestest` through its whole log (unofficial section included), `1-instr_timing` and `cpu_dummy_writes_oam` pass | | Covered |
| CPU runs one cycle per three PPU dots | `nes.sv` (CPU clock from the dot tick) | `nes_fpga_rom_tb` counts the dot ticks between CPU clock edges in every system run (`nes_sim_all`, Gate X) and fails on any count but 3 | `ppu_vbl_nmi` 01-10 and `cpu_timing_test6` pass | system event trace (vblank at CPU cycles 27,397 and 86,959) | Covered |
| Work RAM read returns data in the same cycle | `nes_cpu_ram`, `nes_cpu_map` | `nes_oam_dma_check` (CPU read-back of `$0200-$02FF`) | every ROM; `nestest` passes | system event trace | Covered (`BUG-062`) |
| Open bus on unmapped reads | `nes_cpu_map` (`r_open_bus`) | `nes_dmc_dma_check` | `cpu_exec_space_apu` passes (runs code from open bus at `$4018-$40FF`); `cpu_dummy_reads` (not in the suite) | | Covered |

## DMA

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| OAM DMA: 513/514 cycles by start parity, CPU stalled and released, held `$4014` write does not retrigger | `nes_oam_dma` | `nes_oam_dma_check` | `sprdma_and_dmc_dma` (not in the suite) | system event trace | Covered |
| DMC DMA: 3/4-cycle stall, fetch address, buffer load, remaining count | `nes_dmc_dma`, `nes_apu` | `nes_dmc_dma_check`, `nes_interrupt_check` | `read_joy3/thorough_test` passes (2026-12-15: DMC DMA at every timing against the joypad reads) | | Covered |
| DMC DMA: halts the CPU only on a read (a write delays it), a load on a get cycle (3 cycles), a reload on a put (4); the halted read repeats in the halt, dummy and alignment cycles, so `$2007` is read again and a controller is clocked once per run of `$4016`/`$4017` reads (one bit lost) | `nes_dmc_dma`, `nes_cpu_map`, `nes_apu` (load request held two cycles) | `nes_dmc_dma_check` (load 3 cycles on a get, reload 4 on a put, the CPU's address on the no-op cycles and the sample address on the get, a halt held off by writes taken on the next read, a `$2007` read moving v by the stall length, a `$4016` read losing one bit) | `dmc_dma_during_read4` `dma_2007_write`, `dma_4016_read` and `read_write_2007` pass (2026-12-18); `read_joy3/thorough_test` passes | | Covered |

## PPU Timing and Registers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| 341 dots per line, vblank at line 241 dot 1, ends at pre-render dot 1 | `nes_2c02_timing` | `nes_ppu_timing_check` (`nes_2c02_timing_tb`) | `ppu_vbl_nmi` `01-vbl_basics`, `02-vbl_set_time`, `03-vbl_clear_time` and `blargg_ppu_tests` `vbl_clear_time` pass | smoke state trace | Covered |
| Odd frame skips pre-render dot 340 when rendering | `nes_2c02_timing` | `nes_2c02_timing_tb` | `ppu_vbl_nmi` `09-even_odd_frames` and `10-even_odd_timing` pass | | Covered |
| NMI when PPUCTRL bit 7 and vblank, edge timing | `nes_ppu_regs` | `nes_ppu_regs_check`, `nes_interrupt_check` | `ppu_vbl_nmi` `04-nmi_control`, `05-nmi_timing`, `07-nmi_on_timing` and `08-nmi_off_timing` pass | system event trace | Covered |
| `$2002` read clears vblank and the write latch | `nes_ppu_regs` | `nes_ppu_regs_check` | `ppu_vbl_nmi` `01-vbl_basics` passes the checks before #7 (vblank period) | | Covered |
| `$2002` read on the vblank-set cycle suppresses the flag and NMI | `nes_ppu_regs` | `nes_ppu_regs_check` (a read one PPU clock before the set reads 0 with no flag or NMI that frame; two or more clocks before, an ordinary set and NMI; on the set's clock or just after, it reads 1 and suppresses the NMI; a set on a cycle's first dot raises NMI in that cycle) | `ppu_vbl_nmi` `06-suppression` passes | system event trace | Covered |
| PPUDATA buffered reads, palette reads unbuffered | `nes_ppu_regs` | `nes_ppu_regs_check` | `blargg_ppu_tests` `palette_ram` and `vram_access` pass (`vram_access` since 2026-12-09: a palette read loads the buffer from the nametable byte under it) | | Covered |
| PPUDATA +1/+32 increment | `nes_ppu_regs` | `nes_ppu_regs_check` | no ROM in the suite isolates it (`blargg_ppu_tests` `vram_access` passes) | | Covered |
| Write-only register reads return open bus; PPUSTATUS low bits open bus | `nes_ppu_regs` | `nes_ppu_regs_check` | `ppu_open_bus` and `cpu_exec_space_ppuio` pass (2026-12-09: the PPU decay register, about 585 ms) | | Covered |
| v while rendering: the dots' coarse X and Y steps and copies from t; a `$2007` access steps coarse X and Y together, and not twice with a dot's own step | `nes_ppu_regs` (`r_v`), `nes.sv` (`r_ppu_scroll_ev`), `nes_vga_bg_test` (`r_v_lock`) | `nes_ppu_regs_check` (2026-12-19: every wrap of coarse X, fine Y and coarse Y, rows 29 and 31; both copies; reads and writes while rendering with either increment; an access on a dot's step), `nes_mapper9_check` (the frame-buffer raster draws each scanline from v) | `ppu_read_buffer` passes, including its tests 73-79: the read buffer survives one frame to seven seconds with rendering on | system event trace (v's bit 12 in vertical blanking, through the MMC3's counter) | Covered |
| The byte a `$2007` access transfers while rendering | `nes_ppu_regs`, `nes_vga_bg_test` | none | none in the suite | | Unsupported: it is the byte at v; on the 2C02 it is whatever the PPU is fetching at that moment |
| Loopy scroll: `t`/`v` copies, fine Y and coarse Y increments, fine X | `nes_2c02_background`, `nes_vga_bg_test` | `nes_ppu_timing_check` (`nes_ppu_timing_tb` T1-T8) | `cpu_dummy_writes_ppumem` passes (2026-12-09: the first `$2006` write is held in t, and `$2005`/`$2006` share one write toggle); `scrolltest` (not in the suite) | | Covered |

## Sprites, OAM and Rendering

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| OAMADDR/OAMDATA semantics, increment, wrap | `nes_ppu_regs` | `nes_oam_check` | `oam_read` and `blargg_ppu_tests` `sprite_ram` pass (`sprite_ram` since 2026-12-09: OAM DMA reaches the copy `$2004` reads) | | Covered |
| Secondary OAM clear, rendering-time OAMDATA value, deterministic decay | `nes_2c02_sprite_eval` | `nes_gate_s_check` (`nes_2c02_sprite_eval_tb`) | `oam_stress` passes (2026-12-15), but it does not read OAM during rendering: the system serves `$2004` reads from `nes_ppu_regs`'s copy, not the evaluation | | Blocked (`VER-032`) |
| Sprite overflow at the ninth sprite, clear at pre-render | `nes_2c02_sprite_eval`, `nes_vga_bg_test` | `nes_gate_s_check`, `nes_sprite_check` | `sprite_overflow_tests` 1-3 pass (2026-12-15: with `NES_FRAME_BUFFER` the flag comes from `nes_2c02_sprite_eval` on the 2C02's dots) | | Covered |
| Sprite overflow hardware bug (diagonal OAM scan) | `nes_2c02_sprite_eval` | none asserts the false positives and negatives | `sprite_overflow_tests` 4-5 pass (2026-12-15: n and m step together after the eighth sprite) | | Covered |
| Sprite 0 hit: set, latched, cleared at pre-render, not at x=255, not with left clipping, not on non-visible lines | `nes_2c02_background`, `nes_vga_bg_test` | `nes_gate_s_check` (`nes_2c02_background_tb`), `nes_sprite_check` | `sprite_hit_tests` 01-11 pass (2026-12-15: with `NES_FRAME_BUFFER` the raster is locked to the 2C02 and the hit is reported on its dot; without it, the QMTECH build, the timing is approximate) | | Covered |
| Sprite priority, flips, 8x16 sprites | `nes_vga_bg_test` | `nes_sprite_check` (behind-background priority, OAM-index priority, horizontal flip; 8x16: top half the even tile and bottom half the next, the table from tile bit 0 with PPUCTRL bit 3 ignored, vertical flip swapping the halves, both flips; MMC1 sprite banks in 4 KB and 8 KB CHR modes, both sprite sizes, 2026-12-19) | `sprite_hit_tests` `04.flip` and `08.double_height` pass; game ROMs | system frame CRC | Covered |
| Left-eight-pixel clipping per layer | `nes_2c02_background` | `nes_gate_s_check` | `sprite_hit_tests` `05.left_clip` passes | | Covered |
| `$3F10` palette alias of `$3F00`, grayscale, emphasis | `nes_2c02_background` | `nes_gate_s_check` | `blargg_ppu_tests` `palette_ram` passes | | Covered |
| The backdrop colour (`$3F00`) behind transparent pixels; the attribute of the tile a pixel is in, with any fine X; the scroll from a line's first pixel | `nes_vga_bg_test` | `nes_mapper9_check` (every pixel of random scrolled scenes against a model, both renderer builds, 2026-12-19) | `nes_mapper9_integrated_check`'s picture matches MAME 0.242's, pixel for pixel | smoke frame CRC | Covered |
| `$3000`-`$3EFF` mirrors the nametables; the second `$2006` write copies all of t (with `$2000`'s and the second `$2005` write's bits) to v | `nes_vga_bg_test`, `nes_ppu_regs` | `nes_ppu_regs_check` (t from `$2000` and `$2005` reaching v through a lone second `$2006` write) | `ppu_read_buffer` tests 54 and 59 pass (2026-12-18) | | Covered |
| CHR reads through `$2007` (CHR ROM and RAM, CNROM's 8 KB banks) | `nes_vga_bg_test` (CHR port B), `nes_cart` | `nes_mapper3_check`, `nes_chr_write_policy` | `ppu_read_buffer` tests 9-11 and 70-71 pass (2026-12-18: the `NES_SYNC_CHR` build gives the CPU port B whenever the background is off, and Gate X loads its CHR ROM planes) | | Covered |
| Attribute fetch at `$3C0` of the nametable page | `nes_2c02_background` | `nes_gate_s_check` | game ROMs | | Covered |

## APU

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Frame sequencer four/five-step edges, delayed `$4017` reset, frame IRQ and inhibit | `nes_apu` | `nes_gate_u_check` (`nes_apu_gate_u_tb`), `nes_audio_check`, `nes_interrupt_check` | `apu_test` 1-6, all six `apu_reset` ROMs and `blargg_apu_2005` 01-09 pass | | Covered |
| Length counters, halt, reload priority over the half-frame clock | `nes_apu` | `nes_audio_check`, `nes_gate_u_check` | `apu_test` `1-len_ctr`, `2-len_table` and `blargg_apu_2005` 01-02, `10.len_halt_timing` and `11.len_reload_timing` pass | | Covered |
| Envelopes, sweeps (with mute), triangle linear counter, noise modes and period table | `nes_apu` | `nes_audio_check`, `nes_gate_u_check` | `apu_mixer` (not in the suite) | | Covered |
| Pulse duty sequence and output | `nes_apu` | `nes_gate_u_check` | `apu_mixer` (not in the suite) | audio window, 256 samples | Covered |
| DMC buffer, prefetch, loop, IRQ, direct load | `nes_apu` | `nes_gate_u_check`, `nes_audio_check`, `nes_interrupt_check` | `apu_test` `7-dmc_basics` and `8-dmc_rates` pass; `dmc_tests` (not in the suite) | | Covered |
| Nonlinear mixer, expansion-audio input | `nes_apu` | `nes_gate_u_check` | `apu_mixer` (not in the suite) | | Covered |
| `$4015` read clears the frame IRQ, not the DMC IRQ | `nes_apu` | `nes_interrupt_check` | `apu_test` `3-irq_flag`, `blargg_apu_2005` `03.irq_flag` and `apu_reset` `irq_flag_cleared` pass | | Covered |

## Controllers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Strobe, eight-bit serial order, reads after eight return 1 | `nes_joypad` | `nes_joypad_check` (the pad alone, and through `nes_cpu_map` as the CPU reads it) | `read_joy3/thorough_test` passes (2026-12-15) | system event trace | Covered |
| Open-bus upper bits on `$4016`/`$4017` | `nes_cpu_map` | `nes_joypad_check` (`nes_joypad_map_tb`: `LDA $4016`/`$4017` fetched from work RAM reads `$41`/`$40`, bits 7-1 from the operand's high byte; after `$FF` on the bus, bits 7-1 set) | none: `read_joy3`'s routine keeps only bits 0 and 1 | | Covered |

## Cartridge and Mappers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| NROM PRG mirroring, PRG RAM at `$6000-$7FFF` | `nes_cart`, `nes_mapper0` | `nes_cart_check`, `nes_compat_check` | game ROMs | | Covered |
| MMC1 serial writes, PRG modes, CHR banks, mirroring, a write on the cycle after another ignored | `nes_mapper1` (`r_wr_prev`, 2026-12-18) | `nes_mapper1_check` (serial and PRG; a read-modify-write's `$FF`/`$00` pair resets and ignores the `$00`, a `$01`/`$80` pair shifts the `$01` and ignores the reset; three writes in a row shift one bit) | `mmc1_a12` (not in the suite); game ROMs | | Covered |
| UxROM, CNROM, AxROM banking and bus conflicts | `nes_mapper2`, `nes_mapper3`, `nes_mapper7` | `nes_mapper2_check`, `nes_mapper3_check`, `nes_mapper7_check` | game ROMs | | Covered |
| MMC3 banking, CHR modes, mirroring | `nes_mapper4` | `nes_mapper4_check`, `nes_mapper4_integrated_check` | game ROMs (`mmc3_test_2` tests the IRQ counter only) | MMC3 event trace | Covered |
| MMC3 IRQ counter: reload, A12 filter, enable and acknowledge; revision A and B reload-to-0 behaviour (`REVISION`) | `nes_mapper4` | `nes_mapper4_check` (both revisions), `nes_mapper4_integrated_check` | `mmc3_test_2` 1-6 pass (`6-MMC3_alt` built as revision A) | MMC3 and system event traces | Covered |
| MMC3 IRQ on the right scanline and dot | `nes_mapper4`, `nes_2c02_timing` | `nes_2c02_timing_tb` (A12 rises on the first dot of each `$1000` pattern fetch: with sprites at `$1000` at dots 261-317 every 8 dots, one counter clock a line at 261; with the background at `$1000` every 8 dots from 5 to 253 and at 325 and 333, the clock at 325 after the 64-dot low gap; the pre-render line likewise), `nes_mapper4_check` (the counter, both revisions) | `mmc3_test_2` `4-scanline_timing` passes (to the PPU clock in both `$2000` modes; it calibrates when an A12 rise reaches the CPU, see `r_ppu_a12_cyc` in `nes.sv`); `scanline` (not in the suite) | system event trace | Covered |
| CHR ROM writes ignored, CHR RAM writes stored | `nes_vga_bg_test` | `nes_chr_write_policy` (unit `verilator_all`) | game ROMs | | Covered |
| MMC5 PRG modes and RAM, multiplier, scanline IRQ, ExRAM | `nes_mapper5` | `nes_mapper5_check` | game ROMs | | Covered (not the vertical split or expansion audio) |
| MMC2 PRG banks, CHR registers, mirroring, and the CHR latches: the tiles and rows that set them, the switch after the tile, the 2C02's fetch order, unused 8x16 slots | `nes_mapper9`, `nes_vga_bg_test` (`MMC2_LATCH`) | `nes_mapper9_check` (2026-12-19), `nes_mapper9_integrated_check` | game ROMs | `mmc2_latch` frame-buffer CRC, the same picture as MAME 0.242 | Covered (not the pre-render line's fetches or `$2007` reads as latch triggers) |
| Four-screen VRAM | `nes_vga_bg_test`, `nes_2c02_reference` | `nes_four_screen_check` | game ROMs | | Covered |
| Trainer loading, battery saves across restarts | `nes_cart`, `sw/nes_tools` | `nes_gate_v_check`, `nes_cart_persistence_check` | | | Covered |
| Mappers other than 0, 1, 2, 3, 4, 5, 7 and 9 | | `nes_gate_v_check` (policy rejects them) | | | Unsupported |
| PAL and Dendy timing | | | | | Unsupported |

## Gaps to Close

The rows marked Blocked, Not covered, Partial or Golden only are the open
coverage work. Since 2026-12-18 every public ROM in `gate_x_roms.tsv` passes and
`gate_x_known_failures.tsv` is empty (`VER-032`), and since 2026-12-19 no row is Partial.
One remains: the rendering-time OAMDATA value (Blocked: `$2004` reads come from
`nes_ppu_regs`'s copy, not the evaluation). Rows whose ROM is not in the suite need it added to
`gate_x_roms.tsv` (or a directed check).
