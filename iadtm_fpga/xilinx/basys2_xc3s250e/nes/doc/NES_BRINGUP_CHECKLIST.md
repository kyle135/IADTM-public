# NES Bring-Up Procedure (EP4CE6 Target-Local Flow)

Use these steps for repeatable hardware bring-up runs. They are reset for each run and
are not open repository issues; persistent failures belong in the
[central issue index](../../../../../ISSUES.md).

## Pre-Run

1. Confirm the active top-level is `nes_fpga_top` in `fpga_top.qsf`.
2. Confirm the ROM is mapper 0 (NROM) and passes converter checks.
3. Confirm `sw/out/nes_rom_manifest.txt` has the expected vectors.

## Build

1. Run `make nes_ci NES_ROM=/absolute/path/to/rom.nes` successfully.
2. Confirm Quartus map, fit, assembly, and timing analysis complete with zero errors.
3. Capture the manifest summary in the run log.

## Functional Observations

1. Observe `leds[0]` toggling as the heartbeat.
2. Observe CPU activity (`SYNC`) on `leds[1]`.
3. Confirm `seg[0..3]` track A/B/Select/Start button state.
4. Confirm there is no unexpected reset loop.

## Record

1. Save the ROM path and `prg_sha256` value from the manifest.
2. Save the NMI, RESET, and IRQ vectors.
3. Save the build timestamp and Git commit.
4. Record pass/fail status and visible behavior.

## Golden Baseline Entry #1

- Date: 2026-06-13
- ROM: `syn/smb.nes`
- Command: `make nes_ci NES_ROM=syn/smb.nes`
- Result: PASS
- Quartus stages:
	- map: PASS (0 errors)
	- fit: PASS (0 errors)
	- asm: PASS (0 errors)
	- sta: PASS (0 errors)
- Manifest summary:
	- `mapper=0`
	- `prg_banks=2`
	- `chr_banks=1`
	- `prg_sha256=5374abb64cfb9b5d961856c60166cedc55859164cf2b8867730e144fa2bdd594`
	- `nmi_vector=0x8082`
	- `reset_vector=0x8000`
	- `irq_vector=0xFFF0`
