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
| [SMS](sms/README.md) | `zil_z80` | Hardware Verified (ZedBoard, `Alex Kidd in Miracle World` from the SD card, with sound and a USB controller); phases P0-P4 | ZedBoard: runs | None | [hardware](sms/doc/SMS_HARDWARE.md), [phases](sms/doc/SMS_GATES.md) |
| [TG16](tg16/README.md) | `huc_6280` | Hardware Verified (ZedBoard, HuCard, with sound); the TurboDuo has run two discs (`Exile`, `Rondo of Blood`), and the SuperGrafx `1941` and `Daimakaimura` over JTAG; the Arcade Card in simulation only | ZedBoard: the HuCard build runs. XC7K325T: TurboDuo and SuperGrafx since 2026-12-27, not run there yet | `FEAT-049`, `FEAT-050`, `FEAT-093` | [hardware](tg16/doc/TG16_HARDWARE.md), [gates](tg16/doc/TG16_GATES.md) |
| [SNES](snes/README.md) | `ricoh_5a22`, `sony_spc700` | Hardware Verified (ZedBoard, with sound, cartridges of up to 4 MB from an SD card); no cartridge coprocessors | ZedBoard: runs | `FEAT-096` (DSP-1) | [hardware](snes/doc/SNES_HARDWARE.md), [gates](snes/doc/SNES_GATES.md) |
| [PS1](ps1/README.md) | `mips32_1` (R3000A mode) | Hardware Verified (ZedBoard, with sound and a USB controller): the SCPH-5501 BIOS boots, and `Silent Hill` runs from an SD card through its opening film to its 3D scenes, the first street at 27 frames a second (rev 1.30). Not yet on the board: a memory card, kept on the SD card, and XA-ADPCM (both in simulation) | XC7K325T since 2026-12-27, not run there yet; ran whole on the ZedBoard | `FEAT-040`, `FEAT-091` | [hardware](ps1/doc/PS1_HARDWARE.md), [gates](ps1/doc/PS1_GATES.md) |
| [Saturn](ss/README.md) | `hit_sh2` ×2, `mot_68000` | Hardware Verified in part (ZedBoard: the US BIOS with its picture, its sound and USB controllers as the pads); no discs yet. Gates 0-2 done, 3-7 built with items open, 9 its pad part; 8 and 10-13 not started | XC7K325T since 2026-12-27, not run there yet; ran the BIOS on the ZedBoard | `FEAT-082` | [hardware](ss/doc/SS_HARDWARE.md), [gates](ss/doc/SS_GATES.md) |
| [Neo Geo](ng/README.md) | `mot_68000`, `zil_z80` | Hardware Verified (ZedBoard: `Samurai Shodown IV`, `Garou`, `Metal Slug X` and `Metal Slug 3` from the SD card); all 18 ngdevkit examples match MAME, and six commercial games run in simulation | ZedBoard: runs | None of its own; `BUG-101` (the shared SD card loader) has a board run left on it | [hardware](ng/doc/NG_HARDWARE.md), [gates](ng/doc/NG_GATES.md) |
| [Mega Drive](md/README.md) | `mot_68000`, `zil_z80` | Hardware Verified | ZedBoard | None | [hardware](md/doc/MD_HARDWARE.md), [gates](md/doc/MD_GATES.md) |
| [32X](s32x/README.md) | `hit_sh2` ×2, with the Mega Drive's `mot_68000` and `zil_z80` | Hardware Verified (ZedBoard); Gates 0-7 closed, Gate 8 (commercial games) open: four play from the DDR, none yet from the SD card | [ZedBoard](../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md): runs our demo, `After Burner Complete`, `Knuckles' Chaotix`, `NBA Jam Tournament Edition` and `Star Wars Arcade` | `FEAT-095` | [scope](s32x/doc/S32X_SCOPE.md), [gates](s32x/doc/S32X_GATES.md) |
| [Greek](greek/README.md) | `hit_sh2` | Hardware Verified for its demo (ZedBoard): a console of our own around `sprite_engine`; a C program moves sprites. Gates 1 and 2 have met their criteria. No DDR, sound or controllers yet | [ZedBoard](../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md): runs the demo | None filed | [hardware](greek/doc/GREEK_HARDWARE.md), [gates](greek/doc/GREEK_GATES.md) |

## Board Targets

| Board | Device | Consoles |
| --- | --- | --- |
| ZedBoard | XC7Z020 | SNES, TG16 (HuCard), NES, SMS, Mega Drive, 32X and Neo Geo run; Greek's demo runs |
| QMTECH XC7K325T | XC7K325T | PS1, Saturn, TurboDuo and SuperGrafx, moved from the ZedBoard on 2026-12-27 where they ran; simulated, not run on this board yet |
| QMTECH EP4CGX150 | EP4CGX150DF27I7 | SNES built and timed; console images not required (the ZedBoard is the sign-off board) |
| RZRD EP4CE6 | EP4CE6E22C8 | None: too small for the consoles |
| Basys 2 | XC3S100E | None: no console image fits |
| ML505 | XC5VLX50T | None: a testbed for CPUs and system-level features |
