# NES Quirk Coverage Matrix

This matrix maps each hardware-visible NES behaviour to the RTL that owns it,
the directed check that proves it, the public test ROM that will confirm it
(Gate X), and any Gate W golden that pins it. It is the coverage half of
Gate Y in the [NES README](../README.md) and `VER-032` in
[ISSUES.md](../../../../../ISSUES.md).

All directed checks below run in `make -C iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
nes_sim_all` and `make -C iadtm_ip/units/consoles/nes verilator_all
nes_mapper4_check`. All of them last passed on 2026-11-28 on DESKTOP-AEVN4QH
with Verilator 5.052: `nes_sim_all` at `7c979439`, the unit targets at
`04285920` (no NES RTL or bench changed between the two). CI (`.github/workflows/nes_ci_gate.yml`)
runs the same targets from a clean checkout, and since 2026-12-06 its `nes-gate-x`
job runs the Gate X public ROMs. Each ROM's current result is in
`sw/nes_tools/gate_x_known_failures.tsv` (a listed ROM fails, an unlisted one passes:
30 of 87 on 2026-12-06); the Public ROM column below still names the planned evidence
per row, and its statuses have not yet been revised against those results.

Status values:

- **Covered**: a directed check asserts the behaviour.
- **Partial**: a check exercises part of it; the gap is named.
- **Golden only**: a Gate W golden trace pins the current behaviour, but no
  check compares it with the hardware's.
- **Blocked**: a known bug makes the behaviour wrong today.
- **Not covered**: nothing checks it.
- **Unsupported**: intentionally out of scope.

## CPU (2A03) and Bus

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Official opcodes: results and flags | `mos_6502` | `nes_gate_t_check` (`mos_6502/sw` `regression`, `integration_test`) | `nestest`, `instr_test-v5` | smoke state trace | Covered |
| Decimal flag kept, BCD arithmetic disabled | `mos_6502` (`DECIMAL_ENABLE=0`) | `nes_gate_t_check` (`twoa03_decimal_test`) | `instr_test-v5` | | Covered |
| Indexed page-cross and branch dummy cycles | `mos_6502` | `nes_gate_t_check` (`bus_cycle_test`: `LDA abs,X` crossing, branch crossing) | `cpu_dummy_reads`, `branch_timing_tests` | | Covered |
| Read-modify-write original and final writes | `mos_6502` | `nes_gate_t_check` (`bus_cycle_test`: `ASL abs`) | `cpu_dummy_writes` | | Covered |
| Official-instruction cycle counts (`JSR`, `PLA`, `RTI`, `RTS`, `BRK`, `JMP`, RMW, `(zp,X)`) | `mos_6502` | none directed | `nestest` cycle log and `instr_timing` pass; `cpu_timing_test6` times out | system event trace | Covered by public ROMs (`BUG-064` fixed these 2026-11-28) |
| IRQ entry pushes P with B clear | `mos_6502` (`r_hw_interrupt`) | none directed | `cpu_interrupts_v2` 2-5 still fail on polling and hijacking | system event trace | Partial (`BUG-064`) |
| Undocumented opcodes | | | `instr_test-v5` (part) | | Unsupported |
| CPU runs one cycle per three PPU dots | `nes.sv` (CPU clock from the dot tick) | none | `ppu_vbl_nmi`, `cpu_timing_test6` | system event trace (vblank at CPU cycles 27,397 and 86,959) | Golden only |
| Work RAM read returns data in the same cycle | `nes_cpu_ram`, `nes_cpu_map` | `nes_oam_dma_check` (CPU read-back of `$0200-$02FF`) | every ROM | system event trace | Covered (`BUG-062`) |
| Open bus on unmapped reads | `nes_cpu_map` (`r_open_bus`) | `nes_dmc_dma_check` | `cpu_dummy_reads` | | Covered |

## DMA

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| OAM DMA: 513/514 cycles by start parity, CPU stalled and released, held `$4014` write does not retrigger | `nes_oam_dma` | `nes_oam_dma_check` | `sprdma_and_dmc_dma` | system event trace | Covered |
| DMC DMA: 3/4-cycle stall, fetch address, buffer load, remaining count | `nes_dmc_dma`, `nes_apu` | `nes_dmc_dma_check`, `nes_interrupt_check` | `dmc_dma_during_read4` | | Covered |
| DMC fetch double-reading `$2007`, `$4016` | `nes_dmc_dma`, `nes_cpu_map` | none | `dmc_dma_during_read4` | | Not covered |

