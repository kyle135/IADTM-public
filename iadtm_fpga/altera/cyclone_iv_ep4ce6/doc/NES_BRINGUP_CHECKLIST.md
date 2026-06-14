# NES Bring-Up Checklist (EP4CE6)

Use this checklist for repeatable hardware bring-up runs.

## Pre-Run

- [ ] Active top-level is `nes_fpga_top` in `fpga_top.qsf`.
- [ ] ROM is mapper 0 (NROM) and passes converter checks.
- [ ] `sw/out/nes_rom_manifest.txt` has expected vectors.

## Build

- [ ] `make nes_ci NES_ROM=/absolute/path/to/rom.nes` completes successfully.
- [ ] Quartus map/fit/asm/sta complete with 0 errors.
- [ ] Manifest summary captured in log.

## Functional Observations

- [ ] `leds[0]` heartbeat is toggling.
- [ ] `leds[1]` shows CPU activity (`SYNC`).
- [ ] `seg[0..3]` track A/B/Select/Start button state.
- [ ] No unexpected reset looping.

## Record

- [ ] Save ROM path and SHA (`prg_sha256`) from manifest.
- [ ] Save vector values: NMI/RESET/IRQ.
- [ ] Save build timestamp and git commit.
- [ ] Note pass/fail and visible behavior.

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
