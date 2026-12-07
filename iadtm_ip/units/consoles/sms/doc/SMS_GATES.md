# Sega Master System — Bring-Up Phases and Checks

The SMS was brought up in five phases, P0-P4, each adding one piece of the machine and
the checks that prove it. A phase closes when its RTL and its checks are both
complete. See the [hardware description](SMS_HARDWARE.md) for the blocks these phases
built.

Board-level checks run from `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms`;
`make verilator_check_all` runs all of them. Unit benches run from this unit with
`make verilator_all`.

| Phase | Scope | Status |
| --- | --- | --- |
| [P0](#p0-skeleton-and-decode) | Skeleton top, memory and I/O decode | Done |
| [P1](#p1-vdp-registers-and-frame-interrupt) | VDP registers and frame interrupt | Done |
| [P2](#p2-tile-renderer) | Tile renderer, VRAM and CRAM | Done |
| [P3](#p3-sound-and-mapper) | PSG and the Sega mapper | Done |
| [P4](#p4-sprites-scrolling-and-line-interrupt) | Sprites, scrolling, line interrupt | Done |
| [Board](#board-qualification) | Running on hardware | ML505: test ROMs and Alex Kidd run; no sound |

---

## P0: Skeleton and Decode

**Scope.** The `sms` top, the Z80, `sms_cpu_map`'s memory and I/O decode, and ROM
loaded by `$readmemh`.

**Checks.**

| Command | Proves |
| --- | --- |
| `make verilator_sim_map` (board) | `sms_cpu_map_tb`: memory windows, WRAM mirror, I/O strobes and the read mux |
| `make verilator_sim_top_rom` (board) | The Z80 fetches a ROM through the whole top and the VGA syncs run |

**Closes when** the CPU runs code from ROM through the map and the decode bench passes.

## P1: VDP Registers and Frame Interrupt

**Scope.** `sms_vdp_regs`: the two-byte command protocol, the 11 registers, the VRAM and
CRAM address register with auto-increment and all four access modes, the status byte
and its clear on read, and the frame interrupt gated by R1 bit 5.

**Checks.** Every renderer check in P2-P4 goes through these registers.
`verilator_check_sprite_ovr_read` and `verilator_check_sprite_ovr_col_read` check that a
status read returns the flags and clears them in one read.

**Closes when** software can program the VDP and receive frame interrupts.

## P2: Tile Renderer

**Scope.** `sms_vdp_render`'s background: 16 KB VRAM and 32-byte CRAM written through
the data port, the name table, the four bit-planes, the palette, horizontal and
vertical flips, the 2x scaling into 640 x 480, and the border colour.

**Checks.**

| Command | Proves |
| --- | --- |
| `make verilator_check_bg` | A background ROM's frame |
| `make verilator_check_border` | R7 border colour outside the SMS window |

**Closes when** tile maps written by the CPU appear correctly on the VGA output.

## P3: Sound and Mapper

**Scope.** `sms_psg` (the SN76489 write protocol, three tones, noise, attenuation, PWM
output) and the full Sega mapper (three slots, 16 KB pages, up to 512 KB).
`sw/sms_tools/sms_rom_to_hex.py` sizes the ROM image (64 KB to 512 KB).

**Checks.** `make verilator_sim_top_sms SMS_ROM=<rom.sms>` runs a real ROM through the
mapper; the ML505 board run exercises paging on hardware.

**Closes when** banked ROMs run and the PSG takes its writes.

## P4: Sprites, Scrolling and Line Interrupt

**Scope.** Sprite evaluation (eight per line, overflow), drawing (lowest slot wins,
collision), 8x16 sprites, sprite shift, left column blank, horizontal scroll latched per
line, vertical scroll latched per frame, the scroll inhibits, and the line interrupt.

**Checks.** Each uses a build of `sw/ball_bounce.c` configured for the case.

| Command | Proves |
| --- | --- |
| `verilator_check_sprite` | A sprite is visible and moves |
| `verilator_check_sprite_slot67`, `_slot1213` | Sprites in SAT slots 6-7 and 12-13 draw |
| `verilator_check_sprite_ovr` | A ninth sprite on a line sets overflow, and it stays set |
| `verilator_check_sprite_col` | Overlapping opaque sprites set collision, and it stays set |
| `verilator_check_sprite_ovr_read` | A status read clears overflow |
| `verilator_check_sprite_ovr_col_read` | One status read clears overflow and collision together |
| `verilator_check_sprite_priority` | The lower SAT index wins an overlap |
| `verilator_check_sprite_shift` | R0 bit 3 moves sprites 8 pixels left |
| `verilator_check_lcb` | R0 bit 5 blanks the left column |
| `verilator_check_hscroll` | R8, latched once per line |
| `verilator_check_hsi` | R0 bit 6 holds the top two rows still |
| `verilator_check_vscroll` | R9, latched once per frame, wrapping at 224 |
| `verilator_check_vsi` | R0 bit 7 holds the right eight columns still |
| `verilator_check_line_int` | R10's reload and decrement window, gated by IE1 |
| `verilator_check_integration` | Background, sprites and registers together |

**Closes when** every check passes. Frames are written to `sw/out/check_*/`.

## Board Qualification

**Scope.** The SMS on real hardware.

**Status.** On the ML505
([`ml505_xc5vlx50t/sms`](../../../../../iadtm_fpga/xilinx/ml505_xc5vlx50t/sms/README.md)),
the ball test ROMs and Alex Kidd in Miracle World run from ROM loaded into the ZBT SRAM
over JTAG, with video through the CH7301C (DVI, or VGA through an adapter). Sound is not
connected.

**Still to do** for a production-accurate SMS: the items in the hardware description's
[known limits](SMS_HARDWARE.md#12-known-limits), above all background-over-sprite
priority, native VDP timing, the V and H counters, and correct PSG pitch, then broad
testing with commercial games.