## PPU Timing and Registers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| 341 dots per line, vblank at line 241 dot 1, ends at pre-render dot 1 | `nes_2c02_timing` | `nes_ppu_timing_check` (`nes_2c02_timing_tb`) | `ppu_vbl_nmi` (`vbl_set_time`, `vbl_clear_time`) | smoke state trace | Covered |
| Odd frame skips pre-render dot 340 when rendering | `nes_2c02_timing` | `nes_2c02_timing_tb` | `ppu_vbl_nmi` (`even_odd_frames`, `even_odd_timing`) | | Covered |
| NMI when PPUCTRL bit 7 and vblank, edge timing | `nes_ppu_regs` | `nes_ppu_regs_check`, `nes_interrupt_check` | `ppu_vbl_nmi` (`nmi_control`, `nmi_timing`) | system event trace | Covered |
| `$2002` read clears vblank and the write latch | `nes_ppu_regs` | `nes_ppu_regs_check` | `ppu_vbl_nmi` | | Covered |
| `$2002` read on the vblank-set cycle suppresses the flag and NMI | `nes_ppu_regs` | none | `ppu_vbl_nmi` (`suppression`) | system event trace | Not covered |
| PPUDATA buffered reads, palette reads unbuffered | `nes_ppu_regs` | `nes_ppu_regs_check` | `blargg_ppu_tests` (`vram_access`) | | Covered |
| PPUDATA +1/+32 increment | `nes_ppu_regs` | `nes_ppu_regs_check` | `blargg_ppu_tests` | | Covered |
| Write-only register reads return open bus; PPUSTATUS low bits open bus | `nes_ppu_regs` | `nes_ppu_regs_check` | `ppu_open_bus` | | Partial: no decay |
| PPUDATA access during rendering | `nes_ppu_regs` | none | `ppu_read_buffer` | | Not covered |
| Loopy scroll: `t`/`v` copies, fine Y and coarse Y increments, fine X | `nes_2c02_background`, `nes_vga_bg_test` | `nes_ppu_timing_check` (`nes_ppu_timing_tb` T1-T8) | `scrolltest` | | Covered |

## Sprites, OAM and Rendering

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| OAMADDR/OAMDATA semantics, increment, wrap | `nes_ppu_regs` | `nes_oam_check` | `oam_read` | | Covered |
| Secondary OAM clear, rendering-time OAMDATA value, deterministic decay | `nes_2c02_sprite_eval` | `nes_gate_s_check` (`nes_2c02_sprite_eval_tb`) | `oam_stress` | | Covered |
| Sprite overflow at the ninth sprite, clear at pre-render | `nes_2c02_sprite_eval`, `nes_vga_bg_test` | `nes_gate_s_check`, `nes_sprite_check` | `sprite_overflow_tests` 1-3 | | Covered |
| Sprite overflow hardware bug (diagonal OAM scan) | `nes_2c02_sprite_eval` | none asserts the false positives and negatives | `sprite_overflow_tests` 4-5 | | Partial |
| Sprite 0 hit: set, latched, cleared at pre-render, not at x=255, not with left clipping, not on non-visible lines | `nes_2c02_background`, `nes_vga_bg_test` | `nes_gate_s_check` (`nes_2c02_background_tb`), `nes_sprite_check` | `sprite_hit_tests` 1-11 | | Covered |
| Sprite priority, flips, 8x16 sprites | `nes_vga_bg_test` | `nes_sprite_check` | `sprite_hit_tests`, game ROMs | system frame CRC | Partial: 8x16 checks vertical flip only |
| Left-eight-pixel clipping per layer | `nes_2c02_background` | `nes_gate_s_check` | `sprite_hit_tests` (`left_clip`) | | Covered |
| `$3F10` palette alias of `$3F00`, grayscale, emphasis | `nes_2c02_background` | `nes_gate_s_check` | `blargg_ppu_tests` (`palette_ram`) | | Covered |
| Attribute fetch at `$3C0` of the nametable page | `nes_2c02_background` | `nes_gate_s_check` | game ROMs | | Covered |

