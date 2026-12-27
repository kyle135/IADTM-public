# TurboDuo and SuperGrafx on the QMTECH XC7K325T board

The [TurboGrafx-16 core](../../../../iadtm_ip/units/consoles/tg16/README.md) with its CD unit (the TurboDuo, `FEAT-049`)
or its second VDC (the SuperGrafx, `FEAT-050`) on the [QMTECH XC7K325T board](../README.md). Both moved here from the
ZedBoard on 2026-12-27; what they did there is in [TG16_DUO_ZEDBOARD.md](doc/TG16_DUO_ZEDBOARD.md). The plain
TurboGrafx-16, with its HuCard in block RAM, stays on the [ZedBoard](../../zedboard_xc7z020/tg16/README.md).

| Field | Value |
| --- | --- |
| Status | **Simulation Verified** on this board; neither has run on it yet. Both are **Hardware Verified** on the ZedBoard (`Exile` 2026-12-07, `1941: Counter Attack` 2026-12-19) |
| FPGA | Kintex-7 `XC7K325T-1FFG676C` |
| Top level | [`hdl/tg16_qk7_top.sv`](hdl/tg16_qk7_top.sv) around [`hdl/tg16_duo_board.sv`](hdl/tg16_duo_board.sv) (the console, the cartridge bus, the SD disc); images `IMAGE=tg16` and `IMAGE=sgx` of the [board's Makefile](../Makefile) |
| Constraints | [`tg16_qk7.xdc`](tg16_qk7.xdc), with the board's [`console.xdc`](../console.xdc), [`console_scaler.xdc`](../console_scaler.xdc) and [`ddr3_port.xdc`](../ddr3_port.xdc) |
| Clock | 21.47355 MHz (NTSC's is 0.017 % more), so that a line is exactly 794 of DVI's pixels |
| Resources and timing | Trial builds for the XC7K160T (Vivado 2024.2, 2026-12-27). `tg16`: worst setup slack 0.988 ns, hold 0.044 ns; 16,952 LUTs, 13,415 registers, 60.5 block RAMs, 28 DSPs. `sgx`: 0.988 ns and 0.014 ns; 16,576 LUTs, 13,671 registers, 66 block RAMs, 23 DSPs. Not yet built for the XC7K325T ([why](../README.md#vivado)) |

## Build and run

The bitstream is the board's; the card images and benches are made here.

```sh
make -C .. bit     IMAGE=tg16      # or IMAGE=sgx; Vivado 2026.1 (see ../README.md, "Vivado")
make -C .. program IMAGE=tg16      # over the JTAG cable on J1

make sd_image TG16_ROM=<game.pce>                          # build/sd/tg16_duo_sd.img: a HuCard of up to 1 MB
make sd_image TG16_ROM=<syscard3.pce> DISC=<game.img>      # the System Card and a disc on one card
make sd_image SGX=1 TG16_ROM=<a SuperGrafx .pce>           # build/sd/tg16_sgx_sd.img, for IMAGE=sgx
sudo dd if=build/sd/tg16_duo_sd.img of=/dev/sdX bs=1M conv=fsync   # the whole card; check sdX with lsblk first

make load TG16_ROM=<syscard3.pce>  # the System Card over JTAG, for a card that holds a disc alone
make remote ARGS="status"          # what the disc is doing, over JTAG
make remote ARGS="load 10"         # ten loads of the disc in the card, each from a reset
```

A disc image comes from [`tg16_cd_image.py`](../../../../iadtm_ip/units/consoles/tg16/sw/tg16_cd_image.py). `make load` cannot say
what it wrote, so it is taken for the System Card: a HuCard should come from the card, whose `type.bin` tells
([why](doc/TG16_DUO_ZEDBOARD.md#hucards-and-the-system-card-from-the-sd-card)). HuCards, the System Card and games are the
user's own and are never stored in the repository; `build/` is not committed.

## Connections

| Board | Use |
| --- | --- |
| J11, Sipeed PMOD DVI | Picture: 640 x 480 at 60 Hz, 8 bits a colour |
| J12, iCESugar PMOD-USBHOST | A USB controller in either socket: A is I, B is II, Start is Run, Select; with the six-button pad Y, X, L, R are III to VI |
| J13, Digilent PmodSD | The card |
| JP5, an I2S DAC module | Sound, 44.094 kHz, one CD sample a frame: [wiring](../README.md#sound-the-i2s-dac-on-jp5) |
| SW2 | Reset; the card is read again, so change cards with it |
| SW3 held | Up and Down set the volume, Left and Right the scanlines. SW3 held while SW2 is let go: the six-button pad |
| LED D2 | The console runs: the DDR3 is ready and the card has been read |
| LED D3 | On while the card is read; blinking after an error of the card or the DDR3 |
| LED D7 | Changes every 30 frames |

The SuperGrafx's mode switch and the ZedBoard's status display have no place here: the SuperGrafx image is always in
SuperGrafx mode, and `make remote` reads the status.

## Benches

| Target | What must hold |
| --- | --- |
| `make -C .. tg16_check` | [`tg16_qk7_tb`](hvl/tg16_qk7_tb.sv), the whole image: a test HuCard from a card, through the memory port, to the picture at the DVI encoders and the sound on the I2S wires |
| `make cart_check` | The cartridge's cache against a modelled memory port: random traffic, 300 resets inside it |
| `make sd_check` | The disc reader: SDHC and old cards, a failing block, no card, resets inside a read, a swapped card |
| `make duo_sd_check` | `tg16_duo_board` on nine cards: HuCards, the System Card with a disc, other consoles' cards, none |
| `make duo_sys_check SYS_ROM=... SYS_DISC=...` | `tg16_duo_board` with your own System Card and disc; saves frames and sound |

## Board test (not run yet)

1. Gates 1 to 4 of the [board](../README.md#gates) first. Modules as above, all plugged in with the power off.
2. A card with a HuCard. Power on, `make -C .. program IMAGE=tg16`: D3 on for about three seconds, then D2; the title screen,
   its music, the pad.
3. A card with the System Card and `Exile`: "PUSH RUN BUTTON!", Start, the intro text and portraits with CD music, steady in
   both ears.
4. SW2 during the music: the System Card again, and the disc loads again.
5. `make -C .. program IMAGE=sgx` with a card made with `SGX=1`: `1941: Counter Attack`.
