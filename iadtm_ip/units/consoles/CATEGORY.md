# Consoles Unit Category

This directory groups board-independent game console cores (CPU, video, sound and bus
integration, not a single processor). It is not a standalone HDL unit; each console is
checked against the repository unit contract on its own.

## Conventions

- Each console's top-level module is named after the console (`nes`, `sms`, `tg16`, ...)
  and lives at `<console>/hdl/<console>.sv`.
- Board-specific top wrappers and synthesis projects live under
  `iadtm_fpga/<vendor>/.../<board>/<console>/` and pull the core's sources in by path.
- Each console has a lean `README.md` (status, quick start, modules, checks, boards,
  gates), a `doc/<CONSOLE>_HARDWARE.md` (how the RTL works, block by block) and a
  `doc/<CONSOLE>_GATES.md` (each gate's scope, checks and exit criteria).
- The console boards are the ZedBoard and the QMTECH EP4CGX150. The ML505 is a testbed
  for CPUs and system-level features, not a console board.

## Console Status

Maturity uses the [scale in `iadtm_ip/README.md`](../../README.md#unit-maturity-summary).
Open work is tracked in [`ISSUES.md`](../../../ISSUES.md).

| Console | CPU cores | Maturity | Boards | Open issues | Docs |
| --- | --- | --- | --- | --- | --- |
| [NES](nes/README.md) | `mos_6502` | Hardware Verified (ZedBoard, with sound and a USB controller); Levels A-Q, Gates R-Z; 91 of 91 public test ROMs | ZedBoard: runs | None | [hardware](nes/doc/NES_HARDWARE.md), [gates](nes/doc/NES_GATES.md) |
| [SMS](sms/README.md) | `zil_z80` | Simulation Verified: phases P0-P4 | ZedBoard: Hardware Verified (2026-12-16, `Alex Kidd in Miracle World`) | None | [hardware](sms/doc/SMS_HARDWARE.md), [phases](sms/doc/SMS_GATES.md) |
| [TG16](tg16/README.md) | `huc_6280` | Hardware Verified (ZedBoard, HuCard, with sound); TurboDuo runs one disc (`Exile`) | ZedBoard: HuCard and TurboDuo builds run | `FEAT-049`, `FEAT-050` | [hardware](tg16/doc/TG16_HARDWARE.md), [gates](tg16/doc/TG16_GATES.md) |
| [SNES](snes/README.md) | `ricoh_5a22`, `sony_spc700` | Hardware Verified (ZedBoard, with sound, SD-card cartridges) | ZedBoard: runs | None | [hardware](snes/doc/SNES_HARDWARE.md), [gates](snes/doc/SNES_GATES.md) |
| [PS1](ps1/README.md) | `mips32_1` (R3000A mode) | Hardware Verified (ZedBoard, a demo as the BIOS: picture, sound, a controller); the CD-ROM drive Hardware Verified (a disc image on an SD card); the SCPH-5501 BIOS boots, and `Silent Hill` plays its opening film through the MDEC | ZedBoard: whole PS1 with memories in the PS DDR | `FEAT-040`, `FEAT-085` | [hardware](ps1/doc/PS1_HARDWARE.md), [gates](ps1/doc/PS1_GATES.md) |
| [Saturn](ss/README.md) | `hit_sh2` ×2, `mot_68000` | Hardware Verified in part (ZedBoard: the US BIOS with its picture, its sound and USB controllers as the pads); no discs yet. Gates 0-2 done, 3-7 built with items open, 9 its pad part; 8 and 10-13 not started | ZedBoard: runs the BIOS, 99.6% of the slices used; discs wait for the XC7K325T board | `FEAT-082` | [hardware](ss/doc/SS_HARDWARE.md), [gates](ss/doc/SS_GATES.md) |
| [Neo Geo](ng/README.md) | `mot_68000`, `zil_z80` | Hardware Verified (ZedBoard: `Samurai Shodown IV` from the SD card); all 18 ngdevkit examples match MAME, and six commercial games run in simulation | ZedBoard: runs | `FEAT-092`, `FEAT-097` (board runs) | [hardware](ng/doc/NG_HARDWARE.md), [gates](ng/doc/NG_GATES.md) |
| [Mega Drive](md/README.md) | `mot_68000`, `zil_z80` | Hardware Verified | ZedBoard | None | [hardware](md/doc/MD_HARDWARE.md), [gates](md/doc/MD_GATES.md) |
| [32X](s32x/doc/S32X_SCOPE.md) | `hit_sh2` ×2, with the Mega Drive's `mot_68000` and `zil_z80` | In progress: Gate 7 of 8 passes, on the board | [ZedBoard](../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md): Hardware Verified with our demo and `After Burner Complete` | `FEAT-095` | [scope](s32x/doc/S32X_SCOPE.md), [gates](s32x/doc/S32X_GATES.md) |

## Board Targets

| Board | Device | Consoles |
| --- | --- | --- |
| ZedBoard | XC7Z020 | SNES, TG16, NES, PS1, SMS, Mega Drive and Neo Geo run; the Saturn runs its BIOS |
| QMTECH EP4CGX150 | EP4CGX150DF27I7 | SNES built and timed; console images not required (the ZedBoard is the sign-off board) |
| RZRD EP4CE6 | EP4CE6E22C8 | None: too small for the consoles |
| Basys 2 | XC3S100E | None: no console image fits |
| ML505 | XC5VLX50T | None: a testbed for CPUs and system-level features |