## APU

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Frame sequencer four/five-step edges, delayed `$4017` reset, frame IRQ and inhibit | `nes_apu` | `nes_gate_u_check` (`nes_apu_gate_u_tb`), `nes_audio_check`, `nes_interrupt_check` | `apu_test` 1-8, `blargg_apu_2005` | | Covered |
| Length counters, halt, reload priority over the half-frame clock | `nes_apu` | `nes_audio_check`, `nes_gate_u_check` | `apu_test` (`len_ctr`, `len_table`) | | Covered |
| Envelopes, sweeps (with mute), triangle linear counter, noise modes and period table | `nes_apu` | `nes_audio_check`, `nes_gate_u_check` | `apu_test`, `apu_mixer` | | Covered |
| Pulse duty sequence and output | `nes_apu` | `nes_gate_u_check` | `apu_mixer` | audio window, 256 samples | Covered |
| DMC buffer, prefetch, loop, IRQ, direct load | `nes_apu` | `nes_gate_u_check`, `nes_audio_check`, `nes_interrupt_check` | `dmc_tests` | | Covered |
| Nonlinear mixer, expansion-audio input | `nes_apu` | `nes_gate_u_check` | `apu_mixer` | | Covered |
| `$4015` read clears the frame IRQ, not the DMC IRQ | `nes_apu` | `nes_interrupt_check` | `apu_test` (`irq_flag`) | | Covered |

## Controllers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| Strobe, eight-bit serial order, reads after eight return 1 | `nes_joypad` | `nes_joypad_check` | `read_joy3` | system event trace | Covered |
| Open-bus upper bits on `$4016`/`$4017` | `nes_cpu_map` | none | `read_joy3` | | Not covered |

## Cartridge and Mappers

| Behaviour | RTL owner | Directed evidence | Public ROM (Gate X) | Gate W golden | Status |
|---|---|---|---|---|---|
| NROM PRG mirroring, PRG RAM at `$6000-$7FFF` | `nes_cart`, `nes_mapper0` | `nes_cart_check`, `nes_compat_check` | game ROMs | | Covered |
| MMC1 serial writes, PRG modes, CHR banks, mirroring | `nes_mapper1` | `nes_mapper1_check` | `mmc1_a12`, game ROMs | | Partial: no consecutive-write ignore |
| UxROM, CNROM, AxROM banking and bus conflicts | `nes_mapper2`, `nes_mapper3`, `nes_mapper7` | `nes_mapper2_check`, `nes_mapper3_check`, `nes_mapper7_check` | game ROMs | | Covered |
| MMC3 banking, CHR modes, mirroring | `nes_mapper4` | `nes_mapper4_check`, `nes_mapper4_integrated_check` | `mmc3_test_2` | MMC3 event trace | Covered |
| MMC3 IRQ counter: reload, A12 filter, enable and acknowledge | `nes_mapper4` | `nes_mapper4_check`, `nes_mapper4_integrated_check` | `mmc3_test_2` (1-3) | MMC3 and system event traces | Covered |
| MMC3 IRQ on the right scanline and dot | `nes_mapper4`, `nes_2c02_timing` | none against hardware | `mmc3_test_2` (4), `scanline` | system event trace | Golden only |
| CHR ROM writes ignored, CHR RAM writes stored | `nes_vga_bg_test` | `nes_chr_write_policy` (unit `verilator_all`) | game ROMs | | Covered |
| Four-screen VRAM | `nes_vga_bg_test`, `nes_2c02_reference` | `nes_four_screen_check` | game ROMs | | Covered |
| Trainer loading, battery saves across restarts | `nes_cart`, `sw/nes_tools` | `nes_gate_v_check`, `nes_cart_persistence_check` | | | Covered |
| Mappers other than 0, 1, 2, 3, 4 and 7 | | `nes_gate_v_check` (policy rejects them) | | | Unsupported |
| PAL and Dendy timing | | | | | Unsupported |

## Gaps to Close

The rows marked Blocked, Not covered, Partial or Golden only are the open
coverage work. Most are closed by running the public ROM in the same row once
Gate X runs; `BUG-064` must be fixed first for the CPU timing rows.
